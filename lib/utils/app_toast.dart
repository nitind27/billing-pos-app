import 'package:flutter/material.dart';
import 'package:toastification/toastification.dart';

import '../theme/pos_theme.dart';

/// Centralized toast helper using `toastification: ^3.2.2`.
/// Replaces all `ScaffoldMessenger.showSnackBar` / `Get.snackbar` calls.
class AppToast {
  AppToast._();

  static void show(
    String message, {
    BuildContext? context,
    String? title,
    ToastificationType? type,
    Color? backgroundColor,
    Duration duration = const Duration(seconds: 3),
    AlignmentGeometry alignment = Alignment.topCenter,
    ToastificationStyle style = ToastificationStyle.flatColored,
  }) {
    final resolvedType = type ?? _inferType(backgroundColor);

    toastification.show(
      context: context,
      type: resolvedType,
      style: style,
      title: title != null && title.isNotEmpty
          ? Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
            )
          : Text(
              message,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
      description: title != null && title.isNotEmpty
          ? Text(
              message,
              style: const TextStyle(fontSize: 12.5),
            )
          : null,
      alignment: alignment,
      autoCloseDuration: duration,
      animationDuration: const Duration(milliseconds: 280),
      borderRadius: BorderRadius.circular(14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      showProgressBar: false,
      closeOnClick: true,
      dragToClose: true,
      pauseOnHover: true,
    );
  }

  static void success(
    String message, {
    BuildContext? context,
    String? title,
    Duration duration = const Duration(seconds: 3),
  }) {
    show(
      message,
      context: context,
      title: title,
      type: ToastificationType.success,
      duration: duration,
    );
  }

  static void error(
    String message, {
    BuildContext? context,
    String? title,
    Duration duration = const Duration(seconds: 4),
  }) {
    show(
      message,
      context: context,
      title: title,
      type: ToastificationType.error,
      duration: duration,
    );
  }

  static void warning(
    String message, {
    BuildContext? context,
    String? title,
    Duration duration = const Duration(seconds: 3),
  }) {
    show(
      message,
      context: context,
      title: title,
      type: ToastificationType.warning,
      duration: duration,
    );
  }

  static void info(
    String message, {
    BuildContext? context,
    String? title,
    Duration duration = const Duration(seconds: 3),
  }) {
    show(
      message,
      context: context,
      title: title,
      type: ToastificationType.info,
      duration: duration,
    );
  }

  static ToastificationType _inferType(Color? color) {
    if (color == null) return ToastificationType.info;
    final val = color.toARGB32();
    if (val == PosTheme.primary.toARGB32() ||
        val == PosTheme.primaryDark.toARGB32() ||
        val == PosTheme.primaryBright.toARGB32() ||
        val == PosTheme.emerald.toARGB32() ||
        val == Colors.green.toARGB32() ||
        val == const Color(0xFF059669).toARGB32() ||
        val == const Color(0xFF10B981).toARGB32() ||
        val == const Color(0xFF16A34A).toARGB32()) {
      return ToastificationType.success;
    }
    if (val == PosTheme.danger.toARGB32() ||
        val == PosTheme.dangerDark.toARGB32() ||
        val == Colors.red.toARGB32() ||
        val == const Color(0xFFE11D48).toARGB32() ||
        val == const Color(0xFFDC2626).toARGB32()) {
      return ToastificationType.error;
    }
    if (val == PosTheme.amber.toARGB32() ||
        val == Colors.orange.toARGB32() ||
        val == const Color(0xFFD97706).toARGB32()) {
      return ToastificationType.warning;
    }
    return ToastificationType.info;
  }
}
