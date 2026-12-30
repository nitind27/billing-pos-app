import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/pos_models.dart';
import '../services/offline_sync_service.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/app_icon.dart';

class SyncCenterController extends GetxController {
  SyncCenterController({
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  String? statusBanner;

  OfflineSyncService get sync => posApi.offlineSync;

  String formatStamp(String? iso) {
    if (iso == null || iso.isEmpty) return 'Never';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return iso;
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    return '$d/$mo $h:$m';
  }

  Future<void> pickDailyTime(BuildContext context) async {
    final parts = sync.schedule.dailyTime.split(':');
    final initH = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 22) : 22;
    final initM = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initH, minute: initM),
    );
    if (picked == null) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    await sync.updateSchedule(
      sync.schedule.copyWith(dailyTime: formatted),
    );
    statusBanner = 'Daily cron sync time set to $formatted';
    if (!isClosed) update();
  }

  Future<void> runManualSync() async {
    statusBanner = null;
    update();
    final result = await sync.syncNow(isAuto: false);
    if (isClosed) return;
    if (result.error != null) {
      statusBanner = result.error;
    } else if (result.synced > 0) {
      statusBanner = 'Synced ${result.synced} offline operations ✓';
    } else {
      statusBanner = 'Offline cache refreshed from server ✓';
    }
    if (!isClosed) update();
  }
}

