import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

/// Type alias for HugeIcons icon data (`List<List<dynamic>>`).
typedef AppIconData = List<List<dynamic>>;

/// Standardized icon sizes used across the entire app so HugeIcons are
/// always crisp, balanced, and properly proportioned.
class AppIconSize {
  AppIconSize._();

  static const double xs = 14.0;
  static const double sm = 16.0;
  static const double md = 18.0;
  static const double lg = 20.0;
  static const double nav = 22.0;
  static const double bar = 22.0;
  static const double xl = 28.0;
  static const double empty = 40.0;
}

/// Wrapper around [HugeIcon] that:
/// 1. Wraps the SVG in a `Center` + `SizedBox.square` so parent widgets
///    like `InputDecoration.prefixIcon` (min 48x48), `IconButton`, and
///    `AppBar` can NEVER stretch an icon beyond its intended size.
/// 2. Normalizes ambient `IconTheme` sizes (clamping 24 -> 22 to match
///    Material Icon visual weight, since HugeIcons fill more of the viewBox).
/// 3. Uses a balanced stroke width scaled to the rendered icon size.
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.strokeWidth,
    this.matchTextDirection = false,
  });

  final AppIconData icon;
  final double? size;
  final Color? color;
  final double? strokeWidth;
  final bool matchTextDirection;

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final double rawSize = size ?? (iconTheme.size ?? AppIconSize.lg).clamp(16.0, 22.0);
    final double effectiveSize = rawSize.clamp(14.0, 42.0);
    final Color? effectiveColor = color ?? iconTheme.color;
    final double effectiveStroke = strokeWidth ??
        (effectiveSize <= 16.0
            ? 1.6
            : effectiveSize <= 22.0
                ? 1.75
                : 1.6);

    return Center(
      widthFactor: 1.0,
      heightFactor: 1.0,
      child: SizedBox.square(
        dimension: effectiveSize,
        child: HugeIcon(
          icon: icon,
          size: effectiveSize,
          color: effectiveColor,
          strokeWidth: effectiveStroke,
          matchTextDirection: matchTextDirection,
        ),
      ),
    );
  }
}
