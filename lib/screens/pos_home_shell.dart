import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/pos_models.dart';
import '../models/scanner_models.dart';
import '../services/pos_api.dart';
import '../services/realtime_socket_service.dart';
import '../services/staff_access_store.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';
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
import 'sync_center_screen.dart';
import 'tables_kot_screen.dart';

class PosHomeShellController extends GetxController {
  PosHomeShellController({
    required this.posApi,
    required this.session,
    required this.onSessionUpdated,
    required this.onLogout,
  });

  final PosApi posApi;
  UserSession session;
  ValueChanged<UserSession> onSessionUpdated;
  VoidCallback onLogout;

  int tabIndex = 0;
  final ValueNotifier<int> voiceOpenNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> dashRefreshNotifier = ValueNotifier<int>(0);
  StreamSubscription<StoreRealtimeEvent>? _realtimeSub;

  @override
  void onInit() {
    super.onInit();
    syncSessionProfile();
    _bindRealtime();
  }

  void syncProps({
    required UserSession nextSession,
    required ValueChanged<UserSession> nextOnSessionUpdated,
    required VoidCallback nextOnLogout,
  }) {
    final shouldRebind =
        session.storeId != nextSession.storeId || session.token != nextSession.token;
    session = nextSession;
    onSessionUpdated = nextOnSessionUpdated;
    onLogout = nextOnLogout;
    if (shouldRebind) {
      _bindRealtime();
    }
  }

  void _bindRealtime() {
    posApi.realtime.bindSession(session, () {
      final s = session;
      return {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${s.token}',
        'Cookie':
            'vb_token=${s.token}${s.storeId != null && s.storeId!.isNotEmpty ? '; vb_active_store=${s.storeId}' : ''}',
        if (s.storeId != null && s.storeId!.isNotEmpty) 'x-store-id': s.storeId!,
      };
    });
    _realtimeSub?.cancel();
    _realtimeSub = posApi.realtime.events.listen((ev) {
      if (isClosed) return;
      final myRole = session.role.toUpperCase();
      final myNameLower = session.name.trim().toLowerCase();
      final isSelfById = ev.actorUserId != null && ev.actorUserId == session.userId;
      final isSelfByName =
          ev.actorName != null && ev.actorName!.trim().toLowerCase() == myNameLower;
      final isSelfWindow = ev.type == 'order' &&
          ev.action != 'READY' &&
          posApi.realtime.isRecentlySelfFired;
      final isSelf = isSelfById || isSelfByName || isSelfWindow;

      final waiterBlocked =
          session.isWaiter && ev.type == 'order' && ev.action != 'READY';
      final cashierReadyBlocked =
          session.canBill && !session.isChef && ev.type == 'order' && ev.action == 'READY';
      final chefReadyBlocked =
          session.isChef && ev.type == 'order' && ev.action == 'READY';
      final roleAllowed =
          ev.targetRoles == null || ev.targetRoles!.contains(myRole);

      if (ev.suppressToast ||
          isSelf ||
          waiterBlocked ||
          cashierReadyBlocked ||
          chefReadyBlocked ||
          !roleAllowed) {
        return;
      }

      if (ev.type == 'order') {
        final displayTitle = session.isChef ? (ev.kitchenTitle ?? ev.title) : ev.title;
        final displaySummary = session.isChef ? ev.kitchenSummary : ev.summary;
        if (displayTitle != null && displayTitle.isNotEmpty) {
          AppToast.success(
            '$displayTitle${displaySummary != null && displaySummary.isNotEmpty ? ' • $displaySummary' : ''}',
            duration: const Duration(seconds: 3),
          );
        }
      }
    });
  }

  @override
  void onClose() {
    _realtimeSub?.cancel();
    posApi.realtime.unbindSession();
    voiceOpenNotifier.dispose();
    dashRefreshNotifier.dispose();
    super.onClose();
  }

  void selectTab(int idx) {
    tabIndex = idx;
    update();
    if (idx == 0) {
      syncSessionProfile();
      dashRefreshNotifier.value++;
    }
  }

