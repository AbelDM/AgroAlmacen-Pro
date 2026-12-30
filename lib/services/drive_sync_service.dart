import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../database/database_helper.dart';

class DriveSyncStatus {
  static const List<int> intervalOptionsMinutes = [5, 15, 30, 60, 360, 1440];
  static const int defaultIntervalMinutes = 30;

  final String? linkedUri;
  final String? linkedFileName;
  final String? lastSyncIso;
  final bool includePhotos;
  final bool autoSyncEnabled;
  final int autoSyncIntervalMinutes;
  final String? lastAutoSyncError;

  const DriveSyncStatus({
    this.linkedUri,
    this.linkedFileName,
    this.lastSyncIso,
    this.includePhotos = true,
    this.autoSyncEnabled = true,
    this.autoSyncIntervalMinutes = defaultIntervalMinutes,
    this.lastAutoSyncError,
  });

  bool get isLinked => linkedUri != null && linkedUri!.trim().isNotEmpty;

  bool get isAutoSyncActive => isLinked && autoSyncEnabled;

  String get intervalLabel => formatInterval(autoSyncIntervalMinutes);

  static String formatInterval(int minutes) {
    if (minutes < 60) return 'Cada $minutes min';
    if (minutes == 60) return 'Cada 1 hora';
    if (minutes % 60 == 0) return 'Cada ${minutes ~/ 60} horas';
    return 'Cada $minutes min';
  }

  /// Indica si ya corresponde ejecutar una sincronización automática silenciosa.
  bool isAutoSyncDue({DateTime? now}) {
    if (!isAutoSyncActive) return false;
    if (lastSyncIso == null || lastSyncIso!.trim().isEmpty) return true;
    try {
      final lastDt = DateTime.parse(lastSyncIso!).toLocal();
      final current = (now ?? DateTime.now()).toLocal();
      return current.difference(lastDt) >=
          Duration(minutes: autoSyncIntervalMinutes);
    } catch (_) {
      return true;
    }
  }

  String get lastSyncDisplay {
    if (lastSyncIso == null || lastSyncIso!.isEmpty) return 'Nunca sincronizado';
    try {
      final dt = DateTime.parse(lastSyncIso!).toLocal();
      return DateFormat('dd/MM/yyyy HH:mm').format(dt);
    } catch (_) {
      return lastSyncIso!;
    }
  }

