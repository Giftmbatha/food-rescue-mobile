import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// Shared image widget for food listings.
///
/// Handles the three states every listing image needs:
/// - no image available -> neutral placeholder
/// - image loading -> progress indicator
/// - image failed -> error icon
class ListingImage extends StatelessWidget {
  final List<String> imageUrls;
  final int index;
  final double? width;
  final double? height;
  final BoxFit fit;
  final double borderRadius;
  final double? cacheWidth;
  final double? iconSize;
  final IconData placeholderIcon;

  const ListingImage({
    super.key,
    required this.imageUrls,
    this.index = 0,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius = 10,
    this.cacheWidth,
    this.iconSize,
    this.placeholderIcon = Icons.fastfood_outlined,
  });

  String? get _url {
    if (index < 0 || index >= imageUrls.length) {
      return null;
    }

    final value = imageUrls[index].trim();

    return value.isEmpty ? null : value;
  }

  @override
  Widget build(BuildContext context) {
    final url = _url;

    if (url == null) {
      return _placeholder();
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Image.network(
        url,
        width: width,
        height: height,
        fit: fit,
        cacheWidth: cacheWidth?.round(),
        loadingBuilder: (context, child, progress) {
          if (progress == null) {
            return child;
          }

          final total = progress.expectedTotalBytes;

          return _frame(
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  value: total != null && total > 0
                      ? progress.cumulativeBytesLoaded / total
                      : null,
                ),
              ),
            ),
          );
        },
        errorBuilder: (_, __, ___) {
          return _placeholder(showError: true);
        },
      ),
    );
  }

  Widget _frame({required Widget child}) {
    return Container(
      width: width,
      height: height,
      color: AppColors.mint,
      alignment: Alignment.center,
      child: child,
    );
  }

  Widget _placeholder({bool showError = false}) {
    final resolvedIconSize = iconSize ??
        ((width ?? height ?? 40).clamp(18, 70).toDouble() * 0.5);

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppColors.mint,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      alignment: Alignment.center,
      child: Icon(
        showError ? Icons.broken_image_outlined : placeholderIcon,
        size: resolvedIconSize,
        color: AppColors.leaf,
      ),
    );
  }
}
