import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/product.dart';
import '../theme/app_theme.dart';
import 'image_viewer_screen.dart';

class ProductAvatar extends StatelessWidget {
  final Product product;
  final double size;
  final bool enableZoomOnTap;

  const ProductAvatar({
    super.key,
    required this.product,
    this.size = 52,
    this.enableZoomOnTap = true,
  });

  @override
  Widget build(BuildContext context) {
    final validPhotos = product.allPhotoPaths
        .where((p) => p.isNotEmpty && File(p).existsSync())
        .toList();

    final isAgro = product.category == 'Agroquímico';
    final bgColor = isAgro ? AppColors.infoContainer : AppColors.primaryContainer;
    final fgColor = isAgro ? AppColors.info : AppColors.primary;

    if (validPhotos.isNotEmpty) {
      final img = Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.file(
              File(validPhotos.first),
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _fallbackIcon(bgColor, fgColor, isAgro),
            ),
          ),
          if (enableZoomOnTap)
            Positioned(
              right: 2,
              bottom: 2,
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: validPhotos.length > 1 ? 4 : 2,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: validPhotos.length > 1
                    ? Text(
                        '${validPhotos.length}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      )
                    : const Icon(
                        Icons.zoom_in_rounded,
                        size: 12,
                        color: Colors.white,
                      ),
              ),
            ),
        ],
      );

      if (!enableZoomOnTap) return img;

      return GestureDetector(
        onTap: () => ImageViewerScreen.showGallery(
          context,
          imagePaths: validPhotos,
          title: product.name,
          subtitle: '${product.category} • ${product.presentationSummary}',
        ),
        child: img,
      );
    }

    return _fallbackIcon(bgColor, fgColor, isAgro);
  }

  Widget _fallbackIcon(Color bgColor, Color fgColor, bool isAgro) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        isAgro ? Icons.science_rounded : Icons.eco_rounded,
        color: fgColor,
        size: size * 0.52,
      ),
    );
  }
}
