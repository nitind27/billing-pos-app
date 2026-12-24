import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/product_thumbnail.dart';
import 'alerts_screen.dart';
import 'crm_shift_screen.dart';
import 'expenses_screen.dart';
import 'kitchen_orders_screen.dart';
import 'ledger_screen.dart';
import 'profile_branding_screen.dart';
import 'purchases_screen.dart';
import 'receipt_sheet.dart';
import 'reminders_screen.dart';
import 'reports_screen.dart';
import 'return_exchange_screen.dart';
import 'tables_kot_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.posApi,
    required this.session,
    required this.onGoToStock,
    required this.onGoToBills,
    this.onGoToBilling,
    this.onOpenVoiceBill,
    this.onStoreUpdated,
  });

  final PosApi posApi;
  final UserSession session;
  final VoidCallback onGoToStock;
  final VoidCallback onGoToBills;
  final VoidCallback? onGoToBilling;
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
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.posApi.offlineSync.addListener(_onCacheUpdated);
    if (widget.posApi.offlineSync.snapshot != null) {
      _summary = widget.posApi.offlineSync.buildCachedSummary();
      _loading = false;
    }
    _load();
  }

  void _onCacheUpdated() {
    if (!mounted || widget.posApi.offlineSync.snapshot == null) return;
    setState(() {
      _summary = widget.posApi.offlineSync.buildCachedSummary();
    });
  }

  @override
  void dispose() {
    widget.posApi.offlineSync.removeListener(_onCacheUpdated);
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      if (_summary == null) _loading = true;
      _error = null;
    });
    try {
      final sumFuture = widget.posApi.fetchSummary(widget.session);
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

      final res = await sumFuture;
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
    final feat = store?.features ?? const CategoryFeaturesModel();
    final isServiceJob =
        feat.isServiceIndustry &&
        store?.businessCategoryCode != 'HOTEL_RESORT' &&
        store?.businessCategoryCode != 'RESTAURANT_CAFE';
    final logoResolved = PosProduct.resolveImageUrl(
      widget.session.serverUrl,
      store?.logoUrl,
    );
    final drawerCash = _cashbook?.netCashInDrawer ?? s.cashTotal;
    final alertTotal = _alerts?.totalAlerts ?? s.lowStockProducts.length;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // Hero Retail Command Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [PosTheme.ink, PosTheme.emeraldDeep],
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
                  children: [
                    if (logoResolved != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          color: Colors.white,
                          padding: const EdgeInsets.all(3),
                          child: Image.network(
                            logoResolved,
                            width: 40,
                            height: 40,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => const Icon(
                              Icons.storefront_rounded,
                              color: PosTheme.primary,
                              size: 32,
                            ),
                          ),
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.storefront_rounded,
                          color: PosTheme.primaryBright,
                          size: 24,
                        ),
                      ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            store?.name ?? 'Retail Command Center',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '${store?.category ?? "RETAIL"} • ${store?.tagline?.isNotEmpty == true ? store!.tagline! : "Fast POS, Voice & GST Hub"}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white70, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${s.todayBills} Bills',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "TODAY'S NET SALES",
                          style: TextStyle(
                            color: Colors.white60,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          formatInr(s.todaySales),
                          style: const TextStyle(
                            color: Color(0xFF34D399),
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Text(
                          'DRAWER CASH',
                          style: TextStyle(
                            color: Colors.white60,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          formatInr(drawerCash),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _MiniMetric('Cash', formatInr(s.cashTotal)),
                    _MiniMetric('UPI QR', formatInr(s.upiTotal)),
                    _MiniMetric('Card', formatInr(s.cardTotal)),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: PosTheme.primaryBright,
                          foregroundColor: PosTheme.inkDeep,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () => widget.onGoToBilling?.call(),
                        icon: const Icon(Icons.point_of_sale_rounded, size: 18),
                        label: const Text('Start POS Bill', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                    if (feat.enableVoiceBilling) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: PosTheme.indigo,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () =>
                              (widget.onOpenVoiceBill ?? widget.onGoToBilling)
                                  ?.call(),
                          icon: const Icon(Icons.mic_rounded, size: 18),
                          label: const Text(
                            'Voice Bill',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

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

          // Stage 1: Sell & Voice Billing
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'STAGE 1 • SELL & VOICE POS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: PosTheme.muted,
                letterSpacing: 0.8,
              ),
            ),
          ),
          _ResponsiveTileGrid(
            children: [
              _LaunchTile(
                icon: Icons.point_of_sale_rounded,
                label: 'New Bill',
                color: PosTheme.primary,
                onTap: () => widget.onGoToBilling?.call(),
              ),
              if (feat.enableVoiceBilling)
                _LaunchTile(
                  icon: Icons.mic_rounded,
                  label: 'Voice Bill',
                  color: PosTheme.indigo,
                  onTap: () => (widget.onOpenVoiceBill ?? widget.onGoToBilling)?.call(),
                ),
              _LaunchTile(
                icon: Icons.receipt_long_rounded,
                label: 'Bills/Quotes',
                color: PosTheme.ink,
                onTap: widget.onGoToBills,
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

          const SizedBox(height: 12),

          // Stage 2: Stock & Supply + Stage 3: Accounts & Tax
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'STAGE 2 & 3 • STOCK, ALERTS ($alertTotal) & ACCOUNTS',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: PosTheme.muted,
                letterSpacing: 0.8,
              ),
            ),
          ),
          _ResponsiveTileGrid(
            children: [
              _LaunchTile(
                icon: Icons.inventory_2_rounded,
                label: 'Catalog',
                color: const Color(0xFF0284C7),
                onTap: widget.onGoToStock,
              ),
              if (feat.hasExpiryBatch ||
                  (!feat.isServiceIndustry &&
                      store?.businessCategoryCode != 'RESTAURANT_CAFE'))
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
                  label: 'Parties',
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
              if (widget.session.isManagerOrOwner)
                _LaunchTile(
                  icon: Icons.store_mall_directory_rounded,
                  label: 'Logo/Profile',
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
          ),

          if (feat.enableTablesKot ||
              feat.enableKdsKitchen ||
              feat.enableOnlineOrders ||
              feat.enableCrmLoyalty ||
              feat.enableShiftClose) ...[
            const SizedBox(height: 12),
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'STAGE 4 • SERVICE OPERATIONS, CRM & DAY CLOSE',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: PosTheme.muted,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            _ResponsiveTileGrid(
              children: [
                if (feat.enableTablesKot)
                  _LaunchTile(
                    icon: Icons.table_restaurant_rounded,
                    label: isServiceJob ? 'Bays/Chairs' : 'Tables/KOT',
                    color: const Color(0xFFEA580C),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => TablesKotScreen(
                          posApi: widget.posApi,
                          session: widget.session,
                        ),
                      ),
                    ),
                  ),
                if (feat.enableKdsKitchen || feat.enableOnlineOrders)
                  _LaunchTile(
                    icon: Icons.soup_kitchen_rounded,
                    label: isServiceJob ? 'Job Queue' : 'KDS/Online',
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
                if (feat.enableCrmLoyalty)
                  _LaunchTile(
                    icon: Icons.loyalty_rounded,
                    label: 'CRM & Promo',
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
              ],
            ),
          ],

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
                  label: 'Active Products',
                  value: '${s.totalProducts}',
                  color: PosTheme.ink,
                  icon: Icons.inventory_2_outlined,
                ),
              ),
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
          ),

          if (s.lowStockProducts.isNotEmpty) ...[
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

          if (_alerts != null &&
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
  const _MiniMetric(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(color: Colors.white54, fontSize: 10.5),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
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
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 19,
                fontWeight: FontWeight.w900,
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