  Future<void> syncSessionProfile() async {
    try {
      final refreshed = await posApi.refreshMe(session);
      if (!isClosed) onSessionUpdated(refreshed);
    } catch (_) {
      // Ignore transient refresh failures when offline
    }
  }

  Future<void> openPcScanner(BuildContext context, {bool forcePair = false}) async {
    var station = forcePair
        ? null
        : (session.linkedStation ?? await posApi.scannerApi.loadSavedStation());

    while (!isClosed && context.mounted) {
      if (station == null) {
        if (isClosed || !context.mounted) return;
        final paired = await Navigator.of(context).push<PairedStation>(
          MaterialPageRoute(
            builder: (ctx) => PairScreen(
              api: posApi.scannerApi,
              onBack: () => Navigator.of(ctx).pop(null),
              onPaired: (s) => Navigator.of(ctx).pop(s),
            ),
          ),
        );
        if (paired == null || isClosed || !context.mounted) return;
        station = paired;
        onSessionUpdated(session.copyWith(linkedStation: paired));
      }

      if (isClosed || !context.mounted) return;
      var switchRequested = false;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (ctx) => ScannerScreen(
            api: posApi.scannerApi,
            station: station!,
            onStationUpdated: (updated) {
              station = updated;
              onSessionUpdated(session.copyWith(linkedStation: updated));
            },
            onUnpair: () async {
              switchRequested = true;
              await posApi.scannerApi.clearStation();
              onSessionUpdated(session.copyWith(clearLinkedStation: true));
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
          ),
        ),
      );
      if (!switchRequested) return;
      station = null;
    }
  }

  List<PosNavEntry> buildTabs(BuildContext context) {
    final s = session;
    if (!s.isManagerOrOwner && s.menuAccess != null && s.menuAccess!.isNotEmpty) {
      return _tabsFromMenuAccess(context, s);
    }
    if (s.role == 'CHEF') {
      return [
        PosNavEntry(
          label: 'Kitchen Live',
          icon: HugeIcons.strokeRoundedChefHat,
          builder: () => KitchenOrdersScreen(posApi: posApi, session: s),
        ),
        PosNavEntry(
          label: 'Account',
          icon: HugeIcons.strokeRoundedUser,
          builder: () => MoreMenuScreen(
            posApi: posApi,
            session: s,
            onStoreUpdated: (st) => onSessionUpdated(s.copyWith(store: st)),
            onOpenPcScanner: () => openPcScanner(context),
            onLogout: onLogout,
          ),
        ),
      ];
    }

    if (s.role == 'WAITER') {
      return [
        PosNavEntry(
          label: 'Tables & Book',
          icon: HugeIcons.strokeRoundedDiningTable,
          builder: () => TablesKotScreen(posApi: posApi, session: s),
        ),
        PosNavEntry(
          label: 'Live Orders',
          icon: HugeIcons.strokeRoundedReceiptDollar,
          builder: () => LiveOrdersScreen(posApi: posApi, session: s),
        ),
        PosNavEntry(
          label: 'Kitchen Status',
          icon: HugeIcons.strokeRoundedChefHat,
          builder: () => KitchenOrdersScreen(posApi: posApi, session: s),
        ),
        PosNavEntry(
          label: 'Account',
          icon: HugeIcons.strokeRoundedUser,
          builder: () => MoreMenuScreen(
            posApi: posApi,
            session: s,
            onStoreUpdated: (st) => onSessionUpdated(s.copyWith(store: st)),
            onOpenPcScanner: () => openPcScanner(context),
            onLogout: onLogout,
          ),
        ),
      ];
    }

    if (s.role == 'SCANNER_STAFF') {
      return [
        PosNavEntry(
          label: 'Stock',
          icon: HugeIcons.strokeRoundedPackage,
          builder: () => StockManagerScreen(posApi: posApi, session: s),
        ),
        PosNavEntry(
          label: 'PC Scanner',
          icon: HugeIcons.strokeRoundedQrCodeScan,
          builder: () => _ScannerLaunchTab(
            station: s.linkedStation,
            onLaunch: () => openPcScanner(context),
          ),
        ),
        PosNavEntry(
          label: 'Account',
          icon: HugeIcons.strokeRoundedMenu01,
          builder: () => MoreMenuScreen(
            posApi: posApi,
            session: s,
            onStoreUpdated: (st) => onSessionUpdated(s.copyWith(store: st)),
            onOpenPcScanner: () => openPcScanner(context),
            onLogout: onLogout,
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
          PosNavEntry(
            label: VerticalCategoryPreset.forStore(s.store).isHospitality
                ? 'Tables & Pay'
                : 'Bays',
            icon: HugeIcons.strokeRoundedDiningTable,
            builder: () => TablesKotScreen(posApi: posApi, session: s),
          ),
        PosNavEntry(
          label: 'POS Bill',
          icon: HugeIcons.strokeRoundedInvoice01,
          builder: () => MobileBillingScreen(
            posApi: posApi,
            session: s,
            onOpenPcScanner: () => openPcScanner(context),
            voiceTrigger: voiceOpenNotifier,
          ),
        ),
        PosNavEntry(
          label: 'Bills',
          icon: HugeIcons.strokeRoundedReceiptDollar,
          builder: () => BillsScreen(posApi: posApi, session: s),
        ),
        if (hasCredit)
          PosNavEntry(
            label: 'Udhaar',
            icon: HugeIcons.strokeRoundedBookOpen01,
            builder: () => LedgerScreen(posApi: posApi, session: s),
          ),
        PosNavEntry(
          label: 'Account',
          icon: HugeIcons.strokeRoundedUser,
          builder: () => MoreMenuScreen(
            posApi: posApi,
            session: s,
            onStoreUpdated: (st) => onSessionUpdated(s.copyWith(store: st)),
            onOpenPcScanner: () => openPcScanner(context),
            onLogout: onLogout,
          ),
        ),
      ];
    }

    // STORE_OWNER / MANAGER / SUPER_ADMIN — Command Center First + Vertical POS
    final feat = s.store?.features ?? const CategoryFeaturesModel();
    final hasTables = feat.enableTablesKot;
    return [
      PosNavEntry(
        label: 'Home',
        icon: HugeIcons.strokeRoundedHome01,
        builder: () => DashboardScreen(
          posApi: posApi,
          session: s,
          refreshTrigger: dashRefreshNotifier,
          onGoToStock: () {
            tabIndex = hasTables ? 3 : 2;
            update();
          },
          onGoToBills: () {
            if (!hasTables) {
              tabIndex = 3;
              update();
            } else {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BillsScreen(
                    posApi: posApi,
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
                      posApi: posApi,
                      session: s,
                      initialDateRange: 'TODAY',
                      initialPaymentMode: mode,
                      showAppBar: true,
                    ),
                  ),
                )
                .then((_) => dashRefreshNotifier.value++);
          },
          onOpenLiveOrders: () {
            Navigator.of(context)
                .push(
                  MaterialPageRoute<void>(
                    builder: (_) => LiveOrdersScreen(
                      posApi: posApi,
                      session: s,
                    ),
                  ),
                )
                .then((_) => dashRefreshNotifier.value++);
          },
          onGoToBilling: () {
            tabIndex = 1;
            update();
          },
          onGoToTables: hasTables
              ? () {
                  tabIndex = 2;
                  update();
                }
              : null,
          onOpenVoiceBill: () {
            tabIndex = 1;
            update();
            WidgetsBinding.instance.addPostFrameCallback((_) {
              voiceOpenNotifier.value++;
            });
          },
          onStoreUpdated: (st) => onSessionUpdated(s.copyWith(store: st)),
        ),
      ),
      PosNavEntry(
        label: 'POS Bill',
        icon: HugeIcons.strokeRoundedInvoice01,
        builder: () => MobileBillingScreen(
          posApi: posApi,
          session: s,
          onOpenPcScanner: () => openPcScanner(context),
          voiceTrigger: voiceOpenNotifier,
        ),
      ),
      if (hasTables)
        PosNavEntry(
          label: VerticalCategoryPreset.forStore(s.store).isHospitality
              ? 'Tables'
              : 'Bays',
          icon: HugeIcons.strokeRoundedDiningTable,
          builder: () => TablesKotScreen(posApi: posApi, session: s),
        ),
      PosNavEntry(
        label: VerticalCategoryPreset.forStore(s.store).isHospitality
            ? 'Menu/Stock'
            : 'Stock',
        icon: HugeIcons.strokeRoundedPackage,
        builder: () => StockManagerScreen(posApi: posApi, session: s),
      ),
      if (!hasTables)
        PosNavEntry(
          label: 'Bills',
          icon: HugeIcons.strokeRoundedReceiptDollar,
          builder: () => BillsScreen(posApi: posApi, session: s),
        ),
      PosNavEntry(
        label: 'More',
        icon: HugeIcons.strokeRoundedGridView,
        builder: () => MoreMenuScreen(
          posApi: posApi,
          session: s,
          onStoreUpdated: (st) => onSessionUpdated(s.copyWith(store: st)),
          onOpenPcScanner: () => openPcScanner(context),
          onLogout: onLogout,
        ),
      ),
    ];
  }

  List<PosNavEntry> _tabsFromMenuAccess(BuildContext context, UserSession s) {
    final feat = s.store?.features ?? const CategoryFeaturesModel();
    final tabs = <PosNavEntry>[];

    void add(PosNavEntry entry) {
      if (tabs.length < 4) tabs.add(entry);
    }

    if (s.canOpenMenu(StaffMenuKeys.tables) && feat.enableTablesKot) {
      add(
        PosNavEntry(
          label: VerticalCategoryPreset.forStore(s.store).isHospitality
              ? 'Tables'
              : 'Bays',
          icon: HugeIcons.strokeRoundedDiningTable,
          builder: () => TablesKotScreen(posApi: posApi, session: s),
        ),
      );
    }
    if (s.canOpenMenu(StaffMenuKeys.pos)) {
      add(
        PosNavEntry(
          label: 'POS Bill',
          icon: HugeIcons.strokeRoundedInvoice01,
          builder: () => MobileBillingScreen(
            posApi: posApi,
            session: s,
            onOpenPcScanner: () => openPcScanner(context),
            voiceTrigger: voiceOpenNotifier,
          ),
        ),
      );
    }
    if (s.canOpenMenu(StaffMenuKeys.kitchen)) {
      add(
        PosNavEntry(
          label: 'Kitchen',
          icon: HugeIcons.strokeRoundedChefHat,
          builder: () => KitchenOrdersScreen(posApi: posApi, session: s),
        ),
      );
    }
    if (s.canOpenMenu(StaffMenuKeys.liveOrders)) {
      add(
        PosNavEntry(
          label: 'Live Orders',
          icon: HugeIcons.strokeRoundedReceiptDollar,
          builder: () => LiveOrdersScreen(posApi: posApi, session: s),
        ),
      );
    }
    if (s.canOpenMenu(StaffMenuKeys.stock)) {
      add(
        PosNavEntry(
          label: VerticalCategoryPreset.forStore(s.store).isHospitality
              ? 'Menu'
              : 'Stock',
          icon: HugeIcons.strokeRoundedPackage,
          builder: () => StockManagerScreen(posApi: posApi, session: s),
        ),
      );
    }
    if (s.canOpenMenu(StaffMenuKeys.bills)) {
      add(
        PosNavEntry(
          label: 'Bills',
          icon: HugeIcons.strokeRoundedReceiptDollar,
          builder: () => BillsScreen(posApi: posApi, session: s),
        ),
      );
    }
    if (s.canOpenMenu(StaffMenuKeys.scanner)) {
      add(
        PosNavEntry(
          label: 'PC Scanner',
          icon: HugeIcons.strokeRoundedQrCodeScan,
          builder: () => _ScannerLaunchTab(
            station: s.linkedStation,
            onLaunch: () => openPcScanner(context),
          ),
        ),
      );
    }

    tabs.add(
      PosNavEntry(
        label: 'Account',
        icon: HugeIcons.strokeRoundedUser,
        builder: () => MoreMenuScreen(
          posApi: posApi,
          session: s,
          onStoreUpdated: (st) => onSessionUpdated(s.copyWith(store: st)),
          onOpenPcScanner: () => openPcScanner(context),
          onLogout: onLogout,
        ),
      ),
    );
    return tabs;
  }
}

