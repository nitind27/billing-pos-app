import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../services/realtime_socket_service.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';
import 'receipt_sheet.dart';
import 'tables_kot_screen.dart';

class LiveOrdersController extends GetxController {
  LiveOrdersController({
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  final searchCtrl = TextEditingController();
  Timer? _pollTimer;
  StreamSubscription<StoreRealtimeEvent>? _realtimeSub;

  List<KitchenOrderModel> orders = [];
  List<DiningTableModel> tables = [];
  String tableFilter = 'ALL'; // 'ALL' | 'NO_TABLE' | tableName
  String statusFilter = 'ACTIVE'; // 'ACTIVE' | 'PREPARING' | 'READY' | 'SERVED' | 'CANCELLED' | 'ALL'
  String channelFilter = 'ALL'; // 'ALL' | 'DINE_IN' | 'TAKEAWAY' | 'ONLINE'
  String dateFilter = 'TODAY'; // 'TODAY' | 'ALL'
  bool loading = true;
  bool busy = false;
  String? bannerMsg;

  @override
  void onInit() {
    super.onInit();
    load();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) => load(silent: true),
    );
    _realtimeSub = posApi.realtime.events.listen((ev) {
      if (ev.type == 'order' || ev.type == 'table' || ev.type == 'bill' || ev.type == 'sync') {
        load(silent: true);
      }
    });
  }

  @override
  void onClose() {
    _realtimeSub?.cancel();
    _pollTimer?.cancel();
    searchCtrl.dispose();
    super.onClose();
  }

  void setTableFilter(String v) {
    tableFilter = v;
    update();
  }

  void setStatusFilter(String v) {
    statusFilter = v;
    update();
  }

  void setChannelFilter(String v) {
    channelFilter = v;
    update();
  }

  void toggleDateFilter() {
    dateFilter = dateFilter == 'TODAY' ? 'ALL' : 'TODAY';
    update();
  }

  void clearSearch() {
    searchCtrl.clear();
    update();
  }

  Future<void> load({bool silent = false}) async {
    if (!silent && orders.isEmpty) {
      loading = true;
      update();
    }
    try {
      final results = await Future.wait([
        posApi.fetchKots(session),
        posApi.fetchTables(session).catchError((_) => tables),
      ]);
      if (isClosed) return;
      orders = results[0] as List<KitchenOrderModel>;
      tables = results[1] as List<DiningTableModel>;
      loading = false;
      update();
    } catch (_) {
      if (!isClosed) {
        loading = false;
        update();
      }
    }
  }

  List<String> tableOptions() {
    final names = <String>{};
    for (final t in tables) {
      if (t.tableName.trim().isNotEmpty) names.add(t.tableName.trim());
    }
    for (final o in orders) {
      if ((o.tableName ?? '').trim().isNotEmpty) names.add(o.tableName!.trim());
    }
    final list = names.toList()..sort();
    return list;
  }

  List<KitchenOrderModel> filteredOrders() {
    final q = searchCtrl.text.trim().toLowerCase();
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);

