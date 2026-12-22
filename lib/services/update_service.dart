import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../theme/app_theme.dart';

class UpdateInfo {
  final String currentVersion;
  final String latestVersion;
  final String releaseTitle;
  final String releaseNotes;
  final String apkDownloadUrl;
  final int? apkSizeBytes;

  const UpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseTitle,
    required this.releaseNotes,
    required this.apkDownloadUrl,
    this.apkSizeBytes,
  });
}

class UpdateService {
  static const String _repoOwner = 'AbelDM';
  static const String _repoName = 'AgroAlmacen-Pro';
  static const String fallbackVersion = '1.2.0';
  static const MethodChannel _channel =
      MethodChannel('com.agroalmacen.agro_almacen_pro/updater');

  static Future<String> getInstalledVersion() async {
    try {
      final v = await _channel.invokeMethod<String>('getAppVersion');
      if (v != null && v.trim().isNotEmpty) return v.trim();
    } catch (_) {
      // En tests o plataformas no-Android usar fallback
    }
    return fallbackVersion;
  }

  /// Compara dos versiones semánticas (ej. "1.2.0" vs "1.1.1").
  /// Retorna >0 si [a] > [b], 0 si iguales, <0 si [a] < [b].
  static int compareVersions(String a, String b) {
    List<int> parse(String v) {
      final clean = v.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first;
      return clean
          .split('.')
          .map((part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
          .toList();
    }

    final pa = parse(a);
    final pb = parse(b);
    final maxLen = pa.length > pb.length ? pa.length : pb.length;
    for (int i = 0; i < maxLen; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  /// Consulta silenciosamente el último Release en GitHub.
  /// Si no hay internet o ya está actualizada, devuelve `null`.
  static Future<UpdateInfo?> checkForUpdate() async {
    final currentVersion = await getInstalledVersion();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);

    try {
      final uri = Uri.parse(
        'https://api.github.com/repos/$_repoOwner/$_repoName/releases/latest',
      );
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      req.headers.set(HttpHeaders.userAgentHeader, 'AgroAlmacen-Pro/$currentVersion');
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;

      final body = await res.transform(utf8.decoder).join();
      final json = jsonDecode(body);
      if (json is! Map<String, dynamic>) return null;

      final tagName = (json['tag_name'] as String?) ?? '';
      if (tagName.isEmpty) return null;

      final latestVersion = tagName.replaceFirst(RegExp(r'^[vV]'), '');
      if (compareVersions(latestVersion, currentVersion) <= 0) {
        return null;
      }

      final assets = (json['assets'] as List?) ?? const [];
      String? apkUrl;
      int? apkSize;
      for (final asset in assets) {
        if (asset is Map<String, dynamic>) {
          final name = (asset['name'] as String?) ?? '';
          if (name.toLowerCase().endsWith('.apk')) {
            apkUrl = asset['browser_download_url'] as String?;
            apkSize = (asset['size'] as num?)?.toInt();
            break;
          }
        }
      }
      if (apkUrl == null || apkUrl.isEmpty) return null;

      return UpdateInfo(
        currentVersion: currentVersion,
        latestVersion: latestVersion,
        releaseTitle: (json['name'] as String?) ?? 'AgroAlmacén Pro v$latestVersion',
        releaseNotes: (json['body'] as String?) ?? '',
        apkDownloadUrl: apkUrl,
        apkSizeBytes: apkSize,
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Descarga el APK al caché local de actualizaciones y lanza el instalador nativo de Android
  /// para actualizar la app sin borrar ni reiniciar los datos SQLite.
  static Future<String> downloadAndInstall(
    UpdateInfo info, {
    void Function(double progress)? onProgress,
  }) async {
    final cacheDir = await getTemporaryDirectory();
    final updatesDir = Directory(p.join(cacheDir.path, 'updates'));
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    }

    final apkPath = p.join(updatesDir.path, 'AgroAlmacen-Pro-v${info.latestVersion}.apk');
    final apkFile = File(apkPath);

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(info.apkDownloadUrl));
      req.headers.set(HttpHeaders.userAgentHeader, 'AgroAlmacen-Pro/${info.currentVersion}');
      final res = await req.close();
      if (res.statusCode != 200) {
        throw HttpException('No se pudo descargar el APK (HTTP ${res.statusCode}).');
      }

      final totalBytes = res.contentLength > 0
          ? res.contentLength
          : (info.apkSizeBytes ?? 0);
      int received = 0;

      final sink = apkFile.openWrite();
      try {
        await for (final chunk in res) {
          sink.add(chunk);
          received += chunk.length;
          if (totalBytes > 0 && onProgress != null) {
            onProgress((received / totalBytes).clamp(0.0, 1.0));
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
    } finally {
      client.close(force: true);
    }

    final result = await _channel.invokeMethod<String>(
      'installApk',
      {'path': apkFile.path},
    );
    return result ?? 'launched';
  }

  /// Muestra un diálogo interactivo para descargar e instalar la actualización en sitio.
  static Future<void> showUpdateDialog(
    BuildContext context,
    UpdateInfo info,
  ) async {
    double progress = 0;
    bool downloading = false;
    String? statusMsg;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          icon: const Icon(Icons.system_update_rounded,
              color: AppColors.primary, size: 40),
          title: Text('Actualización disponible (v${info.latestVersion})'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tu versión actual es v${info.currentVersion}. Hay una nueva versión lista para instalar.',
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.shield_outlined, size: 18, color: AppColors.primary),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Actualización segura: se conservarán intactos todos tus productos, Kardex, deudas y usuarios.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (downloading) ...[
                const SizedBox(height: 16),
                LinearProgressIndicator(value: progress > 0 ? progress : null),
                const SizedBox(height: 6),
                Text(
                  progress > 0
                      ? 'Descargando APK... ${(progress * 100).toStringAsFixed(0)}%'
                      : 'Conectando con GitHub Releases...',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                ),
              ],
              if (statusMsg != null) ...[
                const SizedBox(height: 10),
                Text(
                  statusMsg!,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.warning,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            if (!downloading)
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Más tarde'),
              ),
            ElevatedButton.icon(
              onPressed: downloading
                  ? null
                  : () async {
                      setLocal(() {
                        downloading = true;
                        statusMsg = null;
                        progress = 0;
                      });
                      try {
                        final res = await downloadAndInstall(
                          info,
                          onProgress: (p) => setLocal(() => progress = p),
                        );
                        if (res == 'permission_required') {
                          setLocal(() {
                            downloading = false;
                            statusMsg =
                                'Active "Permitir desde esta fuente" para AgroAlmacén Pro y luego vuelva a tocar "Actualizar ahora".';
                          });
                        } else if (ctx.mounted) {
                          Navigator.pop(ctx);
                        }
                      } catch (e) {
                        setLocal(() {
                          downloading = false;
                          statusMsg = 'Error al descargar/instalar: $e';
                        });
                      }
                    },
              icon: const Icon(Icons.download_rounded),
              label: const Text('Actualizar ahora'),
            ),
          ],
        ),
      ),
    );
  }
}