class PosHomeShell extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return GetBuilder<PosHomeShellController>(
      global: false,
      init: PosHomeShellController(
        posApi: posApi,
        session: session,
        onSessionUpdated: onSessionUpdated,
        onLogout: onLogout,
      ),
      builder: (c) {
        c.syncProps(
          nextSession: session,
          nextOnSessionUpdated: onSessionUpdated,
          nextOnLogout: onLogout,
        );
        final tabs = c.buildTabs(context);
        final safeIdx = c.tabIndex.clamp(0, tabs.length - 1);
        final storeName = c.session.store?.name ?? 'BillBadshah POS';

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
                        '${c.session.name} • ${c.session.roleLabel}',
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
                animation: c.posApi.realtime,
                builder: (ctx, _) {
                  final live = c.posApi.realtime.connected;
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
                        AppIcon(
                          HugeIcons.strokeRoundedRadio,
                          size: 14,
                          color: Color(0xFF34D399),
                        ),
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
                animation: c.posApi.offlineSync,
                builder: (ctx, _) {
                  final sync = c.posApi.offlineSync;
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
                            posApi: c.posApi,
                            session: c.session,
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
                            AppIcon(
                              syncing
                                  ? HugeIcons.strokeRoundedRepeat
                                  : online
                                  ? HugeIcons.strokeRoundedCloudCheck
                                  : HugeIcons.strokeRoundedCloudOff,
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
              if ((c.session.store?.features.enableTablesKot == true ||
                      c.session.store?.features.enableKdsKitchen == true ||
                      c.session.store?.features.enableOnlineOrders == true) &&
                  c.session.role != 'CHEF' &&
                  c.session.role != 'SCANNER_STAFF')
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
                              posApi: c.posApi,
                              session: c.session,
                            ),
                          ),
                        )
                        .then((_) => c.dashRefreshNotifier.value++),
                    icon: const AppIcon(HugeIcons.strokeRoundedListView, size: 14),
                    label: const Text(
                      'Orders',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              if (!VerticalCategoryPreset.forStore(c.session.store).isHospitality &&
                  c.session.role != 'CHEF' &&
                  c.session.role != 'WAITER')
                IconButton(
                  onPressed: () => c.openPcScanner(context),
                  tooltip: 'Wireless PC Scanner Mode',
                  icon: const AppIcon(
                    HugeIcons.strokeRoundedQrCodeScan,
                    color: Color(0xFF34D399),
                  ),
                ),
            ],
          ),
          body: IndexedStack(
            key: ValueKey(
              '${c.session.userId}_${c.session.store?.id ?? ''}_${c.session.role}',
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
              onDestinationSelected: c.selectTab,
              destinations: tabs
                  .map(
                    (t) => NavigationDestination(
                      icon: AppIcon(t.icon, color: PosTheme.muted, size: 21),
                      selectedIcon: AppIcon(t.icon, color: PosTheme.primary, size: 21),
                      label: t.label,
                    ),
                  )
                  .toList(),
            ),
          ),
        );
      },
    );
  }
}

class PosNavEntry {
  PosNavEntry({
    required this.label,
    required this.icon,
    required this.builder,
  });

  final String label;
  final AppIconData icon;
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
              const AppIcon(
                HugeIcons.strokeRoundedQrCodeScan,
                color: Color(0xFF34D399),
                size: 40,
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
                icon: const AppIcon(HugeIcons.strokeRoundedCamera01),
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