    return orders.where((o) {
      if (dateFilter == 'TODAY') {
        final dt = DateTime.tryParse(o.createdAt)?.toLocal();
        if (dt != null && dt.isBefore(todayStart)) return false;
      }

      final settled = o.status == 'SERVED' || (o.invoiceId != null && o.invoiceId!.isNotEmpty);
      if (statusFilter == 'ACTIVE') {
        if (o.status == 'CANCELLED' || settled) return false;
      } else if (statusFilter == 'SERVED') {
        if (!settled) return false;
      } else if (statusFilter != 'ALL') {
        if (o.status != statusFilter) return false;
      }

      if (tableFilter == 'NO_TABLE') {
        if ((o.tableName ?? '').trim().isNotEmpty) return false;
      } else if (tableFilter != 'ALL') {
        if ((o.tableName ?? '').trim() != tableFilter) return false;
      }

      if (channelFilter == 'DINE_IN' &&
          o.channel != 'COUNTER' &&
          (o.tableName ?? '').isEmpty) {
        return false;
      } else if (channelFilter == 'TAKEAWAY' &&
          o.channel != 'TAKEAWAY' &&
          !o.kotNo.toUpperCase().contains('TAK')) {
        return false;
      } else if (channelFilter == 'ONLINE' && o.channel == 'COUNTER') {
        return false;
      }

      if (q.isEmpty) return true;
      return o.customerName.toLowerCase().contains(q) ||
          (o.customerPhone ?? '').toLowerCase().contains(q) ||
          (o.tableName ?? '').toLowerCase().contains(q) ||
          o.kotNo.toLowerCase().contains(q) ||
          o.items.any((i) => i.productName.toLowerCase().contains(q));
    }).toList();
  }

  Future<void> markReady(KitchenOrderModel o) async {
    busy = true;
    update();
    try {
      await posApi.updateKotStatus(session, id: o.id, status: 'READY');
      if (!isClosed) {
        bannerMsg = '${o.kotNo} marked READY ✓';
        update();
      }
      await load(silent: true);
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.show(e.message);
      }
    } finally {
      if (!isClosed) {
        busy = false;
        update();
      }
    }
  }

  Future<void> settleOrder(BuildContext context, KitchenOrderModel o, String mode) async {
    busy = true;
    update();
    try {
      final inv = await posApi.createInvoice(session, {
        'docType': 'TAX_INVOICE',
        'orderType': o.channel != 'COUNTER' ? o.channel : 'DINE_IN',
        'tableId': o.tableId,
        'tableName': o.tableName,
        'kotId': o.id,
        'kotNo': o.kotNo,
        'customerName': o.customerName,
        'customerPhone': o.customerPhone,
        'paymentMode': mode,
        'cashPaid': mode == 'CASH' ? o.totalAmount : 0,
        'upiPaid': mode == 'UPI' ? o.totalAmount : 0,
        'cardPaid': mode == 'CARD' ? o.totalAmount : 0,
        'items': o.items
            .map(
              (it) => {
                'productId': it.productId,
                'productName': it.productName,
                'unit': it.unit,
                'unitPrice': it.unitPrice,
                'gstRate': it.gstRate,
                'qty': it.qty,
                'discountPct': 0,
              },
            )
            .toList(),
      });
      if (isClosed) return;
      bannerMsg = 'Payment Done ($mode) · ${o.customerName} -> Bill ${inv.invoiceNo}';
      update();
      await load(silent: true);
      if (isClosed || !context.mounted) return;
      ReceiptSheet.show(
        context,
        invoice: inv,
        fallbackStore: session.store,
      );
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.show(e.message);
      }
    } finally {
      if (!isClosed) {
        busy = false;
        update();
      }
    }
  }
}

