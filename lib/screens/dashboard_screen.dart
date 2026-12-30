import 'dart:async';

import 'package:flutter/material.dart';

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

class DashboardScreen extends StatefulWidget {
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
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  DashboardSummary? _summary;
  StoreAlertsModel? _alerts;
  CashbookSummary? _cashbook;
  StoreRemindersPayload? _remindersPayload;
  List<DiningTableModel> _liveTables = [];
  List<KitchenOrderModel> _liveKots = [];
  Timer? _liveTimer;
  StreamSubscription<StoreRealtimeEvent>? _realtimeSub;
  int _lastSummaryRevision = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _lastSummaryRevision = widget.posApi.offlineSync.summaryRevision;
    widget.posApi.offlineSync.addListener(_onCacheUpdated);
    widget.refreshTrigger?.addListener(_onExternalRefresh);
    final cachedServer = widget.posApi.offlineSync.lastServerSummary;
    final storeKey = widget.session.storeId ?? widget.session.store?.id ?? widget.session.userId;
    if (cachedServer != null &&
        widget.posApi.offlineSync.lastServerSummaryStoreId == storeKey) {
      _summary = cachedServer;
      _loading = false;
    } else if (!widget.posApi.offlineSync.isOnline &&
        widget.posApi.offlineSync.snapshot != null) {
      _summary = widget.posApi.offlineSync.buildCachedSummary();
      _loading = false;
    }
    _load();
    _liveTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) {
        _refreshLiveSummary();
        _refreshLiveHospitality();
      },
    );
    _realtimeSub = widget.posApi.realtime.events.listen((_) {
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
    if (!mounted) return;
    try {
      final sumFuture = widget.posApi.fetchSummary(widget.session);
      final invFuture = widget.posApi
          .fetchInvoices(widget.session)
          .then<List<PosInvoice>?>((v) => v)
          .catchError((_) => null);
      final expFuture = widget.posApi
          .fetchExpenses(widget.session)
          .then<CashbookSummary?>((v) => v.cashbook)
          .catchError((_) => null);
      final rawSummary = await sumFuture;
      final invList = await invFuture;
      final cb = await expFuture;
      final reconciled = invList != null
          ? _reconcileSummaryWithInvoices(rawSummary, invList)
          : rawSummary;
      final storeKey =
          widget.session.storeId ?? widget.session.store?.id ?? widget.session.userId;
      widget.posApi.offlineSync.cacheServerSummary(storeKey, reconciled);
      if (!mounted) return;
      setState(() {
        _summary = reconciled;
        if (cb != null) _cashbook = cb;
      });
    } catch (_) {
      // silent background refresh
    }
  }

  void _onExternalRefresh() {
    if (!mounted) return;
    _load();
  }

  Future<void> _refreshLiveHospitality() async {
    if (!mounted) return;
    final feat = widget.session.store?.features ?? const CategoryFeaturesModel();
    if (!feat.enableTablesKot && !feat.enableKdsKitchen && !feat.enableOnlineOrders) return;
    try {
      final results = await Future.wait([
        if (feat.enableTablesKot)
          widget.posApi.fetchTables(widget.session).catchError((_) => _liveTables)
        else
          Future.value(const <DiningTableModel>[]),
        widget.posApi.fetchKots(widget.session).catchError((_) => _liveKots),
      ]);
      if (!mounted) return;
      setState(() {
        _liveTables = results[0] as List<DiningTableModel>;
        _liveKots = results[1] as List<KitchenOrderModel>;
      });
    } catch (_) {
      // silent refresh
    }
  }

  void _onCacheUpdated() {
    if (!mounted) return;
    final sync = widget.posApi.offlineSync;
    if (sync.summaryRevision > _lastSummaryRevision) {
      _lastSummaryRevision = sync.summaryRevision;
      if (sync.isOnline) {
        unawaited(_refreshLiveSummary());
        return;
      }
    }
    // Never clobber accurate server summary with partial offline snapshot while online
    if (sync.isOnline && _summary != null) return;
    if (sync.snapshot == null) return;
    setState(() {
      _summary = sync.buildCachedSummary();
    });
  }

  @override
  void dispose() {
    _realtimeSub?.cancel();
    _liveTimer?.cancel();
    widget.refreshTrigger?.removeListener(_onExternalRefresh);
    widget.posApi.offlineSync.removeListener(_onCacheUpdated);
    super.dispose();
  }

  Future<void> _load() async {
    _refreshLiveHospitality();
    setState(() {
      if (_summary == null) _loading = true;
      _error = null;
    });
    try {
      final sumFuture = widget.posApi.fetchSummary(widget.session);
      final invFuture = widget.posApi
          .fetchInvoices(widget.session)
          .then<List<PosInvoice>?>((v) => v)
          .catchError((_) => null);
      final alertsFuture = widget.posApi
          .fetchAlerts(widget.session)
          .then<StoreAlertsModel?>((v) => v)
          .catchError((_) => null);
      final expFuture = widget.posApi
          .fetchExpenses(widget.session)
          .then<CashbookSummary?>((v) => v.cashbook)
          .catchError((_) => null);
      final remFuture = widget.posApi
          .fetchReminders(widget.session)
          .then<StoreRemindersPayload?>((v) => v)
          .catchError((_) => null);
      final meFuture = widget.posApi
          .refreshMe(widget.session)
          .then<UserSession?>((v) => v)
          .catchError((_) => null);

      final rawRes = await sumFuture;
      final invList = await invFuture;
      final res = invList != null
          ? _reconcileSummaryWithInvoices(rawRes, invList)
          : rawRes;
      final storeKey =
          widget.session.storeId ?? widget.session.store?.id ?? widget.session.userId;
      widget.posApi.offlineSync.cacheServerSummary(storeKey, res);
      final al = await alertsFuture;
      final cb = await expFuture;
      final rem = await remFuture;
      final me = await meFuture;
      if (mounted) {
        if (me?.store != null) widget.onStoreUpdated?.call(me!.store!);
        setState(() {
          _summary = res;
          if (al != null) _alerts = al;
          if (cb != null) _cashbook = cb;
          if (rem != null) _remindersPayload = rem;
        });
      }
    } on PosApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to load command center.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: PosTheme.primary),
      );
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: const TextStyle(color: PosTheme.primary)),
            const SizedBox(height: 10),
            FilledButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }

    final s = _summary!;
    final store = widget.session.store;
    final preset = VerticalCategoryPreset.forStore(store);
    final feat = store?.features ?? const CategoryFeaturesModel();
    final isServiceJob =
        feat.isServiceIndustry &&
        store?.businessCategoryCode != 'HOTEL_RESORT' &&
        store?.businessCategoryCode != 'RESTAURANT_CAFE';
    final logoResolved = PosProduct.resolveImageUrl(
      widget.session.serverUrl,
      store?.logoUrl,
    );
    final drawerCash = (s.cashTotal -
            (_cashbook?.todayCashExpenses ?? 0) -
            (_cashbook?.todayCashRefunds ?? 0))
        .clamp(0.0, double.infinity);
    final alertTotal = _alerts?.totalAlerts ?? s.lowStockProducts.length;
    final hasOrderFlow =
        feat.enableTablesKot || feat.enableKdsKitchen || feat.enableOnlineOrders;

    void openTodayBills([String mode = 'ALL']) {
      if (widget.onOpenTodayBills != null) {
        widget.onOpenTodayBills!(mode);
      } else {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => BillsScreen(
              posApi: widget.posApi,
              session: widget.session,
              initialDateRange: 'TODAY',
              initialPaymentMode: mode,
              showAppBar: true,
            ),
          ),
        );
      }
    }

    void openLiveOrders() {
      if (widget.onOpenLiveOrders != null) {
        widget.onOpenLiveOrders!.call();
      } else {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => LiveOrdersScreen(
              posApi: widget.posApi,
              session: widget.session,
            ),
          ),
        );
      }
    }

    return RefreshIndicator(
      onRefresh: _load,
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
                        errorBuilder: (_, _, _) => const Icon(
                          Icons.storefront_rounded,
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
                    child: const Icon(
                      Icons.storefront_rounded,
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
                              widget.session.name,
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
                  onPressed: _load,
                  tooltip: 'Refresh Data',
                  style: IconButton.styleFrom(
                    backgroundColor: PosTheme.bg,
                    foregroundColor: PosTheme.ink,
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 20),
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
                            const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white, size: 12),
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
                          if (preset.isHospitality && widget.onGoToTables != null) {
                            widget.onGoToTables!.call();
                          } else {
                            widget.onGoToBilling?.call();
                          }
                        },
                        icon: Icon(
                          preset.isHospitality
                              ? Icons.table_restaurant_rounded
                              : Icons.point_of_sale_rounded,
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
                            (widget.onOpenVoiceBill ?? widget.onGoToBilling)?.call();
                          } else {
                            openTodayBills('ALL');
                          }
                        },
                        icon: Icon(
                          hasOrderFlow
                              ? Icons.list_alt_rounded
                              : feat.enableVoiceBilling
                              ? Icons.mic_rounded
                              : Icons.receipt_long_rounded,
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
                  icon: Icons.account_balance_wallet_rounded,
                  label: 'Drawer Cash',
                  value: formatInr(drawerCash),
                  color: PosTheme.emerald,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ExpensesScreen(posApi: widget.posApi, session: widget.session),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _QuickPillCard(
                  icon: Icons.receipt_long_rounded,
                  label: 'Today Bills',
                  value: '${s.todayBills} Bills',
                  color: PosTheme.indigo,
                  onTap: () => openTodayBills('ALL'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _QuickPillCard(
                  icon: Icons.menu_book_rounded,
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
                        body: LedgerScreen(posApi: widget.posApi, session: widget.session),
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
                final bookedCount = _liveTables
                    .where((t) => t.status != 'VACANT' || t.runningOrders.isNotEmpty)
                    .length;
                final openKots = _liveKots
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
                          child: const Icon(
                            Icons.receipt_long_rounded,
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
          ],

          if (_remindersPayload != null &&
              (_remindersPayload!.reminders.any((r) => r.status == 'PENDING') ||
                  (_remindersPayload!.subscriptionAlert?.daysLeft != null &&
                      _remindersPayload!.subscriptionAlert!.daysLeft! <= 7) ||
                  (_remindersPayload!.subscriptionAlert != null &&
                      _remindersPayload!.subscriptionAlert!.status != 'ACTIVE')))
            InkWell(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => RemindersScreen(
                    posApi: widget.posApi,
                    session: widget.session,
                  ),
                ),
              ).then((_) => _load()),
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
                    const Icon(
                      Icons.notifications_active_rounded,
                      color: PosTheme.amber,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _remindersPayload!.reminders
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
                            '${_remindersPayload!.reminders.where((r) => r.status == 'PENDING').length} pending notice(s) • ${_remindersPayload!.subscriptionAlert?.planName ?? "Plan"}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: PosTheme.slate,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: PosTheme.amber),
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
                icon: Icons.receipt_long_rounded,
                label: 'Today All Bills',
                color: PosTheme.primary,
                onTap: () => openTodayBills('ALL'),
              ),
              _LaunchTile(
                icon: Icons.point_of_sale_rounded,
                label: preset.isHospitality ? 'Quick Bill' : 'New Bill',
                color: PosTheme.ink,
                onTap: () => widget.onGoToBilling?.call(),
              ),
              if (hasOrderFlow)
                _LaunchTile(
                  icon: Icons.list_alt_rounded,
                  label: 'Live Orders',
                  color: const Color(0xFFEA580C),
                  onTap: openLiveOrders,
                ),
              if (feat.enableTablesKot)
                _LaunchTile(
                  icon: Icons.table_restaurant_rounded,
                  label: isServiceJob ? 'Bays/Chairs' : 'Tables/KOT',
                  color: const Color(0xFFD97706),
                  onTap: () {
                    if (widget.onGoToTables != null) {
                      widget.onGoToTables!.call();
                    } else {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => TablesKotScreen(
                            posApi: widget.posApi,
                            session: widget.session,
                          ),
                        ),
                      );
                    }
                  },
                ),
              if (preset.isHospitality)
                _LaunchTile(
                  icon: Icons.qr_code_2_rounded,
                  label: 'Today QR Menu',
                  color: const Color(0xFF059669),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => TodayMenuScreen(
                        posApi: widget.posApi,
                        session: widget.session,
                      ),
                    ),
                  ),
                ),
              if (feat.enableKdsKitchen || feat.enableOnlineOrders)
                _LaunchTile(
                  icon: Icons.soup_kitchen_rounded,
                  label: isServiceJob ? 'Job Queue' : 'Kitchen KDS',
                  color: const Color(0xFFE11D48),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => KitchenOrdersScreen(
                        posApi: widget.posApi,
                        session: widget.session,
                      ),
                    ),
                  ),
                ),
              if (preset.isHospitality || feat.enableOnlineOrders)
                _LaunchTile(
                  icon: Icons.delivery_dining_rounded,
                  label: 'Swiggy/Zomato',
                  color: const Color(0xFFEA580C),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SwiggyZomatoScreen(
                        posApi: widget.posApi,
                        session: widget.session,
                        onStoreUpdated: widget.onStoreUpdated,
                      ),
                    ),
                  ),
                ),
              if (feat.enableVoiceBilling)
                _LaunchTile(
                  icon: Icons.mic_rounded,
                  label: 'Voice Bill',
                  color: PosTheme.indigo,
                  onTap: () => (widget.onOpenVoiceBill ?? widget.onGoToBilling)?.call(),
                ),
              if (feat.enableReturnExchange)
                _LaunchTile(
                  icon: Icons.assignment_return_rounded,
                  label: 'Returns',
                  color: PosTheme.amber,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ReturnExchangeScreen(posApi: widget.posApi, session: widget.session),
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
                icon: preset.isHospitality ? Icons.restaurant_menu_rounded : Icons.inventory_2_rounded,
                label: preset.isHospitality ? 'Menu / Thali' : 'Stock / Catalog',
                color: const Color(0xFF0284C7),
                onTap: widget.onGoToStock,
              ),
              if (!preset.isHospitality &&
                  (feat.hasExpiryBatch ||
                      (!feat.isServiceIndustry &&
                          store?.businessCategoryCode != 'RESTAURANT_CAFE')))
                _LaunchTile(
                  icon: Icons.notifications_active_rounded,
                  label: 'Alerts ($alertTotal)',
                  color: PosTheme.danger,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AlertsScreen(
                        posApi: widget.posApi,
                        session: widget.session,
                      ),
                    ),
                  ),
                ),
              if (feat.enablePurchases)
                _LaunchTile(
                  icon: Icons.local_shipping_rounded,
                  label: 'Purchases',
                  color: const Color(0xFF0369A1),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PurchasesScreen(posApi: widget.posApi, session: widget.session),
                    ),
                  ),
                ),
              if (feat.enableExpenses)
                _LaunchTile(
                  icon: Icons.account_balance_wallet_rounded,
                  label: 'Cashbook',
                  color: const Color(0xFF059669),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ExpensesScreen(posApi: widget.posApi, session: widget.session),
                    ),
                  ),
                ),
              if (feat.enableCreditLedger)
                _LaunchTile(
                  icon: Icons.menu_book_rounded,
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
                        body: LedgerScreen(posApi: widget.posApi, session: widget.session),
                      ),
                    ),
                  ),
                ),
              _LaunchTile(
                icon: Icons.analytics_rounded,
                label: 'GST & P&L',
                color: const Color(0xFF7C3AED),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ReportsScreen(posApi: widget.posApi, session: widget.session),
                  ),
                ),
              ),
              if (feat.enableCrmLoyalty)
                _LaunchTile(
                  icon: Icons.loyalty_rounded,
                  label: 'CRM & Offers',
                  color: const Color(0xFFC026D3),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CrmShiftScreen(
                        posApi: widget.posApi,
                        session: widget.session,
                        initialTab: 0,
                      ),
                    ),
                  ),
                ),
              if (feat.enableShiftClose)
                _LaunchTile(
                  icon: Icons.lock_clock_rounded,
                  label: 'Day Close',
                  color: const Color(0xFF334155),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CrmShiftScreen(
                        posApi: widget.posApi,
                        session: widget.session,
                        initialTab: 1,
                      ),
                    ),
                  ),
                ),
              _LaunchTile(
                icon: Icons.alarm_on_rounded,
                label: 'Reminders',
                color: const Color(0xFF0284C7),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => RemindersScreen(posApi: widget.posApi, session: widget.session),
                  ),
                ).then((_) => _load()),
              ),
              if (widget.session.isManagerOrOwner) ...[
                if (feat.enableRecipes)
                  _LaunchTile(
                    icon: Icons.science_rounded,
                    label: 'Recipes/BOM',
                    color: const Color(0xFF0D9488),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RecipesScreen(
                          posApi: widget.posApi,
                          session: widget.session,
                        ),
                      ),
                    ),
                  ),
                _LaunchTile(
                  icon: Icons.groups_rounded,
                  label: 'Staff Roles',
                  color: const Color(0xFF059669),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => StaffManagementScreen(
                        posApi: widget.posApi,
                        session: widget.session,
                      ),
                    ),
                  ),
                ),
                _LaunchTile(
                  icon: Icons.settings_applications_rounded,
                  label: 'Settings & WA',
                  color: const Color(0xFF4F46E5),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => StoreSettingsScreen(
                        posApi: widget.posApi,
                        session: widget.session,
                        onStoreUpdated: (st) => widget.onStoreUpdated?.call(st),
                      ),
                    ),
                  ),
                ),
                _LaunchTile(
                  icon: Icons.store_mall_directory_rounded,
                  label: 'Logo/Brand',
                  color: PosTheme.ink,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ProfileBrandingScreen(
                        posApi: widget.posApi,
                        session: widget.session,
                        onStoreUpdated: (st) => widget.onStoreUpdated?.call(st),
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
                  icon: Icons.account_balance_wallet_outlined,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatCard(
                  label: "Today's GST Tax",
                  value: formatInr(s.todayTax),
                  color: PosTheme.emerald,
                  icon: Icons.percent_rounded,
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
                  icon: preset.isHospitality ? Icons.restaurant_menu_rounded : Icons.inventory_2_outlined,
                  onTap: widget.onGoToStock,
                ),
              ),
              if (!preset.isHospitality) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: _StatCard(
                    label: 'Low / Out Stock',
                    value: '${s.lowStockProducts.length}',
                    color: PosTheme.amber,
                    icon: Icons.warning_amber_rounded,
                    onTap: widget.onGoToStock,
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
                  onPressed: widget.onGoToStock,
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
                      serverUrl: widget.session.serverUrl,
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
              _alerts != null &&
              (_alerts!.expiredCount > 0 ||
                  _alerts!.expiringSoonCount > 0 ||
                  _alerts!.deadStockCount > 0)) ...[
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
                        posApi: widget.posApi,
                        session: widget.session,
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
                        avatar: const Icon(Icons.event_busy_rounded, size: 15, color: PosTheme.danger),
                        label: Text(
                          'Expiring ≤25d: ${_alerts!.expiredCount + _alerts!.expiringSoonCount}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                        backgroundColor: PosTheme.dangerSoft,
                        side: BorderSide.none,
                      ),
                      Chip(
                        avatar: const Icon(Icons.inventory_2_outlined, size: 15, color: PosTheme.indigo),
                        label: Text(
                          'Not Selling: ${_alerts!.deadStockCount} (${formatInr(_alerts!.totalDeadStockValue)})',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                        backgroundColor: const Color(0xFFEEF2FF),
                        side: BorderSide.none,
                      ),
                    ],
                  ),
                  for (final ex in [..._alerts!.expired, ..._alerts!.expiringSoon].take(3))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.schedule_rounded, size: 18, color: PosTheme.danger),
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
                  for (final ds in _alerts!.deadStock.take(2))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.pause_circle_outline_rounded, size: 18, color: PosTheme.indigo),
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

          if (_remindersPayload != null &&
              _remindersPayload!.reminders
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
                        posApi: widget.posApi,
                        session: widget.session,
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
                children: _remindersPayload!.reminders
                    .where((r) => r.type == 'PAYMENT_DUE' && r.status == 'PENDING')
                    .take(4)
                    .map(
                      (r) => ListTile(
                        dense: true,
                        leading: const Icon(Icons.notifications_active_rounded, color: PosTheme.amber, size: 20),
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
                onPressed: widget.onGoToBills,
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
                          fallbackStore: widget.session.store,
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

  final IconData icon;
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
            Icon(icon, size: 17, color: color),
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
  final IconData icon;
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
            Icon(icon, color: color, size: 20),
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

  final IconData icon;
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
              child: Icon(icon, color: color, size: 20),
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
