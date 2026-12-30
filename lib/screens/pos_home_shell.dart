import 'dart:async';

import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../models/scanner_models.dart';
import '../services/pos_api.dart';
import '../services/realtime_socket_service.dart';
import '../theme/pos_theme.dart';
import '../widgets/brand_logo.dart';
import 'bills_screen.dart';
import 'dashboard_screen.dart';
import 'kitchen_orders_screen.dart';
import 'ledger_screen.dart';
import 'live_orders_screen.dart';
import 'mobile_billing_screen.dart';
import 'more_menu_screen.dart';
import 'pair_screen.dart';
import 'scanner_screen.dart';
import 'stock_manager_screen.dart';
import 'tables_kot_screen.dart';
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
  final ValueNotifier<int> _dashRefreshNotifier = ValueNotifier<int>(0);
  StreamSubscription<StoreRealtimeEvent>? _realtimeSub;

  @override
  void initState() {
    super.initState();
    _syncSessionProfile();
    _bindRealtime();
  }

  @override
  void didUpdateWidget(covariant PosHomeShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session.storeId != widget.session.storeId ||
        oldWidget.session.token != widget.session.token) {
      _bindRealtime();
    }
  }

  void _bindRealtime() {
    widget.posApi.realtime.bindSession(widget.session, () {
      final s = widget.session;
      return {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${s.token}',
        'Cookie': 'vb_token=${s.token}${s.storeId != null && s.storeId!.isNotEmpty ? '; vb_active_store=${s.storeId}' : ''}',
        if (s.storeId != null && s.storeId!.isNotEmpty) 'x-store-id': s.storeId!,
      };
    });
    _realtimeSub?.cancel();
    _realtimeSub = widget.posApi.realtime.events.listen((ev) {
      if (!mounted) return;
      if (ev.type == 'order' && (ev.title?.isNotEmpty ?? false)) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 3),
              backgroundColor: const Color(0xFF065F46),
              content: Text(
                '${ev.title}${ev.summary != null ? ' • ${ev.summary}' : ''}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          );
      }
    });
  }

  @override
  void dispose() {
    _realtimeSub?.cancel();
    _voiceOpenNotifier.dispose();
    _dashRefreshNotifier.dispose();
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
    if (s.role == 'CHEF') {
      return [
        _NavEntry(
          label: 'Kitchen Live',
          icon: Icons.soup_kitchen_rounded,
          builder: () => KitchenOrdersScreen(posApi: widget.posApi, session: s),
        ),
        _NavEntry(
          label: 'Account',
          icon: Icons.person_outline_rounded,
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

    if (s.role == 'WAITER') {
      return [
        _NavEntry(
          label: 'Tables & Book',
          icon: Icons.table_restaurant_rounded,
          builder: () => TablesKotScreen(posApi: widget.posApi, session: s),
        ),
        _NavEntry(
          label: 'Live Orders',
          icon: Icons.receipt_long_rounded,
          builder: () => LiveOrdersScreen(posApi: widget.posApi, session: s),
        ),
        _NavEntry(
          label: 'Kitchen Status',
          icon: Icons.soup_kitchen_rounded,
          builder: () => KitchenOrdersScreen(posApi: widget.posApi, session: s),
        ),
        _NavEntry(
          label: 'Account',
          icon: Icons.person_outline_rounded,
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
      final feat = s.store?.features ?? const CategoryFeaturesModel();
      final hasTables = feat.enableTablesKot;
      final hasCredit = !hasTables && feat.enableCreditLedger;
      return [
        if (hasTables)
          _NavEntry(
            label: VerticalCategoryPreset.forStore(s.store).isHospitality
                ? 'Tables & Pay'
                : 'Bays',
            icon: Icons.table_restaurant_rounded,
            builder: () => TablesKotScreen(posApi: widget.posApi, session: s),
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
          label: 'Account',
          icon: Icons.person_outline_rounded,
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

    // STORE_OWNER / MANAGER / SUPER_ADMIN — Command Center First + Vertical POS
    final feat = s.store?.features ?? const CategoryFeaturesModel();
    final hasTables = feat.enableTablesKot;
    return [
      _NavEntry(
        label: 'Home',
        icon: Icons.home_rounded,
        builder: () => DashboardScreen(
          posApi: widget.posApi,
          session: s,
          refreshTrigger: _dashRefreshNotifier,
          onGoToStock: () => setState(() => _tabIndex = hasTables ? 3 : 2),
          onGoToBills: () {
            if (!hasTables) {
              setState(() => _tabIndex = 3);
            } else {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BillsScreen(
                    posApi: widget.posApi,
                    session: s,
                    initialDateRange: 'TODAY',
                    showAppBar: true,
                  ),
                ),
              );
            }
          },
          onOpenTodayBills: ([String mode = 'ALL']) {
            Navigator.of(context)
                .push(
                  MaterialPageRoute<void>(
                    builder: (_) => BillsScreen(
                      posApi: widget.posApi,
                      session: s,
                      initialDateRange: 'TODAY',
                      initialPaymentMode: mode,
                      showAppBar: true,
                    ),
                  ),
                )
                .then((_) => _dashRefreshNotifier.value++);
          },
          onOpenLiveOrders: () {
            Navigator.of(context)
                .push(
                  MaterialPageRoute<void>(
                    builder: (_) => LiveOrdersScreen(
                      posApi: widget.posApi,
                      session: s,
                    ),
                  ),
                )
                .then((_) => _dashRefreshNotifier.value++);
          },
          onGoToBilling: () => setState(() => _tabIndex = 1),
          onGoToTables: hasTables ? () => setState(() => _tabIndex = 2) : null,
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
      if (hasTables)
        _NavEntry(
          label: VerticalCategoryPreset.forStore(s.store).isHospitality
              ? 'Tables'
              : 'Bays',
          icon: Icons.table_restaurant_rounded,
          builder: () => TablesKotScreen(posApi: widget.posApi, session: s),
        ),
      _NavEntry(
        label: VerticalCategoryPreset.forStore(s.store).isHospitality
            ? 'Menu/Stock'
            : 'Stock',
        icon: Icons.inventory_2_rounded,
        builder: () => StockManagerScreen(posApi: widget.posApi, session: s),
      ),
      if (!hasTables)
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
    final storeName = widget.session.store?.name ?? 'BillBadshah POS';

    return Scaffold(
      backgroundColor: PosTheme.bg,
      appBar: AppBar(
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        elevation: 0,
        titleSpacing: 14,
        title: Row(
          children: [
            const BillBadshahLogo(size: 32, borderRadius: 9),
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
            animation: widget.posApi.realtime,
            builder: (ctx, _) {
              final live = widget.posApi.realtime.connected;
              if (!live) return const SizedBox.shrink();
              return Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF064E3B),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: const Color(0xFF34D399)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.sensors_rounded, size: 12, color: Color(0xFF34D399)),
                    SizedBox(width: 3),
                    Text(
                      'LIVE',
                      style: TextStyle(
                        color: Color(0xFFA7F3D0),
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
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
          if ((widget.session.store?.features.enableTablesKot == true ||
                  widget.session.store?.features.enableKdsKitchen == true ||
                  widget.session.store?.features.enableOnlineOrders == true) &&
              widget.session.role != 'CHEF' &&
              widget.session.role != 'SCANNER_STAFF')
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  backgroundColor: const Color(0xFFEA580C),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                onPressed: () => Navigator.of(context)
                    .push(
                      MaterialPageRoute<void>(
                        builder: (_) => LiveOrdersScreen(
                          posApi: widget.posApi,
                          session: widget.session,
                        ),
                      ),
                    )
                    .then((_) => _dashRefreshNotifier.value++),
                icon: const Icon(Icons.list_alt_rounded, size: 14),
                label: const Text(
                  'Orders',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          if (!VerticalCategoryPreset.forStore(widget.session.store).isHospitality &&
              widget.session.role != 'CHEF' &&
              widget.session.role != 'WAITER')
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
      body: IndexedStack(
        key: ValueKey(
          '${widget.session.userId}_${widget.session.store?.id ?? ''}_${widget.session.role}',
        ),
        index: safeIdx,
        children: tabs.map((t) => t.builder()).toList(),
      ),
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
            if (idx == 0) {
              _syncSessionProfile();
              _dashRefreshNotifier.value++;
            }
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
