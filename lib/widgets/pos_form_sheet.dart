import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

import '../theme/pos_theme.dart';
import '../widgets/app_icon.dart';

class _PosFormSheetController extends GetxController {
  void setSheet(VoidCallback fn) {
    fn();
    if (!isClosed) update();
  }
}

/// Polished, keyboard-safe modal bottom sheet wrapper for all Flutter POS forms.
/// Replaces cramped AlertDialogs and ensures scrollable inputs + sticky actions.
class PosFormSheet {
  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    String? subtitle,
    AppIconData icon = HugeIcons.strokeRoundedNoteEdit,
    Color accentColor = PosTheme.primaryBright,
    required Widget Function(
      BuildContext sheetContext,
      StateSetter setSheetState,
    ) bodyBuilder,
    Widget Function(
      BuildContext sheetContext,
      StateSetter setSheetState,
    )? footerBuilder,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => GetBuilder<_PosFormSheetController>(
        global: false,
        init: _PosFormSheetController(),
        builder: (c) {
          void setS(VoidCallback fn) => c.setSheet(fn);
          final maxH = MediaQuery.sizeOf(ctx).height * 0.9;
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          return Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxH),
              child: Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Dark Ink Header
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
                      decoration: const BoxDecoration(color: PosTheme.ink),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: AppIcon(icon, color: accentColor, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (subtitle != null && subtitle.isNotEmpty)
                                  Text(
                                    subtitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11.5,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: const AppIcon(HugeIcons.strokeRoundedCancel01, color: Colors.white70),
                          ),
                        ],
                      ),
                    ),

                    // Scrollable Form Body
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                        child: bodyBuilder(ctx, setS),
                      ),
                    ),

                    // Optional Pinned Footer CTA
                    if (footerBuilder != null)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
                        decoration: const BoxDecoration(
                          color: Color(0xFFF8FAFC),
                          border: Border(top: BorderSide(color: PosTheme.border)),
                        ),
                        child: footerBuilder(ctx, setS),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
