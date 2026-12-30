import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/pos_models.dart';
import '../theme/pos_theme.dart';
import 'app_icon.dart';

class HospitalityTableCard extends StatefulWidget {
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
  State<HospitalityTableCard> createState() => _HospitalityTableCardState();
}

class _HospitalityTableCardState extends State<HospitalityTableCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1900),
    );
    _syncAnim();
  }

  @override
  void didUpdateWidget(covariant HospitalityTableCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnim();
  }

  void _syncAnim() {
    final isBusy =
        widget.table.status != 'VACANT' || widget.table.runningOrders.isNotEmpty;
    if (isBusy) {
      if (!_pulseCtrl.isAnimating) {
        _pulseCtrl.repeat(reverse: true);
      }
    } else {
      _pulseCtrl.stop();
      _pulseCtrl.value = 0;
    }
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final table = widget.table;
    final kots = table.runningOrders;
    final isBusy = table.status != 'VACANT' || kots.isNotEmpty;
    final hasReady = kots.any((k) => k.status == 'READY');
    final isMerged = kots.any((k) => (k.tableName ?? '').contains('+'));
    final cap = table.capacity > 0 ? table.capacity : 4;
    final usedSeats = isBusy
        ? kots.fold<int>(0, (s, k) => s + (k.guestCount ?? 1)).clamp(0, cap)
        : 0;
    final freeSeats = (cap - usedSeats).clamp(0, cap);

    final accent = hasReady
        ? PosTheme.emerald
        : isBusy
        ? const Color(0xFFEA580C)
        : const Color(0xFF0D9488);

    final statusLabel = isMerged
        ? 'Merged'
        : hasReady
        ? 'Ready'
        : isBusy
        ? (kots.length > 1 ? '${kots.length} Groups' : 'Occupied')
        : 'Free ($freeSeats)';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: widget.onTap,
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isBusy
                  ? [Colors.white, accent.withValues(alpha: 0.06)]
                  : const [Colors.white, Color(0xFFF8FAFC)],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isBusy
                  ? accent.withValues(alpha: 0.42)
                  : const Color(0xFFE2E8F0),
              width: isBusy ? 1.4 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: isBusy ? 0.14 : 0.06),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(9, 8, 9, 8),
          child: Column(
            children: [
              // Compact Header Row
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          statusLabel,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '$usedSeats/$cap',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w900,
                      color: isBusy ? accent : PosTheme.muted,
                    ),
                  ),
                  if (widget.onEdit != null) ...[
                    const SizedBox(width: 4),
                    InkWell(
                      borderRadius: BorderRadius.circular(7),
                      onTap: widget.onEdit,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(color: PosTheme.border),
                        ),
                        child: const AppIcon(
                          HugeIcons.strokeRoundedEdit02,
                          size: 12,
                          color: PosTheme.slate,
                        ),
                      ),
                    ),
                  ],
                ],
              ),

              // 3D Isometric Dining Table + Occupied / Free Chairs
              Expanded(
                child: AnimatedBuilder(
                  animation: _pulseCtrl,
                  builder: (_, _) => _DiningTable3DGraphic(
                    tableName: table.tableName,
                    capacity: cap,
                    occupied: usedSeats,
                    accent: accent,
                    busy: isBusy,
                    pulse: _pulseCtrl.value,
                  ),
                ),
              ),

              // Compact Footer Strip
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                decoration: BoxDecoration(
                  color: isBusy
                      ? accent.withValues(alpha: 0.10)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: kots.isNotEmpty
                    ? Row(
                        children: [
                          Expanded(
                            child: Text(
                              kots.length > 1
                                  ? '${kots.length} guests · ${kots.first.customerName}'
                                  : kots.first.customerName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: PosTheme.ink,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            formatInr(table.combinedRunningTotal),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: accent,
                            ),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: Text(
                              table.areaName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: PosTheme.slate,
                              ),
                            ),
                          ),
                          Text(
                            '$freeSeats Free',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: accent,
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DiningTable3DGraphic extends StatelessWidget {
  const _DiningTable3DGraphic({
    required this.tableName,
    required this.capacity,
    required this.occupied,
    required this.accent,
    required this.busy,
    required this.pulse,
  });

  final String tableName;
  final int capacity;
  final int occupied;
  final Color accent;
  final bool busy;
  final double pulse;

  @override
  Widget build(BuildContext context) {
    final total = capacity.clamp(1, 10);
    final topSeats = (total / 2).ceil();
    final bottomSeats = total - topSeats;

    final tableTopColors = busy
        ? [accent, Color.lerp(accent, const Color(0xFF0F172A), 0.25)!]
        : const [Color(0xFF1E293B), Color(0xFF0F172A)];
    final tableRimColor = busy
        ? Color.lerp(accent, Colors.black, 0.42)!
        : const Color(0xFF020617);

    // Subtle 3D tilt + floating lift when running
    final liftY = busy ? -1.5 * pulse : 0.0;

    return Center(
      child: Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0022)
          ..rotateX(0.24)
          ..translateByDouble(0.0, liftY, 0.0, 1.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Top row of 3D chairs (seat indices 0 .. topSeats - 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < topSeats; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  _Chair3DSeat(
                    filled: i < occupied,
                    topSide: true,
                    accent: accent,
                    pulse: pulse,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 4),

            // 3D Beveled Dining Tabletop with rim shadow
            Container(
              width: total >= 6 ? 116 : 92,
              height: 44,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(13),
                boxShadow: [
                  BoxShadow(
                    color: (busy ? accent : const Color(0xFF0F172A))
                        .withValues(alpha: busy ? 0.26 + (0.08 * pulse) : 0.18),
                    blurRadius: 10,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  // Bottom 3D depth rim
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    top: 4,
                    child: Container(
                      decoration: BoxDecoration(
                        color: tableRimColor,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  // Top table surface
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    bottom: 4,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: tableTopColors,
                        ),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.35),
                          width: 1.2,
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const AppIcon(
                            HugeIcons.strokeRoundedDiningTable,
                            size: 14,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              tableName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            if (bottomSeats > 0) ...[
              const SizedBox(height: 4),
              // Bottom row of 3D chairs (seat indices topSeats .. total - 1)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var j = 0; j < bottomSeats; j++) ...[
                    if (j > 0) const SizedBox(width: 6),
                    _Chair3DSeat(
                      filled: (topSeats + j) < occupied,
                      topSide: false,
                      accent: accent,
                      pulse: pulse,
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Chair3DSeat extends StatelessWidget {
  const _Chair3DSeat({
    required this.filled,
    required this.topSide,
    required this.accent,
    required this.pulse,
  });

  final bool filled;
  final bool topSide;
  final Color accent;
  final double pulse;

  @override
  Widget build(BuildContext context) {
    final seatColor = filled ? accent : const Color(0xFFE2E8F0);
    final backColor = filled
        ? Color.lerp(accent, Colors.black, 0.22)!
        : const Color(0xFF94A3B8);

    final backrest = Container(
      width: 17,
      height: 4,
      decoration: BoxDecoration(
        color: backColor,
        borderRadius: BorderRadius.circular(3),
      ),
    );

    final cushion = AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      width: 16,
      height: 11,
      decoration: BoxDecoration(
        color: seatColor,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: filled ? Colors.white : const Color(0xFFCBD5E1),
          width: filled ? 1.1 : 0.9,
        ),
        boxShadow: filled
            ? [
                BoxShadow(
                  color: accent.withValues(alpha: 0.28 + (0.14 * pulse)),
                  blurRadius: 5,
                  offset: const Offset(0, 1),
                ),
              ]
            : null,
      ),
      alignment: Alignment.center,
      child: filled
          ? const Icon(Icons.person_rounded, size: 9, color: Colors.white)
          : null,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: topSide
          ? [backrest, const SizedBox(height: 1.5), cushion]
          : [cushion, const SizedBox(height: 1.5), backrest],
    );
  }
}
