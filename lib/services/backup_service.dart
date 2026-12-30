import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../database/database_helper.dart';
import '../theme/app_theme.dart';

class BackupService {
  /// Exporta toda la base de datos (y opcionalmente fotos) a un archivo JSON local
  /// y abre la hoja de compartir (WhatsApp, Google Drive, correo, etc.).
  static Future<File> exportAndShareBackup({bool includePhotos = true}) async {
    final jsonContent = await DatabaseHelper.instance.exportBackupJson(
      includePhotos: includePhotos,
    );
    final dir = await getApplicationDocumentsDirectory();
    final backupDir = Directory(p.join(dir.path, 'backups'));
    if (!await backupDir.exists()) {
      await backupDir.create(recursive: true);
    }

    final stamp = Formatters.fileDateStamp(DateTime.now(), includeSeconds: true);
    final file = File(p.join(backupDir.path, 'AgroAlmacen_Backup_$stamp.json'));
    await file.writeAsString(jsonContent);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        subject: 'Copia de seguridad - AgroAlmacén Pro',
        text: 'Respaldo completo de base de datos AgroAlmacén Pro ($stamp).',
      ),
    );
    return file;
  }

  /// Permite elegir un archivo JSON de respaldo y restaurarlo atómicamente.
  static Future<bool> pickAndRestoreBackup() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (result == null || result.files.isEmpty) return false;
    final path = result.files.single.path;
    if (path == null) return false;

    final file = File(path);
    final content = await file.readAsString();
    await DatabaseHelper.instance.importBackupJson(content);
    return true;
  }
}
