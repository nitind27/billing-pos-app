import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/pos_models.dart';
import '../theme/pos_theme.dart';
import 'app_icon.dart';

class HospitalityTableCard extends StatelessWidget {
  const HospitalityTableCard({
    super.key,
    required this.table,
    required this.onTap,
    this.onEdit,
  });

  final DiningTableModel table;
  final VoidCallback onTap;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final kots = table.runningOrders;
    final isBusy = table.status != 'VACANT' || kots.isNotEmpty;
    final hasReady = kots.any((k) => k.status == 'READY');
    final isMerged = kots.any((k) => (k.tableName ?? '').contains('+'));
    final usedSeats = kots.fold<int>(0, (s, k) => s + (k.guestCount ?? 1));
    final cap = table.capacity > 0 ? table.capacity : 4;

    final accent = hasReady
        ? PosTheme.emerald
        : isBusy
        ? const Color(0xFFD97706)
        : const Color(0xFF0F766E);

    final statusLabel = isMerged
        ? 'Merged'
        : hasReady
        ? 'Ready'
        : isBusy
        ? (kots.length > 1 ? '${kots.length} parties' : 'Running')
        : 'Vacant';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: isBusy ? accent.withValues(alpha: 0.38) : const Color(0xFFE8EDF3),
            ),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: isBusy ? 0.12 : 0.05),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        statusLabel,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: accent,
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (onEdit != null)
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: onEdit,
                        child: Container(
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: PosTheme.border),
                          ),
                          child: const AppIcon(
                            HugeIcons.strokeRoundedEdit02,
                            size: 13,
                            color: PosTheme.slate,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: _TableSeatingArt(
                    tableName: table.tableName,
                    capacity: cap,
                    occupied: isBusy ? usedSeats.clamp(0, cap) : 0,
                    accent: accent,
                    busy: isBusy,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  table.areaName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: PosTheme.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isBusy ? '$usedSeats of $cap chairs filled' : '$cap chairs  ·  tap to book',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: PosTheme.muted,
                  ),
                ),
                if (kots.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            kots.length > 1
                                ? '${kots.length} guests · ${kots.first.customerName}'
                                : kots.first.customerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: PosTheme.ink,
                            ),
                          ),
                        ),
                        Text(
                          formatInr(table.combinedRunningTotal),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            color: accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TableSeatingArt extends StatelessWidget {
  const _TableSeatingArt({
    required this.tableName,
    required this.capacity,
    required this.occupied,
    required this.accent,
    required this.busy,
  });

  final String tableName;
  final int capacity;
  final int occupied;
  final Color accent;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final size = math.min(box.maxWidth, box.maxHeight);
        final tableSize = size * 0.46;
        final chairW = size * 0.16;
        final chairH = size * 0.11;
        final radius = size * 0.36;
        final seats = capacity.clamp(2, 10);

        return Center(
          child: SizedBox(
            width: size,
            height: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                for (var i = 0; i < seats; i++)
                  Transform.translate(
                    offset: Offset(
                      math.cos(-math.pi / 2 + (2 * math.pi * i / seats)) * radius,
                      math.sin(-math.pi / 2 + (2 * math.pi * i / seats)) * radius,
                    ),
                    child: _ChairMark(
                      width: chairW,
                      height: chairH,
                      filled: i < occupied,
                      accent: accent,
                    ),
                  ),
                Container(
                  width: tableSize,
                  height: tableSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: busy
                          ? [accent, accent.withValues(alpha: 0.78)]
                          : const [Color(0xFF134E4A), Color(0xFF0F766E)],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.28),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                    border: Border.all(color: Colors.white, width: 3),
                  ),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const AppIcon(
                        HugeIcons.strokeRoundedDiningTable,
                        size: 16,
                        color: Colors.white,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tableName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ChairMark extends StatelessWidget {
  const _ChairMark({
    required this.width,
    required this.height,
    required this.filled,
    required this.accent,
  });

  final double width;
  final double height;
  final bool filled;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: filled ? accent : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: filled ? accent : const Color(0xFFCBD5E1),
        ),
      ),
    );
  }
}