class SyncCenterScreen extends StatelessWidget {
  const SyncCenterScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<SyncCenterController>(
      global: false,
      init: SyncCenterController(posApi: posApi, session: session),
      builder: (c) => Scaffold(
        backgroundColor: PosTheme.bg,
        appBar: AppBar(
          backgroundColor: PosTheme.ink,
          foregroundColor: Colors.white,
          title: const Text(
            'Offline Mode & Cron Sync',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
        body: AnimatedBuilder(
          animation: c.sync,
          builder: (context, _) {
            final snap = c.sync.snapshot;
            final queue = c.sync.queue;
            final cfg = c.sync.schedule;
            final online = c.sync.isOnline;

            return ListView(
              padding: const EdgeInsets.all(14),
              children: [
                // Connection & Cache Overview Card
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: PosTheme.ink,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: online
                                  ? const Color(0xFF065F46)
                                  : const Color(0xFF92400E),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AppIcon(
                                  online
                                      ? HugeIcons.strokeRoundedCloudCheck
                                      : HugeIcons.strokeRoundedCloudOff,
                                  size: 14,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  online
                                      ? 'Online Ready'
                                      : 'Offline Active (Local Mode)',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${c.sync.sqliteActive ? 'SQLite DB • ' : ''}Sync: ${c.formatStamp(cfg.lastSyncedAt)}',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          _StatMini(
                            label: 'Pending Sync',
                            value: '${queue.length}',
                            highlight: queue.isNotEmpty,
                          ),
                          const SizedBox(width: 8),
                          _StatMini(
                            label: 'Cached Items',
                            value: '${snap?.products.length ?? 0}',
                          ),
                          const SizedBox(width: 8),
                          _StatMini(
                            label: 'Cached Bills',
                            value: '${snap?.invoices.length ?? 0}',
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: PosTheme.primary,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: c.sync.isSyncing
                                  ? null
                                  : c.runManualSync,
                              icon: c.sync.isSyncing
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const AppIcon(
                                      HugeIcons.strokeRoundedRepeat,
                                      size: 18,
                                    ),
                              label: Text(
                                c.sync.isSyncing
                                    ? 'Syncing...'
                                    : queue.isNotEmpty
                                    ? 'Sync ${queue.length} Now'
                                    : 'Refresh Cache',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                if (c.statusBanner != null || cfg.lastError != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: (cfg.lastError != null && c.statusBanner == null)
                          ? const Color(0xFFFEF3C7)
                          : const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: (cfg.lastError != null && c.statusBanner == null)
                            ? const Color(0xFFFCD34D)
                            : const Color(0xFF6EE7B7),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            c.statusBanner ?? cfg.lastError ?? '',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: PosTheme.ink,
                            ),
                          ),
                        ),
                        if (c.statusBanner != null)
                          InkWell(
                            onTap: () {
                              c.statusBanner = null;
                              c.update();
                            },
                            child: const AppIcon(
                              HugeIcons.strokeRoundedCancel01,
                              size: 16,
                              color: PosTheme.slate,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 14),

                // Cron Schedule Configuration Card
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: PosTheme.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          AppIcon(
                            HugeIcons.strokeRoundedClock01,
                            color: PosTheme.primary,
                            size: 20,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Scheduled Auto-Sync (Cron Job)',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Work completely offline without internet. Pending bills & stock upload automatically at your chosen time.',
                        style: TextStyle(fontSize: 11.5, color: PosTheme.muted),
                      ),
                      const SizedBox(height: 12),
                      SegmentedButton<OfflineSyncScheduleMode>(
                        segments: const [
                          ButtonSegment(
                            value: OfflineSyncScheduleMode.interval,
                            label: Text('Every N Mins'),
                          ),
                          ButtonSegment(
                            value: OfflineSyncScheduleMode.dailyTime,
                            label: Text('Daily Time'),
                          ),
                          ButtonSegment(
                            value: OfflineSyncScheduleMode.manual,
                            label: Text('Manual'),
                          ),
                        ],
                        selected: {cfg.mode},
                        onSelectionChanged: (sel) {
                          c.sync.updateSchedule(cfg.copyWith(mode: sel.first));
                        },
                      ),
                      const SizedBox(height: 12),
                      if (cfg.mode == OfflineSyncScheduleMode.interval)
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [5, 10, 15, 30, 60]
                              .map(
                                (mins) => ChoiceChip(
                                  label: Text('Every ${mins}m'),
                                  selected: cfg.intervalMinutes == mins,
                                  onSelected: (_) => c.sync.updateSchedule(
                                    cfg.copyWith(intervalMinutes: mins),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      if (cfg.mode == OfflineSyncScheduleMode.dailyTime)
                        InkWell(
                          onTap: () => c.pickDailyTime(context),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: PosTheme.bg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: PosTheme.border),
                            ),
                            child: Row(
                              children: [
                                const AppIcon(
                                  HugeIcons.strokeRoundedAlarmClock,
                                  color: PosTheme.primary,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Daily Server Upload Time',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: PosTheme.muted,
                                        ),
                                      ),
                                      Text(
                                        cfg.dailyTime,
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Text(
                                  'Change',
                                  style: TextStyle(
                                    color: PosTheme.primary,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      const Divider(height: 22),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        value: cfg.syncOnReconnect,
                        onChanged: (v) => c.sync.updateSchedule(
                          cfg.copyWith(syncOnReconnect: v),
                        ),
                        title: const Text(
                          'Auto-sync when internet returns',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: const Text(
                          'Immediately uploads offline bills/stock on Wi-Fi or 4G reconnect',
                          style: TextStyle(fontSize: 11, color: PosTheme.muted),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // Pending Offline Queue
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: PosTheme.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Pending Offline Queue (${queue.length})',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (queue.isNotEmpty)
                            const Text(
                              'Stored on device',
                              style: TextStyle(
                                fontSize: 11,
                                color: PosTheme.amber,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (queue.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: Text(
                              'All local bills & stock are synced with server ✓',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: PosTheme.emerald,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        )
                      else
                        ...queue.map(
                          (op) => Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: PosTheme.bg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: PosTheme.border),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        op.label,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                        ),
                                      ),
                                      Text(
                                        '${op.type} • ${c.formatStamp(op.createdAt)}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: PosTheme.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: const AppIcon(
                                    HugeIcons.strokeRoundedDelete02,
                                    size: 20,
                                    color: PosTheme.danger,
                                  ),
                                  tooltip: 'Remove from queue',
                                  onPressed: () =>
                                      c.sync.removeQueuedOp(op.clientOpId),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StatMini extends StatelessWidget {
  const _StatMini({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: highlight
              ? const Color(0xFF92400E).withValues(alpha: 0.45)
              : Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
            Text(
              label,
              style: const TextStyle(color: Colors.white70, fontSize: 10.5),
            ),
          ],
        ),
      ),
    );
  }
}
