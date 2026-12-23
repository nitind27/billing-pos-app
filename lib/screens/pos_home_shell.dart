import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../models/scanner_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import 'bills_screen.dart';
import 'dashboard_screen.dart';
import 'ledger_screen.dart';
import 'mobile_billing_screen.dart';
import 'more_menu_screen.dart';
import 'pair_screen.dart';
import 'scanner_screen.dart';
import 'stock_manager_screen.dart';
import 'sync_center_screen.dart';

class PosHomeShell extends StatefulWidget {
  const PosHomeShell({
    super.key,
    required this.posApi,
    required this.session,
    required this.onSessionUpdated,
    required this.onLogout,
  });

  final PosApi posApi;
  final UserSession session;
  final ValueChanged<UserSession> onSessionUpdated;
  final VoidCallback onLogout;

  @override
  State<PosHomeShell> createState() => _PosHomeShellState();
}

class _PosHomeShellState extends State<PosHomeShell> {
  int _tabIndex = 0;
  final ValueNotifier<int> _voiceOpenNotifier = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _syncSessionProfile();
  }

  @override
  void dispose() {
    _voiceOpenNotifier.dispose();
    super.dispose();
  }

  Future<void> _syncSessionProfile() async {
    try {
      final refreshed = await widget.posApi.refreshMe(widget.session);
      if (mounted) widget.onSessionUpdated(refreshed);
    } catch (_) {
      // Ignore transient refresh failures when offline
    }
  }

  Future<void> _openPcScanner({bool forcePair = false}) async {
    var station = forcePair
        ? null
        : (widget.session.linkedStation ??
            await widget.posApi.scannerApi.loadSavedStation());

    while (mounted) {
      if (station == null) {
        if (!mounted) return;
        final paired = await Navigator.of(context).push<PairedStation>(
          MaterialPageRoute(
            builder: (ctx) => PairScreen(
              api: widget.posApi.scannerApi,
              onBack: () => Navigator.of(ctx).pop(null),
              onPaired: (s) => Navigator.of(ctx).pop(s),
            ),
          ),
        );
        if (paired == null || !mounted) return;
        station = paired;
        widget.onSessionUpdated(
          widget.session.copyWith(linkedStation: paired),
        );
      }

      if (!mounted) return;
      var switchRequested = false;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (ctx) => ScannerScreen(
            api: widget.posApi.scannerApi,
            station: station!,
            onStationUpdated: (updated) {
              station = updated;
              widget.onSessionUpdated(
                widget.session.copyWith(linkedStation: updated),
              );
            },
            onUnpair: () async {
              switchRequested = true;
              await widget.posApi.scannerApi.clearStation();
              widget.onSessionUpdated(
                widget.session.copyWith(clearLinkedStation: true),
              );
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
          ),
        ),
      );
      if (!switchRequested) return;
      station = null;
    }
  }

  List<_NavEntry> _buildTabs() {
    final s = widget.session;
    if (s.role == 'SCANNER_STAFF') {
      return [
        _NavEntry(
          label: 'Stock',
          icon: Icons.inventory_2_rounded,
          builder: () => StockManagerScreen(posApi: widget.posApi, session: s),
        ),
        _NavEntry(
          label: 'PC Scanner',
          icon: Icons.qr_code_scanner_rounded,
          builder: () => _ScannerLaunchTab(
            station: s.linkedStation,
            onLaunch: _openPcScanner,
          ),
        ),
        _NavEntry(
          label: 'Account',
          icon: Icons.menu_rounded,
          builder: () => MoreMenuScreen(
            posApi: widget.posApi,
            session: s,
            onStoreUpdated: (st) => widget.onSessionUpdated(s.copyWith(store: st)),
            onOpenPcScanner: _openPcScanner,
            onLogout: widget.onLogout,
          ),
        ),
      ];
    }

    if (s.role == 'CASHIER') {
      final hasCredit = s.store?.features.enableCreditLedger ?? true;
      return [
        _NavEntry(
          label: 'Home',
          icon: Icons.home_rounded,
          builder: () => DashboardScreen(
            posApi: widget.posApi,
            session: s,
            onGoToStock: () => setState(() => _tabIndex = 1),
            onGoToBills: () => setState(() => _tabIndex = 2),
            onGoToBilling: () => setState(() => _tabIndex = 1),
            onOpenVoiceBill: () {
              setState(() => _tabIndex = 1);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                _voiceOpenNotifier.value++;
              });
            },
            onStoreUpdated: (st) => widget.onSessionUpdated(s.copyWith(store: st)),
          ),
        ),
        _NavEntry(
          label: 'POS Bill',
          icon: Icons.point_of_sale_rounded,
          builder: () => MobileBillingScreen(
            posApi: widget.posApi,
            session: s,
            onOpenPcScanner: _openPcScanner,
            voiceTrigger: _voiceOpenNotifier,
          ),
        ),
        _NavEntry(
          label: 'Bills',
          icon: Icons.receipt_long_rounded,
          builder: () => BillsScreen(posApi: widget.posApi, session: s),
        ),
        if (hasCredit)
          _NavEntry(
            label: 'Udhaar',
            icon: Icons.menu_book_rounded,
            builder: () => LedgerScreen(posApi: widget.posApi, session: s),
          ),
        _NavEntry(
          label: 'More',
          icon: Icons.grid_view_rounded,
          builder: () => MoreMenuScreen(
            posApi: widget.posApi,
            session: s,
            onStoreUpdated: (st) => widget.onSessionUpdated(s.copyWith(store: st)),
            onOpenPcScanner: _openPcScanner,
            onLogout: widget.onLogout,
          ),
        ),
      ];
    }

    // STORE_OWNER / MANAGER / SUPER_ADMIN — Command Center First + Full POS
    return [
      _NavEntry(
        label: 'Home',
        icon: Icons.home_rounded,
        builder: () => DashboardScreen(
          posApi: widget.posApi,
          session: s,
          onGoToStock: () => setState(() => _tabIndex = 2),
          onGoToBills: () => setState(() => _tabIndex = 3),
          onGoToBilling: () => setState(() => _tabIndex = 1),
          onOpenVoiceBill: () {
            setState(() => _tabIndex = 1);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _voiceOpenNotifier.value++;
            });
          },
          onStoreUpdated: (st) => widget.onSessionUpdated(s.copyWith(store: st)),
        ),
      ),
      _NavEntry(
        label: 'POS Bill',
        icon: Icons.point_of_sale_rounded,
        builder: () => MobileBillingScreen(
          posApi: widget.posApi,
          session: s,
          onOpenPcScanner: _openPcScanner,
          voiceTrigger: _voiceOpenNotifier,
        ),
      ),
      _NavEntry(
        label: 'Stock',
        icon: Icons.inventory_2_rounded,
        builder: () => StockManagerScreen(posApi: widget.posApi, session: s),
      ),
      _NavEntry(
        label: 'Bills',
        icon: Icons.receipt_long_rounded,
        builder: () => BillsScreen(posApi: widget.posApi, session: s),
      ),
      _NavEntry(
        label: 'More',
        icon: Icons.grid_view_rounded,
        builder: () => MoreMenuScreen(
          posApi: widget.posApi,
          session: s,
          onStoreUpdated: (st) => widget.onSessionUpdated(s.copyWith(store: st)),
          onOpenPcScanner: _openPcScanner,
          onLogout: widget.onLogout,
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _buildTabs();
    final safeIdx = _tabIndex.clamp(0, tabs.length - 1);
    final storeName = widget.session.store?.name ?? 'VastraBill POS';

    return Scaffold(
      backgroundColor: PosTheme.bg,
      appBar: AppBar(
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        elevation: 0,
        titleSpacing: 14,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: PosTheme.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.point_of_sale_rounded,
                color: Colors.white,
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    storeName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '${widget.session.name} • ${widget.session.roleLabel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: Color(0xFF6EE7B7),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          AnimatedBuilder(
            animation: widget.posApi.offlineSync,
            builder: (context, _) {
              final sync = widget.posApi.offlineSync;
              final pending = sync.queue.length;
              final online = sync.isOnline;
              final syncing = sync.isSyncing;
              final Color pillBg = syncing
                  ? const Color(0xFF312E81)
                  : !online || pending > 0
                  ? const Color(0xFF92400E)
                  : const Color(0xFF065F46);
              final label = syncing
                  ? 'Syncing'
                  : !online
                  ? (pending > 0 ? 'Offline • $pending' : 'Offline')
                  : (pending > 0 ? 'Sync $pending' : 'Online');

              return Padding(
                padding: const EdgeInsets.only(right: 4),
                child: InkWell(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SyncCenterScreen(
                        posApi: widget.posApi,
                        session: widget.session,
                      ),
                    ),
                  ),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: pillBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          syncing
                              ? Icons.sync_rounded
                              : online
                              ? Icons.cloud_done_rounded
                              : Icons.cloud_off_rounded,
                          size: 13,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          IconButton(
            onPressed: _openPcScanner,
            tooltip: 'Wireless PC Scanner Mode',
            icon: const Icon(
              Icons.qr_code_scanner_rounded,
              color: Color(0xFF34D399),
            ),
          ),
        ],
      ),
      body: tabs[safeIdx].builder(),
      bottomNavigationBar: NavigationBarTheme(
        data: NavigationBarThemeData(
          height: 62,
          labelTextStyle: WidgetStateProperty.all(
            const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        child: NavigationBar(
          selectedIndex: safeIdx,
          backgroundColor: Colors.white,
          indicatorColor: PosTheme.primarySoft,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: (idx) {
            setState(() => _tabIndex = idx);
            if (idx == 0) _syncSessionProfile();
          },
          destinations: tabs
              .map(
                (t) => NavigationDestination(
                  icon: Icon(t.icon, color: PosTheme.muted, size: 21),
                  selectedIcon: Icon(t.icon, color: PosTheme.primary, size: 21),
                  label: t.label,
                ),
              )
              .toList(),
        ),
      ),
    );
  }
}

class _NavEntry {
  _NavEntry({
    required this.label,
    required this.icon,
    required this.builder,
  });

  final String label;
  final IconData icon;
  final Widget Function() builder;
}

class _ScannerLaunchTab extends StatelessWidget {
  const _ScannerLaunchTab({
    required this.station,
    required this.onLaunch,
  });

  final PairedStation? station;
  final VoidCallback onLaunch;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: PosTheme.ink,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.qr_code_scanner_rounded,
                color: Color(0xFF34D399),
                size: 64,
              ),
              const SizedBox(height: 14),
              const Text(
                'Wireless PC Scanner Station',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                station != null
                    ? 'Station Ready: ${station!.stationLabel} (${station!.stationCode})'
                    : 'Scan PC QR code to link your phone to Billing & Stock',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 12.5),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: PosTheme.emerald,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 14,
                  ),
                ),
                onPressed: onLaunch,
                icon: const Icon(Icons.camera_alt_rounded),
                label: Text(
                  station != null ? 'Open Camera Scanner' : 'Pair & Open Scanner',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
