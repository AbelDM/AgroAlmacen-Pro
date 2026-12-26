import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

class UpdateInfo {
  final String currentVersion;
  final String latestVersion;
  final String releaseTitle;
  final String releaseNotes;
  final String apkDownloadUrl;
  final String releasePageUrl;
  final int? apkSizeBytes;

  const UpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseTitle,
    required this.releaseNotes,
    required this.apkDownloadUrl,
    required this.releasePageUrl,
    this.apkSizeBytes,
  });
}

class UpdateService {
  static const String _repoOwner = 'AbelDM';
  static const String _repoName = 'AgroAlmacen-Pro';
  static const String fallbackVersion = '1.6.0';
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

  /// Compara dos versiones semánticas (ej. "1.3.1" vs "1.2.1").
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
      // Preferir el APK universal ARM sin x86_64 (compatible con 100% de teléfonos),
      // o el primero disponible si solo hay uno.
      for (final asset in assets) {
        if (asset is Map<String, dynamic>) {
          final name = ((asset['name'] as String?) ?? '').toLowerCase();
          if (name.endsWith('.apk')) {
            final url = asset['browser_download_url'] as String?;
            final size = (asset['size'] as num?)?.toInt();
            if (apkUrl == null || !name.contains('arm64')) {
              apkUrl = url;
              apkSize = size;
            }
          }
        }
      }
      if (apkUrl == null || apkUrl.isEmpty) return null;

      final releasePage = (json['html_url'] as String?) ??
          'https://github.com/$_repoOwner/$_repoName/releases/tag/$tagName';

      return UpdateInfo(
        currentVersion: currentVersion,
        latestVersion: latestVersion,
        releaseTitle: (json['name'] as String?) ?? 'AgroAlmacén Pro v$latestVersion',
        releaseNotes: (json['body'] as String?) ?? '',
        apkDownloadUrl: apkUrl,
        releasePageUrl: releasePage,
        apkSizeBytes: apkSize,
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Abre el enlace directo de descarga del APK en el navegador del teléfono.
  /// Al instalar el APK descargado (mismo Keystore oficial), Android actualiza
  /// la app sin borrar ni reiniciar los datos SQLite.
  static Future<void> openDownloadUrl(String url) async {
    await _channel.invokeMethod<bool>('openUrl', {'url': url});
  }

  /// Muestra un diálogo interactivo para descargar e instalar la actualización en sitio.
  static Future<void> showUpdateDialog(
    BuildContext context,
    UpdateInfo info,
  ) async {
    final sizeMb = info.apkSizeBytes != null
        ? ' (${(info.apkSizeBytes! / (1024 * 1024)).toStringAsFixed(1)} MB)'
        : '';

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.system_update_rounded,
            color: AppColors.primary, size: 40),
        title: Text('Nueva versión v${info.latestVersion}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tu versión actual es v${info.currentVersion}. Hay una nueva versión disponible$sizeMb.',
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.shield_outlined, size: 18, color: AppColors.primary),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '1) Espera a que termine al 100% la descarga.\n'
                      '2) Ábrelo desde tu Administrador de Archivos (carpeta Download), no desde la notificación del navegador.\n'
                      '3) Android actualizará conservando todos tus datos.',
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
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Más tarde'),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              try {
                await openDownloadUrl(info.apkDownloadUrl);
                if (ctx.mounted) Navigator.pop(ctx);
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(content: Text('No se pudo abrir la descarga: $e')),
                  );
                }
              }
            },
            icon: const Icon(Icons.download_rounded),
            label: const Text('Descargar APK'),
          ),
        ],
      ),
    );
  }
}
