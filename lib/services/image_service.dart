import 'dart:convert';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class ImageService {
  static final ImagePicker _picker = ImagePicker();

  /// Captura o selecciona una foto de producto desde cámara o galería y la copia
  /// al directorio privado de documentos de la aplicación.
  static Future<String?> pickAndSaveProductImage(ImageSource source) async {
    return _pickAndSave(
      source: source,
      subFolder: 'product_photos',
      prefix: 'prod',
      maxWidth: 1200,
      maxHeight: 1200,
      imageQuality: 84,
    );
  }

  /// Captura o selecciona una foto de documento físico (guía, factura o solicitud)
  /// con resolución legible para poder ampliarla en pantalla completa.
  static Future<String?> pickAndSaveDocumentImage(
    ImageSource source, {
    String prefix = 'doc',
  }) async {
    return _pickAndSave(
      source: source,
      subFolder: 'document_photos',
      prefix: prefix,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
  }

  static Future<String?> _pickAndSave({
    required ImageSource source,
    required String subFolder,
    required String prefix,
    required double maxWidth,
    required double maxHeight,
    required int imageQuality,
  }) async {
    final picked = await _picker.pickImage(
      source: source,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      imageQuality: imageQuality,
    );
    if (picked == null) return null;

    final appDir = await getApplicationDocumentsDirectory();
    final photosDir = Directory(p.join(appDir.path, subFolder));
    if (!await photosDir.exists()) {
      await photosDir.create(recursive: true);
    }

    final ext = p.extension(picked.path).isEmpty ? '.jpg' : p.extension(picked.path);
    final fileName = '${prefix}_${DateTime.now().millisecondsSinceEpoch}$ext';
    final destPath = p.join(photosDir.path, fileName);

    final copied = await File(picked.path).copy(destPath);
    return copied.path;
  }

  /// Codifica una imagen local en Base64 para incluirla opcionalmente en sincronización con Google Drive.
  static Future<String?> encodeImageToBase64(String? path) async {
    if (path == null || path.isEmpty) return null;
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      return base64Encode(bytes);
    } catch (_) {
      return null;
    }
  }

  /// Restaura una imagen codificada en Base64 dentro del directorio local de la app.
  static Future<String?> restoreImageFromBase64({
    required String base64Data,
    required String subFolder,
    required String fileName,
  }) async {
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final photosDir = Directory(p.join(appDir.path, subFolder));
      if (!await photosDir.exists()) {
        await photosDir.create(recursive: true);
      }
      final safeName = p.basename(fileName);
      final dest = File(p.join(photosDir.path, safeName));
      await dest.writeAsBytes(base64Decode(base64Data), flush: true);
      return dest.path;
    } catch (_) {
      return null;
    }
  }

  static Future<void> deleteLocalImageIfExists(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Ignorar si ya no existe
    }
  }
}
