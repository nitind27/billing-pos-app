import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../services/realtime_socket_service.dart';
import '../theme/pos_theme.dart';
import '../widgets/product_thumbnail.dart';
import 'alerts_screen.dart';
import 'bills_screen.dart';
import 'crm_shift_screen.dart';
import 'expenses_screen.dart';
import 'kitchen_orders_screen.dart';
import 'ledger_screen.dart';
import 'live_orders_screen.dart';
import 'profile_branding_screen.dart';
import 'purchases_screen.dart';
import 'receipt_sheet.dart';
import 'recipes_screen.dart';
import 'reminders_screen.dart';
import 'reports_screen.dart';
import 'return_exchange_screen.dart';
import 'staff_management_screen.dart';
import 'store_settings_screen.dart';
import 'swiggy_zomato_screen.dart';
import 'tables_kot_screen.dart';
import 'today_menu_screen.dart';
import 'package:hugeicons/hugeicons.dart';
import '../widgets/app_icon.dart';

class DashboardScreenController extends GetxController {
  DashboardScreenController({
    required this.posApi,
    required this.session,
    this.refreshTrigger,
    this.onStoreUpdated,
  });

  final PosApi posApi;
  final UserSession session;
  final ValueNotifier<int>? refreshTrigger;
  final ValueChanged<StoreProfile>? onStoreUpdated;

  DashboardSummary? summary;
  StoreAlertsModel? alerts;
  CashbookSummary? cashbook;
  StoreRemindersPayload? remindersPayload;
  List<DiningTableModel> liveTables = [];
  List<KitchenOrderModel> liveKots = [];
  Timer? _liveTimer;
  StreamSubscription<StoreRealtimeEvent>? _realtimeSub;
  int _lastSummaryRevision = 0;
  bool loading = true;
  String? error;

