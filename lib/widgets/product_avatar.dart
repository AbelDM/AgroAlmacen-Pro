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
    final hasValidPhoto = product.photoPath != null &&
        product.photoPath!.isNotEmpty &&
        File(product.photoPath!).existsSync();

    final isAgro = product.category == 'Agroquímico';
    final bgColor = isAgro ? AppColors.infoContainer : AppColors.primaryContainer;
    final fgColor = isAgro ? AppColors.info : AppColors.primary;

    if (hasValidPhoto) {
      final img = Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.file(
              File(product.photoPath!),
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
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(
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
        onTap: () => ImageViewerScreen.show(
          context,
          imagePath: product.photoPath!,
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
