import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/product.dart';
import '../theme/app_theme.dart';

class ProductAvatar extends StatelessWidget {
  final Product product;
  final double size;

  const ProductAvatar({
    super.key,
    required this.product,
    this.size = 52,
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
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.file(
          File(product.photoPath!),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _fallbackIcon(bgColor, fgColor, isAgro),
        ),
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