  @override
  void onInit() {
    super.onInit();
    _lastSummaryRevision = posApi.offlineSync.summaryRevision;
    posApi.offlineSync.addListener(_onCacheUpdated);
    refreshTrigger?.addListener(_onExternalRefresh);
    final cachedServer = posApi.offlineSync.lastServerSummary;
    final storeKey = session.storeId ?? session.store?.id ?? session.userId;
    if (cachedServer != null &&
        posApi.offlineSync.lastServerSummaryStoreId == storeKey) {
      summary = cachedServer;
      loading = false;
    } else if (!posApi.offlineSync.isOnline &&
        posApi.offlineSync.snapshot != null) {
      summary = posApi.offlineSync.buildCachedSummary();
      loading = false;
    }
    load();
    _liveTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) {
        _refreshLiveSummary();
        _refreshLiveHospitality();
      },
    );
    _realtimeSub = posApi.realtime.events.listen((_) {
      _refreshLiveSummary();
      _refreshLiveHospitality();
    });
  }

  DashboardSummary _reconcileSummaryWithInvoices(
    DashboardSummary base,
    List<PosInvoice> invoices,
  ) {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final hasOlderThanToday = invoices.any(
      (i) => i.createdAt.toLocal().isBefore(todayStart),
    );
    // Only replace server summary when fetched invoice slice covers all of today
    final coversFullToday = invoices.length < 95 || hasOlderThanToday;
    if (!coversFullToday) return base;

    final todayPaid = invoices.where((i) {
      final localDt = i.createdAt.toLocal();
      return i.status != 'CANCELLED' &&
          i.docType != 'ESTIMATE' &&
          !localDt.isBefore(todayStart);
    }).toList();

    double sales = 0;
    double tax = 0;
    double credit = 0;
    double cash = 0;
    double upi = 0;
    double card = 0;
    for (final inv in todayPaid) {
      sales += inv.grandTotal;
      tax += inv.taxAmount;
      credit += inv.dueAmount;
      final sumPaid = inv.cashPaid + inv.upiPaid + inv.cardPaid;
      if (sumPaid > 0) {
        cash += inv.cashPaid;
        upi += inv.upiPaid;
        card += inv.cardPaid;
      } else {
        final settled = inv.paidAmount > 0 ? inv.paidAmount : inv.grandTotal;
        if (inv.paymentMode == 'CASH') {
          cash += settled;
        } else if (inv.paymentMode == 'UPI') {
          upi += settled;
        } else if (inv.paymentMode == 'CARD') {
          card += settled;
        }
      }
    }

    return DashboardSummary(
      todaySales: sales,
      todayBills: todayPaid.length,
      todayTax: tax,
      todayCreditGiven: credit,
      totalReceivableDue: base.totalReceivableDue,
      cashTotal: cash,
      upiTotal: upi,
      cardTotal: card,
      totalProducts: base.totalProducts,
      lowStockProducts: base.lowStockProducts,
      recentInvoices: invoices.take(8).toList(),
    );
  }

  Future<void> _refreshLiveSummary() async {
    if (isClosed) return;
    try {
      final sumFuture = posApi.fetchSummary(session);
      final invFuture = posApi
          .fetchInvoices(session)
          .then<List<PosInvoice>?>((v) => v)
          .catchError((_) => null);
      final expFuture = posApi
          .fetchExpenses(session)
          .then<CashbookSummary?>((v) => v.cashbook)
          .catchError((_) => null);
      final rawSummary = await sumFuture;
      final invList = await invFuture;
      final cb = await expFuture;
      final reconciled = invList != null
          ? _reconcileSummaryWithInvoices(rawSummary, invList)
          : rawSummary;
      final storeKey =
          session.storeId ?? session.store?.id ?? session.userId;
      posApi.offlineSync.cacheServerSummary(storeKey, reconciled);
      if (isClosed) return;
      summary = reconciled;
      if (cb != null) cashbook = cb;
      if (!isClosed) update();
    } catch (_) {
      // silent background refresh
    }
  }

  void _onExternalRefresh() {
    if (isClosed) return;
    load();
  }

  Future<void> _refreshLiveHospitality() async {
    if (isClosed) return;
    final feat = session.store?.features ?? const CategoryFeaturesModel();
    if (!feat.enableTablesKot && !feat.enableKdsKitchen && !feat.enableOnlineOrders) return;
    try {
      final results = await Future.wait([
        if (feat.enableTablesKot)
          posApi.fetchTables(session).catchError((_) => liveTables)
        else
          Future.value(const <DiningTableModel>[]),
        posApi.fetchKots(session).catchError((_) => liveKots),
      ]);
      if (isClosed) return;
      liveTables = results[0] as List<DiningTableModel>;
      liveKots = results[1] as List<KitchenOrderModel>;
      if (!isClosed) update();
    } catch (_) {
      // silent refresh
    }
  }

  void _onCacheUpdated() {
    if (isClosed) return;
    final sync = posApi.offlineSync;
    if (sync.summaryRevision > _lastSummaryRevision) {
      _lastSummaryRevision = sync.summaryRevision;
      if (sync.isOnline) {
        unawaited(_refreshLiveSummary());
        return;
      }
    }
    // Never clobber accurate server summary with partial offline snapshot while online
    if (sync.isOnline && summary != null) return;
    if (sync.snapshot == null) return;
    summary = sync.buildCachedSummary();
    if (!isClosed) update();
  }

  @override
  void onClose() {
    _realtimeSub?.cancel();
    _liveTimer?.cancel();
    refreshTrigger?.removeListener(_onExternalRefresh);
    posApi.offlineSync.removeListener(_onCacheUpdated);
    super.onClose();
  }

  Future<void> load() async {
    _refreshLiveHospitality();
    if (summary == null) loading = true;
    error = null;
    if (!isClosed) update();
    try {
      final sumFuture = posApi.fetchSummary(session);
      final invFuture = posApi
          .fetchInvoices(session)
          .then<List<PosInvoice>?>((v) => v)
          .catchError((_) => null);
      final alertsFuture = posApi
          .fetchAlerts(session)
          .then<StoreAlertsModel?>((v) => v)
          .catchError((_) => null);
      final expFuture = posApi
          .fetchExpenses(session)
          .then<CashbookSummary?>((v) => v.cashbook)
          .catchError((_) => null);
      final remFuture = posApi
          .fetchReminders(session)
          .then<StoreRemindersPayload?>((v) => v)
          .catchError((_) => null);
      final meFuture = posApi
          .refreshMe(session)
          .then<UserSession?>((v) => v)
          .catchError((_) => null);

      final rawRes = await sumFuture;
      final invList = await invFuture;
      final res = invList != null
          ? _reconcileSummaryWithInvoices(rawRes, invList)
          : rawRes;
      final storeKey =
          session.storeId ?? session.store?.id ?? session.userId;
      posApi.offlineSync.cacheServerSummary(storeKey, res);
      final al = await alertsFuture;
      final cb = await expFuture;
      final rem = await remFuture;
      final me = await meFuture;
      if (!isClosed) {
        if (me?.store != null) onStoreUpdated?.call(me!.store!);
        summary = res;
        if (al != null) alerts = al;
        if (cb != null) cashbook = cb;
        if (rem != null) remindersPayload = rem;
        update();
      }
    } on PosApiException catch (e) {
      if (!isClosed) {
        error = e.message;
        update();
      }
    } catch (_) {
      if (!isClosed) {
        error = 'Failed to load command center.';
        update();
      }
    } finally {
      if (!isClosed) {
        loading = false;
        update();
      }
    }
  }
}

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.posApi,
    required this.session,
    this.refreshTrigger,
    required this.onGoToStock,
    required this.onGoToBills,
    this.onOpenTodayBills,
    this.onOpenLiveOrders,
    this.onGoToBilling,
    this.onGoToTables,
    this.onOpenVoiceBill,
    this.onStoreUpdated,
  });

  final PosApi posApi;
  final UserSession session;
  final ValueNotifier<int>? refreshTrigger;
  final VoidCallback onGoToStock;
  final VoidCallback onGoToBills;
  final void Function([String initialPaymentMode])? onOpenTodayBills;
  final VoidCallback? onOpenLiveOrders;
  final VoidCallback? onGoToBilling;
  final VoidCallback? onGoToTables;
  final VoidCallback? onOpenVoiceBill;
  final ValueChanged<StoreProfile>? onStoreUpdated;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<DashboardScreenController>(
      global: false,
      init: DashboardScreenController(
        posApi: posApi,
        session: session,
        refreshTrigger: refreshTrigger,
        onStoreUpdated: onStoreUpdated,
      ),
      builder: (c) => _buildContent(context, c),
    );
  }

  Widget _buildContent(BuildContext context, DashboardScreenController c) {
    if (c.loading) {
      return const Center(
        child: CircularProgressIndicator(color: PosTheme.primary),
      );
    }
    if (c.error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(c.error!, style: const TextStyle(color: PosTheme.primary)),
            const SizedBox(height: 10),
            FilledButton(onPressed: c.load, child: const Text('Retry')),
          ],
        ),
      );
    }

    final s = c.summary!;
    final store = session.store;
    final preset = VerticalCategoryPreset.forStore(store);
    final feat = store?.features ?? const CategoryFeaturesModel();
    final isServiceJob =
        feat.isServiceIndustry &&
        store?.businessCategoryCode != 'HOTEL_RESORT' &&
        store?.businessCategoryCode != 'RESTAURANT_CAFE';
    final logoResolved = PosProduct.resolveImageUrl(
      session.serverUrl,
      store?.logoUrl,
    );
    final drawerCash = (s.cashTotal -
            (c.cashbook?.todayCashExpenses ?? 0) -
            (c.cashbook?.todayCashRefunds ?? 0))
        .clamp(0.0, double.infinity);
    final alertTotal = c.alerts?.totalAlerts ?? s.lowStockProducts.length;
    final hasOrderFlow =
        feat.enableTablesKot || feat.enableKdsKitchen || feat.enableOnlineOrders;

    void openTodayBills([String mode = 'ALL']) {
      if (onOpenTodayBills != null) {
        onOpenTodayBills!(mode);
      } else {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => BillsScreen(
              posApi: posApi,
              session: session,
              initialDateRange: 'TODAY',
              initialPaymentMode: mode,
              showAppBar: true,
            ),
          ),
        );
      }
    }

    void openLiveOrders() {
      if (onOpenLiveOrders != null) {
        onOpenLiveOrders!.call();
      } else {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => LiveOrdersScreen(
              posApi: posApi,
              session: session,
            ),
          ),
        );
      }
    }

    return RefreshIndicator(
      onRefresh: c.load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          // Top Clean Store Greeting Strip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: PosTheme.border),
              boxShadow: [
                BoxShadow(
                  color: PosTheme.ink.withValues(alpha: 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              children: [
                if (logoResolved != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      color: PosTheme.bg,
                      padding: const EdgeInsets.all(3),
                      child: Image.network(
                        logoResolved,
                        width: 42,
                        height: 42,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const AppIcon(
                          HugeIcons.strokeRoundedStore02,
                          color: PosTheme.primary,
                          size: 30,
                        ),
                      ),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: PosTheme.emeraldSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const AppIcon(
                      HugeIcons.strokeRoundedStore02,
                      color: PosTheme.primary,
                      size: 24,
                    ),
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        store?.name ?? 'BillBadshah POS',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: PosTheme.ink,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: PosTheme.emeraldSoft,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              preset.panelTitle,
                              style: const TextStyle(
                                color: PosTheme.emerald,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              session.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: PosTheme.muted, fontSize: 11),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: c.load,
                  tooltip: 'Refresh Data',
                  style: IconButton.styleFrom(
                    backgroundColor: PosTheme.bg,
                    foregroundColor: PosTheme.ink,
                  ),
                  icon: const AppIcon(HugeIcons.strokeRoundedRefresh, size: 20),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Hero Today Sales & Interactive 1-Tap Bills Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0F172A), Color(0xFF064E3B)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: PosTheme.ink.withValues(alpha: 0.16),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "TODAY'S TOTAL SALES",
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                          ),
                        ),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            formatInr(s.todaySales),
                            maxLines: 1,
                            style: const TextStyle(
                              color: Color(0xFF34D399),
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                    InkWell(
                      onTap: () => openTodayBills('ALL'),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${s.todayBills} Today Bills',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const AppIcon(HugeIcons.strokeRoundedArrowRight01, color: Colors.white, size: 14),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Clickable Cash / UPI / Card Split Pills
                Row(
                  children: [
                    _MiniMetric(
                      'Cash →',
                      formatInr(s.cashTotal),
                      onTap: () => openTodayBills('CASH'),
                    ),
                    _MiniMetric(
                      'UPI QR →',
                      formatInr(s.upiTotal),
                      onTap: () => openTodayBills('UPI'),
                    ),
                    _MiniMetric(
                      'Card →',
                      formatInr(s.cardTotal),
                      onTap: () => openTodayBills('CARD'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                // Primary 2 CTA Buttons tailored by store flow
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: PosTheme.primaryBright,
                          foregroundColor: PosTheme.inkDeep,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(13),
                          ),
                        ),
                        onPressed: () {
                          if (preset.isHospitality && onGoToTables != null) {
                            onGoToTables!.call();
                          } else {
                            onGoToBilling?.call();
                          }
                        },
                        icon: AppIcon(
                          preset.isHospitality
                              ? HugeIcons.strokeRoundedDiningTable
                              : HugeIcons.strokeRoundedInvoice01,
                          size: 18,
                        ),
                        label: Text(
                          preset.isHospitality ? 'Tables & Order' : 'New POS Bill',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: hasOrderFlow
                              ? const Color(0xFFF59E0B)
                              : feat.enableVoiceBilling
                              ? PosTheme.indigo
                              : Colors.white.withValues(alpha: 0.18),
                          foregroundColor: hasOrderFlow ? PosTheme.inkDeep : Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(13),
                          ),
                        ),
                        onPressed: () {
                          if (hasOrderFlow) {
                            openLiveOrders();
                          } else if (feat.enableVoiceBilling) {
                            (onOpenVoiceBill ?? onGoToBilling)?.call();
                          } else {
                            openTodayBills('ALL');
                          }
                        },
                        icon: AppIcon(
                          hasOrderFlow
                              ? HugeIcons.strokeRoundedListView
                              : feat.enableVoiceBilling
                              ? HugeIcons.strokeRoundedMic01
                              : HugeIcons.strokeRoundedReceiptDollar,
                          size: 18,
                        ),
                        label: Text(
                          hasOrderFlow
                              ? 'Live Orders'
                              : feat.enableVoiceBilling
                              ? 'Voice Bill'
                              : 'Today Bills',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Quick Metrics Row (Drawer Cash & Receivable Due & Menu/Stock)
          Row(
            children: [
              Expanded(
                child: _QuickPillCard(
                  icon: HugeIcons.strokeRoundedWallet01,
                  label: 'Drawer Cash',
                  value: formatInr(drawerCash),
                  color: PosTheme.emerald,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ExpensesScreen(posApi: posApi, session: session),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _QuickPillCard(
                  icon: HugeIcons.strokeRoundedReceiptDollar,
                  label: 'Today Bills',
                  value: '${s.todayBills} Bills',
                  color: PosTheme.indigo,
                  onTap: () => openTodayBills('ALL'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _QuickPillCard(
                  icon: HugeIcons.strokeRoundedBookOpen01,
                  label: 'Udhaar Due',
                  value: formatInr(s.totalReceivableDue),
                  color: PosTheme.amber,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => Scaffold(
                        appBar: AppBar(
                          title: const Text('Parties & Udhaar'),
                          backgroundColor: PosTheme.ink,
                          foregroundColor: Colors.white,
                        ),
                        body: LedgerScreen(posApi: posApi, session: session),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          if (hasOrderFlow) ...[
            Builder(
              builder: (context) {
                final bookedCount = c.liveTables
                    .where((t) => t.status != 'VACANT' || t.runningOrders.isNotEmpty)
                    .length;
                final openKots = c.liveKots
                    .where((k) =>
                        k.status != 'CANCELLED' &&
                        k.status != 'SERVED' &&
                        (k.invoiceId == null || k.invoiceId!.isEmpty))
                    .toList();
                final readyCount = openKots.where((k) => k.status == 'READY').length;
                return InkWell(
                  onTap: openLiveOrders,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: openKots.isNotEmpty ? const Color(0xFFFFFBEB) : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: openKots.isNotEmpty ? PosTheme.amber : PosTheme.border,
                        width: openKots.isNotEmpty ? 1.4 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEA580C).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const AppIcon(
                            HugeIcons.strokeRoundedReceiptDollar,
                            color: Color(0xFFEA580C),
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Incoming Orders (${openKots.length} Active)',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13.5,
                                  color: PosTheme.ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                feat.enableTablesKot
                                    ? '$bookedCount Tables Booked · $readyCount Ready to Serve'
                                    : '$readyCount Ready · Tap to view & filter orders',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: PosTheme.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: PosTheme.ink,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text(
                            'Orders →',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            if (feat.enableTablesKot && c.liveTables.isNotEmpty) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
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
                        const Text(
                          'LIVE FLOOR TABLES',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.6,
                            color: PosTheme.slate,
                          ),
                        ),
                        if (onGoToTables != null)
                          InkWell(
                            onTap: onGoToTables,
                            child: const Text(
                              'Open Floor →',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: PosTheme.primary,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 78,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: c.liveTables.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (_, idx) {
                          final t = c.liveTables[idx];
                          final kots = t.runningOrders;
                          final busy = t.status != 'VACANT' || kots.isNotEmpty;
                          final ready = kots.any((k) => k.status == 'READY');
                          final usedSeats = kots.fold<int>(0, (s, k) => s + (k.guestCount ?? 1));
                          final accent = ready
                              ? PosTheme.emerald
                              : busy
                              ? const Color(0xFFD97706)
                              : const Color(0xFF0F766E);
                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: onGoToTables,
                            child: Container(
                              width: 108,
                              padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: busy ? accent.withValues(alpha: 0.45) : const Color(0xFFE8EDF3),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        t.tableName,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 13,
                                          color: accent,
                                        ),
                                      ),
                                      const Spacer(),
                                      Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(
                                          color: accent,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const Spacer(),
                                  Text(
                                    busy ? (ready ? 'Ready' : 'Running') : 'Vacant',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: accent,
                                    ),
                                  ),
                                  Text(
                                    busy
                                        ? '$usedSeats/${t.capacity} · ${formatInr(t.combinedRunningTotal)}'
                                        : '${t.capacity} seats',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: PosTheme.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],

          if (c.remindersPayload != null &&
              (c.remindersPayload!.reminders.any((r) => r.status == 'PENDING') ||
                  (c.remindersPayload!.subscriptionAlert?.daysLeft != null &&
                      c.remindersPayload!.subscriptionAlert!.daysLeft! <= 7) ||
                  (c.remindersPayload!.subscriptionAlert != null &&
                      c.remindersPayload!.subscriptionAlert!.status != 'ACTIVE')))
            InkWell(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => RemindersScreen(
                    posApi: posApi,
                    session: session,
                  ),
                ),
              ).then((_) => c.load()),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: PosTheme.amberSoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: PosTheme.amber),
                ),
                child: Row(
                  children: [
                    const AppIcon(
                      HugeIcons.strokeRoundedNotification02,
                      color: PosTheme.amber,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.remindersPayload!.reminders
                                    .where((r) => r.status == 'PENDING')
                                    .firstOrNull
                                    ?.title ??
                                'Plan Renewal & Alerts Notice',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                              color: PosTheme.ink,
                            ),
                          ),
                          Text(
                            '${c.remindersPayload!.reminders.where((r) => r.status == 'PENDING').length} pending notice(s) • ${c.remindersPayload!.subscriptionAlert?.planName ?? "Plan"}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: PosTheme.slate,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const AppIcon(HugeIcons.strokeRoundedArrowRight01, color: PosTheme.amber),
                  ],
                ),
              ),
            ),

          // Quick Redirect Hub: Billing & Orders
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'BILLING, ORDERS & TODAY SALES',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w900,
                color: PosTheme.muted,
                letterSpacing: 0.8,
              ),
            ),
          ),
          _ResponsiveTileGrid(
            children: [
              _LaunchTile(
                icon: HugeIcons.strokeRoundedReceiptDollar,
                label: 'Today All Bills',
                color: PosTheme.primary,
                onTap: () => openTodayBills('ALL'),
              ),
              _LaunchTile(
                icon: HugeIcons.strokeRoundedInvoice01,
                label: preset.isHospitality ? 'Quick Bill' : 'New Bill',
                color: PosTheme.ink,
                onTap: () => onGoToBilling?.call(),
              ),
              if (hasOrderFlow)
                _LaunchTile(
                  icon: HugeIcons.strokeRoundedListView,
                  label: 'Live Orders',
                  color: const Color(0xFFEA580C),
                  onTap: openLiveOrders,
                ),
              if (feat.enableTablesKot)
                _LaunchTile(
                  icon: HugeIcons.strokeRoundedDiningTable,
                  label: isServiceJob ? 'Bays/Chairs' : 'Tables/KOT',
                  color: const Color(0xFFD97706),
                  onTap: () {
                    if (onGoToTables != null) {
                      onGoToTables!.call();
                    } else {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => TablesKotScreen(
                            posApi: posApi,
                            session: session,
                          ),
                        ),
                      );
                    }
                  },
                ),
              if (preset.isHospitality)
                _LaunchTile(
                  icon: HugeIcons.strokeRoundedQrCode,
                  label: 'Today QR Menu',
                  color: const Color(0xFF059669),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => TodayMenuScreen(
                        posApi: posApi,
                        session: session,
                      ),
                    ),
                  ),
                ),
              if (feat.enableKdsKitchen || feat.enableOnlineOrders)
                _LaunchTile(
                  icon: HugeIcons.strokeRoundedChefHat,
                  label: isServiceJob ? 'Job Queue' : 'Kitchen KDS',
                  color: const Color(0xFFE11D48),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => KitchenOrdersScreen(
                        posApi: posApi,
                        session: session,
                      ),
                    ),
                  ),
                ),
              if (preset.isHospitality || feat.enableOnlineOrders)
                _LaunchTile(
                  icon: HugeIcons.strokeRoundedDeliveryTruck01,
                  label: 'Swiggy/Zomato',
                  color: const Color(0xFFEA580C),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SwiggyZomatoScreen(
                        posApi: posApi,
                        session: session,
                        onStoreUpdated: onStoreUpdated,
                      ),
                    ),
                  ),
                ),
              if (feat.enableVoiceBilling)
                _LaunchTile(
                  icon: HugeIcons.strokeRoundedMic01,
                  label: 'Voice Bill',
                  color: PosTheme.indigo,
                  onTap: () => (onOpenVoiceBill ?? onGoToBilling)?.call(),
                ),
              if (feat.enableReturnExchange)
                _LaunchTile(
                  icon: HugeIcons.strokeRoundedReturnRequest,
                  label: 'Returns',
                  color: PosTheme.amber,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ReturnExchangeScreen(posApi: posApi, session: session),
                    ),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 14),

          // Menu/Catalog & Business Management
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              preset.isHospitality
                  ? 'MENU, ACCOUNTS & REPORTS'
                  : 'CATALOG, ALERTS ($alertTotal) & REPORTS',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w900,
                color: PosTheme.muted,
                letterSpacing: 0.8,
              ),
            ),
          ),
          _ResponsiveTileGrid(
            children: [
              _LaunchTile(
                icon: preset.isHospitality ? HugeIcons.strokeRoundedRestaurant01 : HugeIcons.strokeRoundedPackage,
                label: preset.isHospitality ? 'Menu / Thali' : 'Stock / Catalog',
                color: const Color(0xFF0284C7),
                onTap: onGoToStock,
              ),
              if (!preset.isHospitality &&
                  (feat.hasExpiryBatch ||
                      (!feat.isServiceIndustry &&
                          store?.businessCategoryCode != 'RESTAURANT_CAFE')))
                _LaunchTile(
                  icon: HugeIcons.strokeRoundedNotification02,
                  label: 'Alerts ($alertTotal)',
                  color: PosTheme.danger,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AlertsScreen(
                        posApi: posApi,
                        session: session,
                      ),
                    ),
                  ),
                ),
              if (feat.enablePurchases)
                _LaunchTile(
                  icon: HugeIcons.strokeRoundedDeliveryTruck01,
                  label: 'Purchases',
                  color: const Color(0xFF0369A1),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PurchasesScreen(posApi: posApi, session: session),
                    ),
                  ),
                ),
              if (feat.enableExpenses)
                _LaunchTile(
                  icon: HugeIcons.strokeRoundedWallet01,
                  label: 'Cashbook',
                  color: const Color(0xFF059669),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ExpensesScreen(posApi: posApi, session: session),
                    ),
                  ),
                ),
              if (feat.enableCreditLedger)
                _LaunchTile(
                  icon: HugeIcons.strokeRoundedBookOpen01,
                  label: 'Parties / Due',
                  color: const Color(0xFF0F766E),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => Scaffold(
                        appBar: AppBar(
                          title: const Text('Fixed Parties & Udhaar'),
                          backgroundColor: PosTheme.ink,
                          foregroundColor: Colors.white,
                        ),
                        body: LedgerScreen(posApi: posApi, session: session),
                      ),
                    ),
                  ),
                ),
              _LaunchTile(
                icon: HugeIcons.strokeRoundedAnalytics01,
                label: 'GST & P&L',
                color: const Color(0xFF7C3AED),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ReportsScreen(posApi: posApi, session: session),
                  ),
                ),
              ),
              if (feat.enableCrmLoyalty)
                _LaunchTile(
                  icon: HugeIcons.strokeRoundedLoyaltyCard,
                  label: 'CRM & Offers',
                  color: const Color(0xFFC026D3),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CrmShiftScreen(
                        posApi: posApi,
                        session: session,
                        initialTab: 0,
                      ),
                    ),
                  ),
                ),
              if (feat.enableShiftClose)
                _LaunchTile(
                  icon: HugeIcons.strokeRoundedSquareLockCheck01,
                  label: 'Day Close',
                  color: const Color(0xFF334155),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CrmShiftScreen(
                        posApi: posApi,
                        session: session,
                        initialTab: 1,
                      ),
                    ),
                  ),
                ),
              _LaunchTile(
                icon: HugeIcons.strokeRoundedAlarmClock,
                label: 'Reminders',
                color: const Color(0xFF0284C7),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => RemindersScreen(posApi: posApi, session: session),
                  ),
                ).then((_) => c.load()),
              ),
              if (session.isManagerOrOwner) ...[
                if (feat.enableRecipes)
                  _LaunchTile(
                    icon: HugeIcons.strokeRoundedTestTube01,
                    label: 'Recipes/BOM',
                    color: const Color(0xFF0D9488),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RecipesScreen(
                          posApi: posApi,
                          session: session,
                        ),
                      ),
                    ),
                  ),
                _LaunchTile(
                  icon: HugeIcons.strokeRoundedUserGroup,
                  label: 'Staff Roles',
                  color: const Color(0xFF059669),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => StaffManagementScreen(
                        posApi: posApi,
                        session: session,
                      ),
                    ),
                  ),
                ),
                _LaunchTile(
                  icon: HugeIcons.strokeRoundedSettings02,
                  label: 'Settings & WA',
                  color: const Color(0xFF4F46E5),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => StoreSettingsScreen(
                        posApi: posApi,
                        session: session,
                        onStoreUpdated: (st) => onStoreUpdated?.call(st),
                      ),
                    ),
                  ),
                ),
                _LaunchTile(
                  icon: HugeIcons.strokeRoundedStore01,
                  label: 'Logo/Brand',
                  color: PosTheme.ink,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ProfileBrandingScreen(
                        posApi: posApi,
                        session: session,
                        onStoreUpdated: (st) => onStoreUpdated?.call(st),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),

          const SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: _StatCard(
                  label: 'Total Receivable Due',
                  value: formatInr(s.totalReceivableDue),
                  color: PosTheme.amber,
                  icon: HugeIcons.strokeRoundedWallet01,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatCard(
                  label: "Today's GST Tax",
                  value: formatInr(s.todayTax),
                  color: PosTheme.emerald,
                  icon: HugeIcons.strokeRoundedPercent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _StatCard(
                  label: preset.isHospitality ? 'Menu & Thali Items' : 'Active Products',
                  value: '${s.totalProducts}',
                  color: PosTheme.ink,
                  icon: preset.isHospitality ? HugeIcons.strokeRoundedRestaurant01 : HugeIcons.strokeRoundedPackage,
                  onTap: onGoToStock,
                ),
              ),
              if (!preset.isHospitality) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: _StatCard(
                    label: 'Low / Out Stock',
                    value: '${s.lowStockProducts.length}',
                    color: PosTheme.amber,
                    icon: HugeIcons.strokeRoundedAlert02,
                    onTap: onGoToStock,
                  ),
                ),
              ],
            ],
          ),

          if (!preset.isHospitality && s.lowStockProducts.isNotEmpty) ...[
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Low Stock Alerts',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: PosTheme.ink,
                  ),
                ),
                TextButton(
                  onPressed: onGoToStock,
                  child: const Text('Restock →'),
                ),
              ],
            ),
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: PosTheme.border),
              ),
              child: Column(
                children: s.lowStockProducts.take(5).map((p) {
                  return ListTile(
                    dense: true,
                    leading: ProductThumbnail(
                      serverUrl: session.serverUrl,
                      imageUrl: p.imageUrl,
                      size: 38,
                      borderRadius: 9,
                    ),
                    title: Text(
                      p.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    trailing: Text(
                      '${formatQtyClean(p.stockQty)} ${p.unit}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        color: p.isOutOfStock
                            ? PosTheme.danger
                            : PosTheme.amber,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],

          if (!preset.isHospitality &&
              c.alerts != null &&
              (c.alerts!.expiredCount > 0 ||
                  c.alerts!.expiringSoonCount > 0 ||
                  c.alerts!.deadStockCount > 0)) ...[
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Expiry (≤25d) & Dead Stock Radar',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: PosTheme.ink,
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AlertsScreen(
                        posApi: posApi,
                        session: session,
                      ),
                    ),
                  ),
                  child: const Text('All Alerts →'),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: PosTheme.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Chip(
                        avatar: const AppIcon(HugeIcons.strokeRoundedCalendarBlock01, size: 15, color: PosTheme.danger),
                        label: Text(
                          'Expiring ≤25d: ${c.alerts!.expiredCount + c.alerts!.expiringSoonCount}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                        backgroundColor: PosTheme.dangerSoft,
                        side: BorderSide.none,
                      ),
                      Chip(
                        avatar: const AppIcon(HugeIcons.strokeRoundedPackage, size: 15, color: PosTheme.indigo),
                        label: Text(
                          'Not Selling: ${c.alerts!.deadStockCount} (${formatInr(c.alerts!.totalDeadStockValue)})',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                        backgroundColor: const Color(0xFFEEF2FF),
                        side: BorderSide.none,
                      ),
                    ],
                  ),
                  for (final ex in [...c.alerts!.expired, ...c.alerts!.expiringSoon].take(3))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const AppIcon(HugeIcons.strokeRoundedClock01, size: 18, color: PosTheme.danger),
                      title: Text(ex.name, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      subtitle: Text(
                        'Stock: ${formatQtyClean(ex.stockQty)} ${ex.unit}',
                        style: const TextStyle(fontSize: 11, color: PosTheme.muted),
                      ),
                      trailing: Text(
                        ex.daysUntilExpiry < 0 ? 'EXPIRED' : '${ex.daysUntilExpiry}d left',
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: PosTheme.danger),
                      ),
                    ),
                  for (final ds in c.alerts!.deadStock.take(2))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const AppIcon(HugeIcons.strokeRoundedPauseCircle, size: 18, color: PosTheme.indigo),
                      title: Text(ds.name, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      subtitle: const Text(
                        'Slow / Non-selling item',
                        style: TextStyle(fontSize: 11, color: PosTheme.muted),
                      ),
                      trailing: Text(
                        formatInr(ds.blockedCapital),
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: PosTheme.indigo),
                      ),
                    ),
                ],
              ),
            ),
          ],

          if (c.remindersPayload != null &&
              c.remindersPayload!.reminders
                  .where((r) => r.type == 'PAYMENT_DUE' && r.status == 'PENDING')
                  .isNotEmpty) ...[
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Udhar Payment Reminders',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: PosTheme.ink,
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RemindersScreen(
                        posApi: posApi,
                        session: session,
                      ),
                    ),
                  ),
                  child: const Text('All →'),
                ),
              ],
            ),
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: PosTheme.amber.withValues(alpha: 0.5)),
              ),
              child: Column(
                children: c.remindersPayload!.reminders
                    .where((r) => r.type == 'PAYMENT_DUE' && r.status == 'PENDING')
                    .take(4)
                    .map(
                      (r) => ListTile(
                        dense: true,
                        leading: const AppIcon(HugeIcons.strokeRoundedNotification02, color: PosTheme.amber, size: 20),
                        title: Text(
                          r.title,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                        ),
                        subtitle: Text(
                          r.dueAt != null ? 'Due: ${r.dueAt!.substring(0, 10)}' : r.message,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          ],

          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Recent Bills',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: PosTheme.ink,
                ),
              ),
              TextButton(
                onPressed: onGoToBills,
                child: const Text('All Bills →'),
              ),
            ],
          ),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: PosTheme.border),
            ),
            child: s.recentInvoices.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: Text('No bills created yet.')),
                  )
                : Column(
                    children: s.recentInvoices.map((inv) {
                      return ListTile(
                        dense: true,
                        onTap: () => ReceiptSheet.show(
                          context,
                          invoice: inv,
                          fallbackStore: session.store,
                        ),
                        title: Text(
                          '#${inv.invoiceNo} • ${inv.customerName}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        subtitle: Text(
                          '${inv.paymentMode} • ${inv.items.length} items',
                          style: const TextStyle(fontSize: 11),
                        ),
                        trailing: Text(
                          formatInr(inv.grandTotal),
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 13.5,
                            color: PosTheme.ink,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  const _MiniMetric(this.label, this.value, {this.onTap});
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          margin: const EdgeInsets.only(right: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.11),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(color: Colors.white70, fontSize: 10.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  maxLines: 1,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickPillCard extends StatelessWidget {
  const _QuickPillCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    required this.onTap,
  });

  final AppIconData icon;
  final String label;
  final String value;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: PosTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIcon(icon, size: 17, color: color),
            const SizedBox(height: 5),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: color),
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: PosTheme.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
    this.onTap,
  });

  final String label;
  final String value;
  final Color color;
  final AppIconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: PosTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIcon(icon, color: color, size: 20),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                style: TextStyle(
                  color: color,
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(color: PosTheme.muted, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

class _LaunchTile extends StatelessWidget {
  const _LaunchTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final AppIconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: PosTheme.border),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: AppIcon(icon, color: color, size: 20),
            ),
            const SizedBox(height: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 10.5,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                  color: PosTheme.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResponsiveTileGrid extends StatelessWidget {
  final List<Widget> children;

  const _ResponsiveTileGrid({required this.children});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 560 ? 4 : 3;
        final ratio = constraints.maxWidth >= 560 ? 1.15 : 1.05;
        return GridView.count(
          crossAxisCount: cols,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: ratio,
          children: children,
        );
      },
    );
  }
}