  String get nextSyncHint {
    if (!isLinked) return 'Vincula Drive una vez para activar auto-sincronización';
    if (!autoSyncEnabled) return 'Auto-sincronización pausada (solo manual)';
    if (lastSyncIso == null || lastSyncIso!.trim().isEmpty) {
      return 'Pendiente • $intervalLabel';
    }
    try {
      final nextDt = DateTime.parse(lastSyncIso!)
          .toLocal()
          .add(Duration(minutes: autoSyncIntervalMinutes));
      if (nextDt.isBefore(DateTime.now())) {
        return 'Sincronización programada al instante ($intervalLabel)';
      }
      return 'Próxima aprox.: ${DateFormat('HH:mm').format(nextDt)} ($intervalLabel)';
    } catch (_) {
      return intervalLabel;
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
/// - La primera vez vincula un archivo en Google Drive y a partir de ahí
///   sincroniza automáticamente según el intervalo configurado por el usuario.
class DriveSyncService {
  static const MethodChannel _channel =
      MethodChannel('com.agroalmacen.agro_almacen_pro/drive_sync');

  static const String _kUri = 'drive_file_uri';
  static const String _kName = 'drive_file_name';
  static const String _kLastSync = 'drive_last_sync_at';
  static const String _kIncludePhotos = 'drive_include_photos';
  static const String _kAutoSyncEnabled = 'drive_auto_sync_enabled';
  static const String _kAutoSyncInterval = 'drive_auto_sync_interval_minutes';
  static const String _kLastAutoSyncError = 'drive_last_auto_sync_error';

  static bool _isSilentSyncRunning = false;

  static Future<DriveSyncStatus> getStatus({DatabaseHelper? dbHelper}) async {
    final db = dbHelper ?? DatabaseHelper.instance;
    final uri = await db.getSetting(_kUri);
    final name = await db.getSetting(_kName);
    final last = await db.getSetting(_kLastSync);
    final photos = await db.getSetting(_kIncludePhotos);
    final autoEnabledRaw = await db.getSetting(_kAutoSyncEnabled);
    final intervalRaw = await db.getSetting(_kAutoSyncInterval);
    final lastError = await db.getSetting(_kLastAutoSyncError);

    final parsedInterval = int.tryParse(intervalRaw ?? '');
    final validInterval =
        (parsedInterval != null && parsedInterval >= 5)
            ? parsedInterval
            : DriveSyncStatus.defaultIntervalMinutes;

    return DriveSyncStatus(
      linkedUri: uri,
      linkedFileName: name,
      lastSyncIso: last,
      includePhotos: photos == null ? true : photos == '1',
      autoSyncEnabled: autoEnabledRaw == null ? true : autoEnabledRaw == '1',
      autoSyncIntervalMinutes: validInterval,
      lastAutoSyncError:
          (lastError == null || lastError.trim().isEmpty) ? null : lastError,
    );
  }

  static Future<void> setIncludePhotos(
    bool includePhotos, {
    DatabaseHelper? dbHelper,
  }) async {
    final db = dbHelper ?? DatabaseHelper.instance;
    await db.setSetting(_kIncludePhotos, includePhotos ? '1' : '0');
    DriveAutoSyncController.instance.notifyStatusChanged();
  }

  static Future<void> setAutoSyncEnabled(
    bool enabled, {
    DatabaseHelper? dbHelper,
  }) async {
    final db = dbHelper ?? DatabaseHelper.instance;
    await db.setSetting(_kAutoSyncEnabled, enabled ? '1' : '0');
    if (enabled) {
      await db.setSetting(_kLastAutoSyncError, null);
    }
    DriveAutoSyncController.instance.notifyStatusChanged();
  }

  static Future<void> setAutoSyncIntervalMinutes(
    int minutes, {
    DatabaseHelper? dbHelper,
  }) async {
    final clamped = minutes < 5 ? 5 : minutes;
    final db = dbHelper ?? DatabaseHelper.instance;
    await db.setSetting(_kAutoSyncInterval, clamped.toString());
    DriveAutoSyncController.instance.notifyStatusChanged();
  }

  static Future<void> unlinkDrive({DatabaseHelper? dbHelper}) async {
    final db = dbHelper ?? DatabaseHelper.instance;
    await db.setSetting(_kUri, null);
    await db.setSetting(_kName, null);
    await db.setSetting(_kLastAutoSyncError, null);
    DriveAutoSyncController.instance.notifyStatusChanged();
  }

  /// Abre el selector nativo de Android (donde aparece Google Drive) para elegir
  /// carpeta y guardar el respaldo sincronizado. Si el proveedor otorga permiso
  /// persistente, guarda el vínculo y activa la sincronización automática.
  static Future<DriveSyncResult> saveNewAndLinkToDrive({
    bool? includePhotos,
  }) async {
    final status = await getStatus();
    final withPhotos = includePhotos ?? status.includePhotos;
    final jsonContent = await DatabaseHelper.instance.exportBackupJson(
      includePhotos: withPhotos,
    );

    final stamp = DateFormat('dd-MM-yyyy_HHmm').format(DateTime.now());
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
      // Activar auto-sincronización por defecto la primera vez que se vincula
      final existingAuto = await db.getSetting(_kAutoSyncEnabled);
      if (existingAuto == null) {
        await db.setSetting(_kAutoSyncEnabled, '1');
      }
    }
    await db.setSetting(_kLastSync, nowIso);
    await db.setSetting(_kLastAutoSyncError, null);
    DriveAutoSyncController.instance.notifyStatusChanged();

    return DriveSyncResult(
      completed: true,
      fileName: displayName,
      message: persistable
          ? 'Vinculado en Google Drive ($displayName). Auto-sincronización activa (${status.intervalLabel}).'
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
        await DatabaseHelper.instance.setSetting(_kLastAutoSyncError, null);
        DriveAutoSyncController.instance.notifyStatusChanged();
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

  /// Ejecuta una sincronización automática y silenciosa sobre el archivo ya
  /// vinculado en Google Drive (nunca abre ventanas ni interrumpe al usuario).
  static Future<DriveSyncResult> syncSilentlyIfDue({bool force = false}) async {
    if (_isSilentSyncRunning) {
      return const DriveSyncResult(
        completed: false,
        message: 'Ya hay una sincronización en curso.',
      );
    }

    final status = await getStatus();
    if (!status.isAutoSyncActive) {
      return const DriveSyncResult(
        completed: false,
        message: 'La auto-sincronización con Google Drive no está activa.',
      );
    }
    if (!force && !status.isAutoSyncDue()) {
      return const DriveSyncResult(
        completed: false,
        message: 'Aún no corresponde sincronizar según el intervalo configurado.',
      );
    }

    _isSilentSyncRunning = true;
    try {
      final jsonContent = await DatabaseHelper.instance.exportBackupJson(
        includePhotos: status.includePhotos,
      );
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
      await DatabaseHelper.instance.setSetting(_kLastAutoSyncError, null);
      DriveAutoSyncController.instance.notifyStatusChanged();
      return DriveSyncResult(
        completed: true,
        fileName: status.linkedFileName,
        message:
            'Auto-sincronización completada (${status.linkedFileName ?? 'Google Drive'}).',
      );
    } catch (_) {
      const errMsg =
          'No se pudo auto-sincronizar con Google Drive. Verifica tu conexión o vuelve a vincular el archivo.';
      try {
        await DatabaseHelper.instance.setSetting(_kLastAutoSyncError, errMsg);
        DriveAutoSyncController.instance.notifyStatusChanged();
      } catch (_) {}
      return const DriveSyncResult(
        completed: false,
        message: errMsg,
      );
    } finally {
      _isSilentSyncRunning = false;
    }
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
          await DatabaseHelper.instance.setSetting(_kLastAutoSyncError, null);
          DriveAutoSyncController.instance.notifyStatusChanged();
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
      final existingAuto = await db.getSetting(_kAutoSyncEnabled);
      if (existingAuto == null) {
        await db.setSetting(_kAutoSyncEnabled, '1');
      }
    }
    await db.setSetting(_kLastSync, DateTime.now().toIso8601String());
    await db.setSetting(_kLastAutoSyncError, null);
    DriveAutoSyncController.instance.notifyStatusChanged();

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

/// Controlador de temporizador y ciclo de vida para la sincronización automática
/// con Google Drive mientras la app está abierta o al retomarla.
class DriveAutoSyncController {
  DriveAutoSyncController._();
  static final DriveAutoSyncController instance = DriveAutoSyncController._();

  final ValueNotifier<int> statusRevision = ValueNotifier<int>(0);
  Timer? _periodicTimer;
  Timer? _debounceTimer;

  void start() {
    _periodicTimer?.cancel();
    // Revisar cada minuto si ya se cumplió el intervalo configurado por el usuario
    _periodicTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      unawaited(DriveSyncService.syncSilentlyIfDue());
    });
    // Comprobar de inmediato al iniciar sesión / abrir la pantalla principal
    unawaited(DriveSyncService.syncSilentlyIfDue());
  }

  void stop() {
    _periodicTimer?.cancel();
    _periodicTimer = null;
    _debounceTimer?.cancel();
    _debounceTimer = null;
  }

  void onAppResumed() {
    unawaited(DriveSyncService.syncSilentlyIfDue());
  }

  /// Cuando el usuario registra un movimiento, firma o cambio local, programa
  /// una verificación rápida para respaldar si el intervalo ya se cumplió.
  void notifyLocalDataChanged() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(seconds: 15), () {
      unawaited(DriveSyncService.syncSilentlyIfDue());
    });
  }

  void notifyStatusChanged() {
    statusRevision.value++;
  }
}

