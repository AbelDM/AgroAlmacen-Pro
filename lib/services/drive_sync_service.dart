import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../database/database_helper.dart';

class DriveSyncStatus {
  final String? linkedUri;
  final String? linkedFileName;
  final String? lastSyncIso;
  final bool includePhotos;

  const DriveSyncStatus({
    this.linkedUri,
    this.linkedFileName,
    this.lastSyncIso,
    this.includePhotos = true,
  });

  bool get isLinked => linkedUri != null && linkedUri!.trim().isNotEmpty;

  String get lastSyncDisplay {
    if (lastSyncIso == null || lastSyncIso!.isEmpty) return 'Nunca sincronizado';
    try {
      final dt = DateTime.parse(lastSyncIso!).toLocal();
      return DateFormat('dd/MM/yyyy HH:mm').format(dt);
    } catch (_) {
      return lastSyncIso!;
    }
  }
}

class DriveSyncResult {
  final bool completed;
  final String message;
  final String? fileName;

  const DriveSyncResult({
    required this.completed,
    required this.message,
    this.fileName,
  });
}

/// Servicio de sincronización directa con Google Drive mediante Android SAF
/// (Storage Access Framework).
/// - Usa directamente la cuenta de Google Drive ya conectada en el teléfono.
/// - No requiere claves API ni permisos especiales bloqueados por HyperOS.
/// - Permite vincular un archivo en Google Drive para sincronizar con 1 toque,
///   guardar copias nuevas en Drive y restaurar datos + fotos desde Drive.
class DriveSyncService {
  static const MethodChannel _channel =
      MethodChannel('com.agroalmacen.agro_almacen_pro/drive_sync');

  static const String _kUri = 'drive_file_uri';
  static const String _kName = 'drive_file_name';
  static const String _kLastSync = 'drive_last_sync_at';
  static const String _kIncludePhotos = 'drive_include_photos';

  static Future<DriveSyncStatus> getStatus() async {
    final db = DatabaseHelper.instance;
    final uri = await db.getSetting(_kUri);
    final name = await db.getSetting(_kName);
    final last = await db.getSetting(_kLastSync);
    final photos = await db.getSetting(_kIncludePhotos);
    return DriveSyncStatus(
      linkedUri: uri,
      linkedFileName: name,
      lastSyncIso: last,
      includePhotos: photos == null ? true : photos == '1',
    );
  }

  static Future<void> setIncludePhotos(bool includePhotos) async {
    await DatabaseHelper.instance.setSetting(
      _kIncludePhotos,
      includePhotos ? '1' : '0',
    );
  }

  static Future<void> unlinkDrive() async {
    final db = DatabaseHelper.instance;
    await db.setSetting(_kUri, null);
    await db.setSetting(_kName, null);
  }

  /// Abre el selector nativo de Android (donde aparece Google Drive) para elegir
  /// carpeta y guardar el respaldo sincronizado. Si el proveedor otorga permiso
  /// persistente, guarda el vínculo para futuras sincronizaciones de 1 toque.
  static Future<DriveSyncResult> saveNewAndLinkToDrive({
    bool? includePhotos,
  }) async {
    final status = await getStatus();
    final withPhotos = includePhotos ?? status.includePhotos;
    final jsonContent = await DatabaseHelper.instance.exportBackupJson(
      includePhotos: withPhotos,
    );

    final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
    final suggestedName = 'AgroAlmacen_DriveSync_$stamp.json';

    final res = await _channel.invokeMapMethod<String, dynamic>(
      'createAndWriteDocument',
      {
        'fileName': suggestedName,
        'content': jsonContent,
      },
    );

    if (res == null) {
      return const DriveSyncResult(
        completed: false,
        message: 'Operación cancelada.',
      );
    }

    final uri = res['uri'] as String?;
    final displayName = (res['displayName'] as String?) ?? suggestedName;
    final persistable = (res['persistable'] as bool?) ?? false;
    final nowIso = DateTime.now().toIso8601String();

    final db = DatabaseHelper.instance;
    if (persistable && uri != null && uri.isNotEmpty) {
      await db.setSetting(_kUri, uri);
      await db.setSetting(_kName, displayName);
    }
    await db.setSetting(_kLastSync, nowIso);

    return DriveSyncResult(
      completed: true,
      fileName: displayName,
      message: persistable
          ? 'Sincronizado y vinculado en Google Drive ($displayName).'
          : 'Copia guardada en Google Drive ($displayName).',
    );
  }

