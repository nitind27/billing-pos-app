import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../theme/pos_theme.dart';
import 'app_icon.dart';

class PosFilterOption<T> {
  const PosFilterOption({
    required this.value,
    required this.label,
    this.count,
    this.dotColor,
  });

  final T value;
  final String label;
  final int? count;
  final Color? dotColor;
}

/// Visible filter control. Short lists wrap in place. Longer lists open a
/// labeled picker so the user never has to discover a hidden horizontal slide.
class PosFilterBar<T> extends StatelessWidget {
  const PosFilterBar({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.activeColor = PosTheme.ink,
    this.height = 36,
    this.padding = EdgeInsets.zero,
    this.showHint = false,
    this.pickerLabel = 'Choose',
  });

  final List<PosFilterOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final Color activeColor;
  final double height;
  final EdgeInsetsGeometry padding;
  final bool showHint;
  final String pickerLabel;

  PosFilterOption<T>? get _selectedOption {
    for (final opt in options) {
      if (opt.value == selected) return opt;
    }
    return options.isEmpty ? null : options.first;
  }

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();

    final usePicker = options.length > 6;
    return Padding(
      padding: padding,
      child: usePicker ? _buildPicker(context) : _buildWrap(),
    );
  }

  Widget _buildWrap() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final opt in options) _chip(opt),
      ],
    );
  }

  Widget _chip(PosFilterOption<T> opt) {
    final isSel = opt.value == selected;
    final accent = opt.dotColor ?? activeColor;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => onSelected(opt.value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          constraints: BoxConstraints(minHeight: height.clamp(32, 42)),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: isSel ? accent : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSel ? accent : const Color(0xFFE8EDF3),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (opt.dotColor != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: isSel ? Colors.white : opt.dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                opt.label,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.1,
                  fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
                  color: isSel ? Colors.white : PosTheme.slate,
                ),
              ),
              if (opt.count != null) ...[
                const SizedBox(width: 6),
                Container(
                  constraints: const BoxConstraints(minWidth: 18),
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: isSel
                        ? Colors.white.withValues(alpha: 0.2)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '${opt.count}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: isSel ? Colors.white : PosTheme.ink,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPicker(BuildContext context) {
    final current = _selectedOption;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openPicker(context),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE8EDF3)),
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: activeColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Center(
                  child: AppIcon(
                    HugeIcons.strokeRoundedFilterHorizontal,
                    size: 16,
                    color: activeColor,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      showHint ? 'Filter  ·  tap to choose' : 'Tap to choose',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: PosTheme.muted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      current?.label ?? pickerLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: PosTheme.ink,
                      ),
                    ),
                  ],
                ),
              ),
              if (current?.count != null)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    '${current!.count}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: activeColor,
                    ),
                  ),
                ),
              const AppIcon(
                HugeIcons.strokeRoundedArrowDown01,
                size: 18,
                color: PosTheme.slate,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openPicker(BuildContext context) async {
    final picked = await showModalBottomSheet<T>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2E8F0),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  pickerLabel,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: PosTheme.ink,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Ek option tap karke select karein',
                  style: TextStyle(fontSize: 12, color: PosTheme.muted),
                ),
                const SizedBox(height: 14),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.55,
                  ),
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final opt in options)
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => Navigator.pop(ctx, opt.value),
                            child: _chip(opt),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null) onSelected(picked);
  }
}

/// Two-or-more equal-width segmented tabs for view switching.
class PosSegmentedTabs extends StatelessWidget {
  const PosSegmentedTabs({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
    this.activeColor = PosTheme.ink,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFEEF2F6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(11),
                onTap: () => onSelected(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    color: selectedIndex == i ? activeColor : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    labels[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: selectedIndex == i ? Colors.white : PosTheme.slate,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