class LiveOrdersScreen extends StatelessWidget {
  const LiveOrdersScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<LiveOrdersController>(
      global: false,
      init: LiveOrdersController(posApi: posApi, session: session),
      builder: (c) {
        final tableOptions = c.tableOptions();
        final filtered = c.filteredOrders();
        final activeOrders = c.orders
            .where((o) =>
                o.status != 'CANCELLED' &&
                o.status != 'SERVED' &&
                (o.invoiceId == null || o.invoiceId!.isEmpty))
            .toList();
        final preparingCount = activeOrders.where((o) => o.status == 'PREPARING').length;
        final readyCount = activeOrders.where((o) => o.status == 'READY').length;
        final pendingVal = activeOrders.fold<double>(0, (s, o) => s + o.totalAmount);
        final canSettle = c.session.role != 'CHEF' && c.session.role != 'WAITER';

        return Scaffold(
          backgroundColor: PosTheme.bg,
          appBar: AppBar(
            backgroundColor: PosTheme.ink,
            foregroundColor: Colors.white,
            title: const Text(
              'Live Incoming Orders',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            actions: [
              if ((c.session.store?.features.enableTablesKot ?? false))
                TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => TablesKotScreen(
                        posApi: c.posApi,
                        session: c.session,
                      ),
                    ),
                  ),
                  icon: const AppIcon(
                    HugeIcons.strokeRoundedDiningTable,
                    color: PosTheme.primaryBright,
                    size: 18,
                  ),
                  label: const Text(
                    'Tables',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                  ),
                ),
              IconButton(
                onPressed: () => c.load(),
                icon: const AppIcon(HugeIcons.strokeRoundedRefresh),
              ),
            ],
          ),
          body: Column(
            children: [
              Container(
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Quick KPI Strip
                    Row(
                      children: [
                        _OrderKpi('Active', '${activeOrders.length}', PosTheme.amber),
                        const SizedBox(width: 6),
                        _OrderKpi('Cooking', '$preparingCount', const Color(0xFFEA580C)),
                        const SizedBox(width: 6),
                        _OrderKpi('Ready', '$readyCount', PosTheme.emerald),
                        const SizedBox(width: 6),
                        _OrderKpi('Pending', formatInr(pendingVal), PosTheme.ink),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Search Customer Name / Table / KOT / Dish
                    TextField(
                      controller: c.searchCtrl,
                      onChanged: (_) => c.update(),
                      decoration: InputDecoration(
                        hintText: 'Naam, phone, table number, KOT # ya item search karein...',
                        prefixIcon: const AppIcon(HugeIcons.strokeRoundedSearch01, size: 19),
                        suffixIcon: c.searchCtrl.text.isNotEmpty
                            ? IconButton(
                                onPressed: c.clearSearch,
                                icon: const AppIcon(HugeIcons.strokeRoundedCancel01, size: 17),
                              )
                            : null,
                        isDense: true,
                        filled: true,
                        fillColor: PosTheme.bg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: PosTheme.border),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Table Number Chips
                    SizedBox(
                      height: 32,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final opt in [
                            ('ALL', 'All Tables'),
                            ('NO_TABLE', 'Takeaway/Online'),
                            ...tableOptions.map((t) => (t, t)),
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(
                                  opt.$2,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: c.tableFilter == opt.$1 ? Colors.white : PosTheme.ink,
                                  ),
                                ),
                                selected: c.tableFilter == opt.$1,
                                selectedColor: const Color(0xFFEA580C),
                                checkmarkColor: Colors.white,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => c.setTableFilter(opt.$1),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    // Status + Date Chips
                    SizedBox(
                      height: 32,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final st in const [
                            ('ACTIVE', 'Active Open'),
                            ('PREPARING', 'Preparing'),
                            ('READY', 'Ready'),
                            ('SERVED', 'Paid / Settled'),
                            ('CANCELLED', 'Cancelled'),
                            ('ALL', 'All'),
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(
                                  st.$2,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: c.statusFilter == st.$1 ? Colors.white : PosTheme.ink,
                                  ),
                                ),
                                selected: c.statusFilter == st.$1,
                                selectedColor: PosTheme.ink,
                                checkmarkColor: Colors.white,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => c.setStatusFilter(st.$1),
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(
                                c.dateFilter == 'TODAY' ? 'Today Only' : 'All Dates',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: c.dateFilter == 'TODAY' ? Colors.white : PosTheme.ink,
                                ),
                              ),
                              selected: c.dateFilter == 'TODAY',
                              selectedColor: PosTheme.primary,
                              checkmarkColor: Colors.white,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) => c.toggleDateFilter(),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    // Channel Filter Chips
                    SizedBox(
                      height: 30,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final ch in const [
                            ('ALL', 'All Channels'),
                            ('DINE_IN', 'Dine-In'),
                            ('TAKEAWAY', 'Takeaway'),
                            ('ONLINE', 'Online / App'),
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(
                                  ch.$2,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: c.channelFilter == ch.$1 ? Colors.white : PosTheme.muted,
                                  ),
                                ),
                                selected: c.channelFilter == ch.$1,
                                selectedColor: PosTheme.indigo,
                                checkmarkColor: Colors.white,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => c.setChannelFilter(ch.$1),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (c.bannerMsg != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        decoration: BoxDecoration(
                          color: PosTheme.emeraldSoft,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: PosTheme.emerald),
                        ),
                        child: Text(
                          c.bannerMsg!,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: PosTheme.emerald,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () => c.load(),
                  child: c.loading
                      ? const Center(child: CircularProgressIndicator(color: PosTheme.primary))
                      : filtered.isEmpty
                      ? const Center(
                          child: Text(
                            'Is filter me abhi koi order nahi hai.',
                            style: TextStyle(color: PosTheme.muted, fontSize: 13),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, idx) {
                            final o = filtered[idx];
                            final settled = o.status == 'SERVED' ||
                                (o.invoiceId != null && o.invoiceId!.isNotEmpty);
                            final cancelled = o.status == 'CANCELLED';

                            return Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: o.status == 'READY'
                                      ? PosTheme.emerald
                                      : settled
                                      ? PosTheme.border
                                      : PosTheme.amber,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: (o.tableName ?? '').isNotEmpty
                                              ? PosTheme.amberSoft
                                              : const Color(0xFFEEF2FF),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          (o.tableName ?? '').isNotEmpty
                                              ? o.tableName!
                                              : o.channel,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w900,
                                            color: (o.tableName ?? '').isNotEmpty
                                                ? const Color(0xFFB45309)
                                                : PosTheme.indigo,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${o.customerName}${o.customerPhone != null && o.customerPhone!.isNotEmpty ? " · ${o.customerPhone}" : ""}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 13.5,
                                            color: PosTheme.ink,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        formatInr(o.totalAmount),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 14,
                                          color: PosTheme.emerald,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    o.items
                                        .map((i) => '${formatQtyClean(i.qty)}× ${i.productName}')
                                        .join(', '),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: PosTheme.slate,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        '${o.kotNo} • ${o.channel}',
                                        style: const TextStyle(fontSize: 11, color: PosTheme.muted),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: cancelled
                                              ? const Color(0xFFFEE2E2)
                                              : settled
                                              ? PosTheme.emeraldSoft
                                              : o.status == 'READY'
                                              ? const Color(0xFFE0F2FE)
                                              : PosTheme.amberSoft,
                                          borderRadius: BorderRadius.circular(99),
                                        ),
                                        child: Text(
                                          settled ? 'PAID / SETTLED' : o.status,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w900,
                                            color: cancelled
                                                ? PosTheme.danger
                                                : settled
                                                ? PosTheme.emerald
                                                : o.status == 'READY'
                                                ? const Color(0xFF0369A1)
                                                : const Color(0xFFB45309),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (!cancelled && !settled && (canSettle || o.status == 'PREPARING')) ...[
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        if (o.status == 'PREPARING' &&
                                            c.session.role != 'WAITER')
                                          Padding(
                                            padding: const EdgeInsets.only(right: 6),
                                            child: OutlinedButton(
                                              style: OutlinedButton.styleFrom(
                                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                                minimumSize: Size.zero,
                                              ),
                                              onPressed: c.busy ? null : () => c.markReady(o),
                                              child: const Text(
                                                'Mark Ready',
                                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                                              ),
                                            ),
                                          ),
                                        if (canSettle)
                                          for (final pm in const ['CASH', 'UPI', 'CARD'])
                                            Expanded(
                                              child: Padding(
                                                padding: const EdgeInsets.only(left: 4),
                                                child: FilledButton(
                                                  style: FilledButton.styleFrom(
                                                    backgroundColor: pm == 'CASH'
                                                        ? PosTheme.emerald
                                                        : pm == 'UPI'
                                                        ? PosTheme.indigo
                                                        : PosTheme.ink,
                                                    padding: const EdgeInsets.symmetric(vertical: 6),
                                                    minimumSize: Size.zero,
                                                  ),
                                                  onPressed: c.busy ? null : () => c.settleOrder(context, o, pm),
                                                  child: Text(
                                                    '$pm Done',
                                                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800),
                                                  ),
                                                ),
                                              ),
                                            ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _OrderKpi extends StatelessWidget {
  const _OrderKpi(this.label, this.value, this.color);
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: PosTheme.bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: PosTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: PosTheme.muted),
            ),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: color),
            ),
          ],
        ),
      ),
    );
  }
}