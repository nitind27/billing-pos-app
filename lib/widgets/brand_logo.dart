import 'package:flutter/material.dart';

import '../config/brand_config.dart';
import 'package:hugeicons/hugeicons.dart';
import '../widgets/app_icon.dart';

class BillBadshahLogo extends StatelessWidget {
  const BillBadshahLogo({
    super.key,
    this.size = 44,
    this.borderRadius = 12,
  });

  final double size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: const Color(0xFF10B981).withValues(alpha: 0.45),
          width: 1.2,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(
          (borderRadius - 1.2).clamp(0, borderRadius),
        ),
        child: Image.asset(
          BrandConfig.logoAsset,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const AppIcon(
            HugeIcons.strokeRoundedReceiptDollar,
            color: Color(0xFF10B981),
          ),
        ),
      ),
    );
  }
}