  /// Sincroniza directamente sobre el archivo vinculado en Google Drive.
  /// Si aún no hay archivo vinculado o el permiso expiró, abre el selector de Drive.
  static Future<DriveSyncResult> syncNow({bool? includePhotos}) async {
    final status = await getStatus();
    final withPhotos = includePhotos ?? status.includePhotos;

    if (status.isLinked) {
      final jsonContent = await DatabaseHelper.instance.exportBackupJson(
        includePhotos: withPhotos,
      );
      try {
        await _channel.invokeMethod<bool>(
          'writeToExistingUri',
          {
            'uri': status.linkedUri!,
            'content': jsonContent,
          },
        );
        await DatabaseHelper.instance.setSetting(
          _kLastSync,
          DateTime.now().toIso8601String(),
        );
        return DriveSyncResult(
          completed: true,
          fileName: status.linkedFileName,
          message:
              'Sincronización con Google Drive completada (${status.linkedFileName ?? 'archivo vinculado'}).',
        );
      } catch (_) {
        // Si el permiso temporal expiró o Drive requiere elegir destino nuevamente,
        // abrimos el selector nativo sin fallar.
      }
    }

    return saveNewAndLinkToDrive(includePhotos: withPhotos);
  }

  /// Permite elegir un archivo de respaldo desde Google Drive y restaurar
  /// toda la base de datos (y fotos embebidas) en el dispositivo.
  static Future<DriveSyncResult> restoreFromDrive({
    bool useLinkedUri = false,
  }) async {
    final status = await getStatus();

    if (useLinkedUri && status.isLinked) {
      try {
        final content = await _channel.invokeMethod<String>(
          'readFromExistingUri',
          {'uri': status.linkedUri!},
        );
        if (content != null && content.trim().isNotEmpty) {
          await DatabaseHelper.instance.importBackupJson(content);
          await DatabaseHelper.instance.setSetting(
            _kLastSync,
            DateTime.now().toIso8601String(),
          );
          return DriveSyncResult(
            completed: true,
            fileName: status.linkedFileName,
            message:
                'Datos restaurados desde Google Drive (${status.linkedFileName ?? 'archivo vinculado'}).',
          );
        }
      } catch (_) {
        // Fallback al selector de Google Drive abajo
      }
    }

    final res = await _channel.invokeMapMethod<String, dynamic>(
      'pickAndReadDocument',
    );
    if (res == null) {
      return const DriveSyncResult(
        completed: false,
        message: 'Restauración cancelada.',
      );
    }

    final content = res['content'] as String?;
    final displayName = (res['displayName'] as String?) ?? 'Respaldo Drive';
    final uri = res['uri'] as String?;
    final persistable = (res['persistable'] as bool?) ?? false;

    if (content == null || content.trim().isEmpty) {
      throw const FormatException('El archivo seleccionado está vacío.');
    }

    await DatabaseHelper.instance.importBackupJson(content);

    final db = DatabaseHelper.instance;
    if (persistable && uri != null && uri.isNotEmpty) {
      await db.setSetting(_kUri, uri);
      await db.setSetting(_kName, displayName);
    }
    await db.setSetting(_kLastSync, DateTime.now().toIso8601String());

    return DriveSyncResult(
      completed: true,
      fileName: displayName,
      message: 'Base de datos restaurada desde Google Drive ($displayName).',
    );
  }

  /// Guarda un reporte generado (PDF o Excel .xlsx) directamente en Google Drive
  /// usando el selector nativo de Android SAF.
  static Future<DriveSyncResult> saveBinaryReportToDrive({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
  }) async {
    final res = await _channel.invokeMapMethod<String, dynamic>(
      'createAndWriteBinaryDocument',
      {
        'fileName': fileName,
        'mimeType': mimeType,
        'bytes': bytes,
      },
    );
    if (res == null) {
      return const DriveSyncResult(
        completed: false,
        message: 'Guardado en Google Drive cancelado.',
      );
    }
    final displayName = (res['displayName'] as String?) ?? fileName;
    return DriveSyncResult(
      completed: true,
      fileName: displayName,
      message: 'Reporte guardado en Google Drive ($displayName).',
    );
  }
}
