import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../theme/pos_theme.dart';
import 'package:hugeicons/hugeicons.dart';
import '../widgets/app_icon.dart';

class ProductThumbnail extends StatelessWidget {
  const ProductThumbnail({
    super.key,
    required this.serverUrl,
    required this.imageUrl,
    this.size = 44,
    this.borderRadius = 10,
  });

  final String serverUrl;
  final String? imageUrl;
  final double size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final resolved = PosProduct.resolveImageUrl(serverUrl, imageUrl);
    if (resolved == null) {
      return _placeholder();
    }

    final isDataImg = resolved.startsWith('data:image/') && resolved.contains(';base64,');

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(isDataImg ? 2 : 0),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(color: PosTheme.border),
        ),
        child: isDataImg
            ? Image.memory(
                base64Decode(resolved.split(';base64,').last),
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _placeholder(),
              )
            : Image.network(
                resolved,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _placeholder(),
                loadingBuilder: (_, child, progress) {
                  if (progress == null) return child;
                  return Container(
                    width: size,
                    height: size,
                    color: PosTheme.bg,
                    alignment: Alignment.center,
                    child: SizedBox(
                      width: size * 0.35,
                      height: size * 0.35,
                      child: const CircularProgressIndicator(
                        strokeWidth: 2,
                        color: PosTheme.primary,
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _placeholder() {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: PosTheme.bg,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: PosTheme.border),
      ),
      alignment: Alignment.center,
      child: AppIcon(
        HugeIcons.strokeRoundedPackage,
        size: size * 0.46,
        color: PosTheme.muted,
      ),
    );
  }
}
