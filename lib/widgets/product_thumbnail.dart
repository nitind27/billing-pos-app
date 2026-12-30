import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/pos_models.dart';
import '../theme/pos_theme.dart';
import 'app_icon.dart';

class ProductThumbnail extends StatelessWidget {
  const ProductThumbnail({
    super.key,
    required this.serverUrl,
    required this.imageUrl,
    this.size = 44,
    this.width,
    this.height,
    this.borderRadius = 10,
  });

  final String serverUrl;
  final String? imageUrl;
  final double size;
  final double? width;
  final double? height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final w = width ?? size;
    final h = height ?? size;
    final minDim = w < h ? w : h;
    final resolved = PosProduct.resolveImageUrl(serverUrl, imageUrl);
    if (resolved == null) {
      return _placeholder(w, h, minDim);
    }

    final isDataImg =
        resolved.startsWith('data:image/') && resolved.contains(';base64,');

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        width: w,
        height: h,
        padding: EdgeInsets.all(isDataImg ? 2 : 0),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(color: PosTheme.border),
        ),
        child: isDataImg
            ? Image.memory(
                base64Decode(resolved.split(';base64,').last),
                width: w,
                height: h,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _placeholder(w, h, minDim),
              )
            : Image.network(
                resolved,
                width: w,
                height: h,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _placeholder(w, h, minDim),
                loadingBuilder: (_, child, progress) {
                  if (progress == null) return child;
                  return Container(
                    width: w,
                    height: h,
                    color: PosTheme.bg,
                    alignment: Alignment.center,
                    child: SizedBox(
                      width: (minDim * 0.34).clamp(14.0, 26.0),
                      height: (minDim * 0.34).clamp(14.0, 26.0),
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

  Widget _placeholder(double w, double h, double minDim) {
    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: PosTheme.bg,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: PosTheme.border),
      ),
      alignment: Alignment.center,
      child: AppIcon(
        HugeIcons.strokeRoundedPackage,
        size: (minDim * 0.42).clamp(16.0, 32.0),
        color: PosTheme.muted,
      ),
    );
  }
}
