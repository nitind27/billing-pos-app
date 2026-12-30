import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../services/realtime_socket_service.dart';
import '../theme/pos_theme.dart';
import 'receipt_sheet.dart';
import 'return_exchange_screen.dart';
import '../utils/app_toast.dart';
import 'package:hugeicons/hugeicons.dart';
import '../widgets/app_icon.dart';

bool _isThaliOrCombo(String name, [String? category]) {
  final text = '$name ${category ?? ''}'.toLowerCase();
  return text.contains('thali') ||
      text.contains('combo') ||
      text.contains('platter') ||
      text.contains('meal');
}

class _SoldItemStat {
  _SoldItemStat({
    required this.name,
    required this.unit,
    required this.qty,
    required this.amount,
    required this.isThali,
  });
  final String name;
  final String unit;
  double qty;
  double amount;
  final bool isThali;
}

class BillsScreen extends StatelessWidget {
  const BillsScreen({
    super.key,
    required this.posApi,
    required this.session,
    this.initialDateRange = 'ALL',
    this.initialPaymentMode = 'ALL',
    this.showAppBar = false,
  });

  final PosApi posApi;
  final UserSession session;
  final String initialDateRange; // 'TODAY' | 'YESTERDAY' | '7D' | 'ALL'
  final String initialPaymentMode;
  final bool showAppBar;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<_BillsController>(
      global: false,
      init: _BillsController(
        posApi: posApi,
        session: session,
        initialDateRange: initialDateRange,
        initialPaymentMode: initialPaymentMode,
      ),
      builder: (c) => _buildContent(context, c),
    );
  }

  Widget _buildContent(BuildContext context, _BillsController c) {
    final catMap = c.categoryLookup();
    final categories = c.categoryOptions();
    final filtered = c.filteredInvoices(catMap);

    // Count active TAX_INVOICE sales consistently with Home Dashboard
    final countingBills = filtered
        .where((i) => i.status != 'CANCELLED' && i.docType != 'ESTIMATE')
        .toList();
    double totalSales = 0;
    double cashTotal = 0;
    double upiTotal = 0;
    double cardTotal = 0;
    double thaliQty = 0;
    double thaliAmount = 0;
    final soldMap = <String, _SoldItemStat>{};

    for (final inv in countingBills) {
      totalSales += inv.grandTotal;
      final sumPaid = inv.cashPaid + inv.upiPaid + inv.cardPaid;
      if (sumPaid > 0) {
        cashTotal += inv.cashPaid;
        upiTotal += inv.upiPaid;
        cardTotal += inv.cardPaid;
      } else {
        final settled = inv.paidAmount > 0 ? inv.paidAmount : inv.grandTotal;
        if (inv.paymentMode == 'CASH') {
          cashTotal += settled;
        } else if (inv.paymentMode == 'UPI') {
          upiTotal += settled;
        } else if (inv.paymentMode == 'CARD') {
          cardTotal += settled;
        }
      }
      for (final it in inv.items) {
        final cat = (it.productId != null ? catMap[it.productId!] : null) ??
            catMap[it.productName.trim().toLowerCase()] ??
            '';
        final thali = _isThaliOrCombo(it.productName, cat);
        if (thali) {
          thaliQty += it.qty;
          thaliAmount += it.lineTotal;
        }
        final key = it.productName.trim().toLowerCase();
        final existing = soldMap[key];
        if (existing != null) {
          existing.qty += it.qty;
          existing.amount += it.lineTotal;
        } else {
          soldMap[key] = _SoldItemStat(
            name: it.productName,
            unit: it.unit,
            qty: it.qty,
            amount: it.lineTotal,
            isThali: thali,
          );
        }
      }
    }
    final soldList = soldMap.values.toList()
      ..sort((a, b) => b.amount.compareTo(a.amount));

    int activeFilterCount = 0;
    if (c.paymentMode.value != 'ALL') activeFilterCount++;
    if (c.itemFilter.value != 'ALL') activeFilterCount++;
    if (c.statusFilter.value != 'TAX_ACTIVE') activeFilterCount++;

    final body = Column(
      children: [
        // Clean, compact Filter Header (NO horizontal scrolling clutter!)
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: c.searchCtrl,
                      onChanged: (_) => c.onSearchChanged(),
                      decoration: InputDecoration(
                        hintText: 'Bill #, Naam, Table ya Item...',
                        prefixIcon: const AppIcon(HugeIcons.strokeRoundedSearch01, size: 19),
                        suffixIcon: c.searchCtrl.text.isNotEmpty
                            ? IconButton(
                                onPressed: c.clearSearch,
                                icon: const AppIcon(HugeIcons.strokeRoundedCancel01, size: 17),
                              )
                            : null,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                        filled: true,
                        fillColor: PosTheme.bg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: PosTheme.border),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => c.openAllFiltersSheet(context, categories),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 11),
                      side: BorderSide(
                        color: activeFilterCount > 0 ? PosTheme.primary : PosTheme.border,
                      ),
                      backgroundColor: activeFilterCount > 0
                          ? PosTheme.emeraldSoft
                          : Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: AppIcon(
                      HugeIcons.strokeRoundedFilterHorizontal,
                      size: 17,
                      color: activeFilterCount > 0 ? PosTheme.primary : PosTheme.ink,
                    ),
                    label: Text(
                      activeFilterCount > 0 ? 'Filter ($activeFilterCount)' : 'Filter',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: activeFilterCount > 0 ? PosTheme.primary : PosTheme.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ReturnExchangeScreen(
                          posApi: posApi,
                          session: session,
                        ),
                      ),
                    ).then((_) {
                      if (!c.isClosed) c.load();
                    }),
                    tooltip: 'Return / Exchange',
                    style: IconButton.styleFrom(
                      backgroundColor: PosTheme.amber,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const AppIcon(HugeIcons.strokeRoundedReturnRequest, size: 19),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Clean 1-row Quick Bar: Today/7D/All + Pay Dropdown + Category Dropdown
              Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: PosTheme.bg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: PosTheme.border),
                      ),
                      child: Row(
                        children: [
                          for (final d in const [
                            ('TODAY', 'Today'),
                            ('7D', '7D'),
                            ('ALL', 'All'),
                          ])
                            Expanded(
                              child: InkWell(
                                onTap: () => c.setDateRange(d.$1),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: c.dateRange.value == d.$1 ? PosTheme.ink : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    d.$2,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: c.dateRange.value == d.$1 ? Colors.white : PosTheme.muted,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 3,
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: c.paymentMode.value != 'ALL' ? PosTheme.emeraldSoft : PosTheme.bg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: c.paymentMode.value != 'ALL' ? PosTheme.primary : PosTheme.border,
                        ),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: c.paymentMode.value,
                          isExpanded: true,
                          isDense: true,
                          icon: const AppIcon(HugeIcons.strokeRoundedArrowDown01, size: 16),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: PosTheme.ink,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'ALL', child: Text('Pay: All')),
                            DropdownMenuItem(value: 'CASH', child: Text('Cash')),
                            DropdownMenuItem(value: 'UPI', child: Text('UPI')),
                            DropdownMenuItem(value: 'CARD', child: Text('Card')),
                            DropdownMenuItem(value: 'CREDIT', child: Text('Credit')),
                            DropdownMenuItem(value: 'SPLIT', child: Text('Split')),
                          ],
                          onChanged: (v) {
                            if (v != null) c.setPaymentMode(v);
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    flex: 4,
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: c.itemFilter.value != 'ALL' ? PosTheme.amberSoft : PosTheme.bg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: c.itemFilter.value != 'ALL' ? PosTheme.amber : PosTheme.border,
                        ),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: c.itemFilter.value,
                          isExpanded: true,
                          isDense: true,
                          icon: const AppIcon(HugeIcons.strokeRoundedArrowDown01, size: 16),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: PosTheme.ink,
                          ),
                          items: [
                            const DropdownMenuItem(value: 'ALL', child: Text('All Items')),
                            const DropdownMenuItem(value: 'THALI', child: Text('Thali/Combo')),
                            const DropdownMenuItem(value: 'SINGLE', child: Text('Single Items')),
                            for (final cat in categories)
                              DropdownMenuItem(
                                value: cat,
                                child: Text(cat, overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) c.setItemFilter(v);
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Sleek Single Sales Summary Card
        Container(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0F172A), Color(0xFF064E3B)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${countingBills.length} ${c.dateRange.value == 'TODAY' ? "TODAY BILLS" : "ACTIVE BILLS"}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 1),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          formatInr(totalSales),
                          style: const TextStyle(
                            color: Color(0xFF34D399),
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.16),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => c.openItemsSoldSheet(context, soldList, totalSales),
                    icon: const AppIcon(HugeIcons.strokeRoundedChartBarLine, size: 15),
                    label: Text(
                      'Items Sold (${soldList.length})',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  _MiniFilterStat(
                    label: 'Cash',
                    value: formatInr(cashTotal),
                    active: c.paymentMode.value == 'CASH',
                    onTap: () => c.setPaymentMode(c.paymentMode.value == 'CASH' ? 'ALL' : 'CASH'),
                  ),
                  const SizedBox(width: 6),
                  _MiniFilterStat(
                    label: 'UPI',
                    value: formatInr(upiTotal),
                    active: c.paymentMode.value == 'UPI',
                    onTap: () => c.setPaymentMode(c.paymentMode.value == 'UPI' ? 'ALL' : 'UPI'),
                  ),
                  const SizedBox(width: 6),
                  _MiniFilterStat(
                    label: 'Card',
                    value: formatInr(cardTotal),
                    active: c.paymentMode.value == 'CARD',
                    onTap: () => c.setPaymentMode(c.paymentMode.value == 'CARD' ? 'ALL' : 'CARD'),
                  ),
                  const SizedBox(width: 6),
                  _MiniFilterStat(
                    label: 'Thali (${formatQtyClean(thaliQty)})',
                    value: formatInr(thaliAmount),
                    active: c.itemFilter.value == 'THALI',
                    onTap: () => c.setItemFilter(c.itemFilter.value == 'THALI' ? 'ALL' : 'THALI'),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Clean Bills List
        Expanded(
          child: RefreshIndicator(
            onRefresh: c.load,
            child: c.loading
                ? const Center(
                    child: CircularProgressIndicator(color: PosTheme.primary),
                  )
                : c.error != null
                ? Center(child: Text(c.error!))
                : filtered.isEmpty
                ? const Center(
                    child: Text(
                      'Is filter me abhi koi bill nahi mila.',
                      style: TextStyle(color: PosTheme.muted, fontSize: 13),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final inv = filtered[idx];
                      final cancelled = inv.status == 'CANCELLED';
                      final isEstimate = inv.docType == 'ESTIMATE';
                      final modeColor = cancelled
                          ? PosTheme.danger
                          : inv.paymentMode == 'UPI'
                          ? PosTheme.indigo
                          : inv.paymentMode == 'CASH'
                          ? PosTheme.emerald
                          : const Color(0xFF0284C7);

                      return InkWell(
                        onTap: () => ReceiptSheet.show(
                          context,
                          invoice: inv,
                          fallbackStore: session.store,
                        ),
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: PosTheme.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: PosTheme.bg,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: PosTheme.border),
                                    ),
                                    child: Text(
                                      '#${inv.invoiceNo}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 11.5,
                                        color: PosTheme.ink,
                                        decoration: cancelled ? TextDecoration.lineThrough : null,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: modeColor.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      cancelled
                                          ? 'CANCELLED'
                                          : isEstimate
                                          ? 'ESTIMATE'
                                          : inv.paymentMode,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900,
                                        color: modeColor,
                                      ),
                                    ),
                                  ),
                                  if ((inv.tableName ?? '').isNotEmpty) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: PosTheme.amberSoft,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        inv.tableName!,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFFB45309),
                                        ),
                                      ),
                                    ),
                                  ],
                                  const Spacer(),
                                  Text(
                                    c.formatTime(inv.createdAt),
                                    style: const TextStyle(fontSize: 10.5, color: PosTheme.muted),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 7),
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          inv.customerName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 13.5,
                                            color: PosTheme.ink,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${inv.items.map((e) => '${formatQtyClean(e.qty)}× ${e.productName}').take(3).join(', ')}${inv.items.length > 3 ? ' +${inv.items.length - 3} more' : ''}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: PosTheme.muted,
                                            fontSize: 11.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    formatInr(inv.grandTotal),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 15.5,
                                      color: cancelled ? PosTheme.muted : PosTheme.ink,
                                      decoration: cancelled ? TextDecoration.lineThrough : null,
                                    ),
                                  ),
                                  if (!cancelled)
                                    PopupMenuButton<String>(
                                      padding: EdgeInsets.zero,
                                      icon: const AppIcon(HugeIcons.strokeRoundedMoreVertical, size: 19, color: PosTheme.muted),
                                      onSelected: (val) {
                                        if (val == 'PRINT') {
                                          ReceiptSheet.show(
                                            context,
                                            invoice: inv,
                                            fallbackStore: session.store,
                                          );
                                        } else if (val == 'CONVERT') {
                                          c.convertEstimate(inv);
                                        } else if (val == 'RETURN') {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) => ReturnExchangeScreen(
                                                posApi: posApi,
                                                session: session,
                                                initialInvoice: inv,
                                              ),
                                            ),
                                          ).then((_) {
                                            if (!c.isClosed) c.load();
                                          });
                                        } else if (val == 'VOID') {
                                          c.voidBill(context, inv);
                                        }
                                      },
                                      itemBuilder: (_) => [
                                        const PopupMenuItem(value: 'PRINT', child: Text('View / Print Bill')),
                                        if (isEstimate)
                                          const PopupMenuItem(value: 'CONVERT', child: Text('Convert to Tax Bill')),
                                        const PopupMenuItem(value: 'RETURN', child: Text('Return / Exchange')),
                                        if (session.isManagerOrOwner)
                                          const PopupMenuItem(
                                            value: 'VOID',
                                            child: Text('Cancel / Void Bill', style: TextStyle(color: PosTheme.danger)),
                                          ),
                                      ],
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );

    if (!showAppBar) return body;
    return Scaffold(
      backgroundColor: PosTheme.bg,
      appBar: AppBar(
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        title: Text(
          c.dateRange.value == 'TODAY' ? 'Today All Bills & Sales' : 'All Bills & Returns',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            onPressed: c.load,
            tooltip: 'Refresh',
            icon: const AppIcon(HugeIcons.strokeRoundedRefresh),
          ),
        ],
      ),
      body: body,
    );
  }
}

class _BillsController extends GetxController {
  _BillsController({
    required this.posApi,
    required this.session,
    required this.initialDateRange,
    required this.initialPaymentMode,
  });

  final PosApi posApi;
  final UserSession session;
  final String initialDateRange;
  final String initialPaymentMode;

  final searchCtrl = TextEditingController();
  Timer? _debounce;
  StreamSubscription<StoreRealtimeEvent>? _realtimeSub;

  List<PosInvoice> invoices = [];
  late final RxString dateRange;
  late final RxString paymentMode;
  final RxString itemFilter = 'ALL'.obs; // 'ALL' | 'THALI' | 'SINGLE' | category
  final RxString statusFilter = 'TAX_ACTIVE'.obs; // 'TAX_ACTIVE' | 'ALL' | 'ESTIMATE' | 'CANCELLED'
  bool loading = true;
  String? error;

  @override
  void onInit() {
    super.onInit();
    dateRange = initialDateRange.obs;
    paymentMode = initialPaymentMode.obs;
    final cached = posApi.offlineSync.snapshot?.invoices;
    if (cached != null && cached.isNotEmpty) {
      invoices = cached;
      loading = false;
    }
    load();
    _realtimeSub = posApi.realtime.events.listen((ev) {
      if (ev.type == 'bill' || ev.type == 'sync' || ev.type == 'order') {
        load(silent: true);
      }
    });
  }

  @override
  void onClose() {
    _realtimeSub?.cancel();
    _debounce?.cancel();
    searchCtrl.dispose();
    super.onClose();
  }

  void onSearchChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), () {
      if (!isClosed) update();
    });
  }

  void clearSearch() {
    searchCtrl.clear();
    update();
  }

  void setDateRange(String value) {
    dateRange.value = value;
    update();
  }

  void setPaymentMode(String value) {
    paymentMode.value = value;
    update();
  }

  void setItemFilter(String value) {
    itemFilter.value = value;
    update();
  }

  void setStatusFilter(String value) {
    statusFilter.value = value;
    update();
  }

  Future<void> load({bool silent = false}) async {
    if (!silent) {
      if (invoices.isEmpty) loading = true;
      error = null;
      update();
    }
    try {
      final list = await posApi.fetchInvoices(session);
      if (!isClosed) {
        invoices = list;
        update();
      }
    } on PosApiException catch (e) {
      if (!isClosed && !silent) {
        error = e.message;
        update();
      }
    } catch (_) {
      if (!isClosed && !silent) {
        error = 'Failed to load bills.';
        update();
      }
    } finally {
      if (!isClosed && !silent) {
        loading = false;
        update();
      }
    }
  }

  Map<String, String> categoryLookup() {
    final map = <String, String>{};
    final products = posApi.offlineSync.snapshot?.products ?? const [];
    for (final p in products) {
      map[p.id] = p.category;
      map[p.name.trim().toLowerCase()] = p.category;
    }
    return map;
  }

  List<String> categoryOptions() {
    final set = <String>{};
    final products = posApi.offlineSync.snapshot?.products ?? const [];
    for (final p in products) {
      if (p.category.trim().isNotEmpty) set.add(p.category.trim());
    }
    final list = set.toList()..sort();
    return list;
  }

  List<PosInvoice> filteredInvoices(Map<String, String> catMap) {
    final q = searchCtrl.text.trim().toLowerCase();
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final yesterdayStart = todayStart.subtract(const Duration(days: 1));
    final sevenDaysStart = todayStart.subtract(const Duration(days: 6));

    return invoices.where((inv) {
      final localDt = inv.createdAt.toLocal();
      if (dateRange.value == 'TODAY' && localDt.isBefore(todayStart)) return false;
      if (dateRange.value == 'YESTERDAY' &&
          (localDt.isBefore(yesterdayStart) || !localDt.isBefore(todayStart))) {
        return false;
      }
      if (dateRange.value == '7D' && localDt.isBefore(sevenDaysStart)) return false;

      if (statusFilter.value == 'TAX_ACTIVE' &&
          (inv.status == 'CANCELLED' || inv.docType == 'ESTIMATE')) {
        return false;
      } else if (statusFilter.value == 'ESTIMATE' && inv.docType != 'ESTIMATE') {
        return false;
      } else if (statusFilter.value == 'CANCELLED' && inv.status != 'CANCELLED') {
        return false;
      }

      if (paymentMode.value != 'ALL') {
        final splitMatch = (paymentMode.value == 'CASH' && inv.cashPaid > 0) ||
            (paymentMode.value == 'UPI' && inv.upiPaid > 0) ||
            (paymentMode.value == 'CARD' && inv.cardPaid > 0);
        if (inv.paymentMode != paymentMode.value && !splitMatch) return false;
      }

      if (itemFilter.value != 'ALL') {
        final matchesItem = inv.items.any((it) {
          final cat = (it.productId != null ? catMap[it.productId!] : null) ??
              catMap[it.productName.trim().toLowerCase()] ??
              '';
          if (itemFilter.value == 'THALI') return _isThaliOrCombo(it.productName, cat);
          if (itemFilter.value == 'SINGLE') return !_isThaliOrCombo(it.productName, cat);
          return cat == itemFilter.value;
        });
        if (!matchesItem) return false;
      }

      if (q.isEmpty) return true;
      return inv.invoiceNo.toLowerCase().contains(q) ||
          inv.customerName.toLowerCase().contains(q) ||
          (inv.customerPhone ?? '').toLowerCase().contains(q) ||
          (inv.tableName ?? '').toLowerCase().contains(q) ||
          (inv.kotNo ?? '').toLowerCase().contains(q) ||
          inv.items.any((it) => it.productName.toLowerCase().contains(q));
    }).toList();
  }

  Future<void> convertEstimate(PosInvoice inv) async {
    try {
      final taxInv = await posApi.convertEstimateToBill(
        session,
        inv.id,
        paymentMode: inv.paymentMode,
      );
      if (isClosed) return;
      AppToast.success('Converted ${inv.invoiceNo} -> Tax Invoice ${taxInv.invoiceNo}!');
      load();
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.error(e.message);
      }
    }
  }

  Future<void> voidBill(BuildContext context, PosInvoice inv) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cancel Bill #${inv.invoiceNo}?'),
        content: const Text(
          'Cancelling reverses deducted stock and adjusts customer Udhaar balance.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PosTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel Bill'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await posApi.cancelInvoice(session, inv.id);
      if (!isClosed) load();
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.show(e.message);
      }
    }
  }

  void openItemsSoldSheet(
    BuildContext context,
    List<_SoldItemStat> soldList,
    double totalSales,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        builder: (_, scrollCtrl) => Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          dateRange.value == 'TODAY'
                              ? 'Aaj Kya Kitna Becha (Today)'
                              : 'Items & Thali Sold Breakdown',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: PosTheme.ink,
                          ),
                        ),
                        Text(
                          '${soldList.length} items • Total ${formatInr(totalSales)} (Tap item to filter)',
                          style: const TextStyle(fontSize: 11.5, color: PosTheme.muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const AppIcon(HugeIcons.strokeRoundedCancel01),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: soldList.isEmpty
                  ? const Center(child: Text('No sold items in selected filter.'))
                  : ListView.separated(
                      controller: scrollCtrl,
                      padding: const EdgeInsets.all(14),
                      itemCount: soldList.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (_, idx) {
                        final item = soldList[idx];
                        return ListTile(
                          onTap: () {
                            Navigator.pop(ctx);
                            searchCtrl.text = item.name;
                            update();
                          },
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: item.isThali ? PosTheme.amber : PosTheme.border,
                            ),
                          ),
                          tileColor: item.isThali
                              ? PosTheme.amberSoft.withValues(alpha: 0.55)
                              : Colors.white,
                          leading: CircleAvatar(
                            backgroundColor: item.isThali
                                ? PosTheme.amber
                                : PosTheme.emeraldSoft,
                            child: AppIcon(
                              item.isThali
                                  ? HugeIcons.strokeRoundedRestaurant02
                                  : HugeIcons.strokeRoundedShoppingBag01,
                              size: 18,
                              color: item.isThali ? Colors.white : PosTheme.emerald,
                            ),
                          ),
                          title: Text(
                            item.name,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                          ),
                          subtitle: Text(
                            'Sold: ${formatQtyClean(item.qty)} ${item.unit}${item.isThali ? " • Thali/Combo" : ""}',
                            style: const TextStyle(fontSize: 11.5, color: PosTheme.muted),
                          ),
                          trailing: Text(
                            formatInr(item.amount),
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 14,
                              color: PosTheme.emerald,
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void openAllFiltersSheet(BuildContext context, List<String> categories) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => Obx(
        () => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Filter Bills & Sales',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: PosTheme.ink,
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          dateRange.value = 'TODAY';
                          paymentMode.value = 'ALL';
                          itemFilter.value = 'ALL';
                          statusFilter.value = 'TAX_ACTIVE';
                          searchCtrl.clear();
                          update();
                          Navigator.pop(ctx);
                        },
                        child: const Text('Reset', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text('Date Range', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: PosTheme.muted)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final d in const [
                        ('TODAY', 'Today'),
                        ('YESTERDAY', 'Yesterday'),
                        ('7D', 'Last 7 Days'),
                        ('ALL', 'All Dates'),
                      ])
                        ChoiceChip(
                          label: Text(d.$2),
                          selected: dateRange.value == d.$1,
                          selectedColor: PosTheme.ink,
                          checkmarkColor: Colors.white,
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: dateRange.value == d.$1 ? Colors.white : PosTheme.ink,
                          ),
                          onSelected: (_) => setDateRange(d.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text('Payment Mode', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: PosTheme.muted)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final m in const ['ALL', 'CASH', 'UPI', 'CARD', 'CREDIT', 'SPLIT'])
                        ChoiceChip(
                          label: Text(m == 'ALL' ? 'All Pay Modes' : m),
                          selected: paymentMode.value == m,
                          selectedColor: PosTheme.primary,
                          checkmarkColor: Colors.white,
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: paymentMode.value == m ? Colors.white : PosTheme.ink,
                          ),
                          onSelected: (_) => setPaymentMode(m),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text('Bill Type & Status', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: PosTheme.muted)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final st in const [
                        ('TAX_ACTIVE', 'Paid Tax Bills'),
                        ('ESTIMATE', 'Estimates / Quotes'),
                        ('CANCELLED', 'Cancelled Bills'),
                        ('ALL', 'Show All'),
                      ])
                        ChoiceChip(
                          label: Text(st.$2),
                          selected: statusFilter.value == st.$1,
                          selectedColor: PosTheme.indigo,
                          checkmarkColor: Colors.white,
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: statusFilter.value == st.$1 ? Colors.white : PosTheme.ink,
                          ),
                          onSelected: (_) => setStatusFilter(st.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text('Items & Categories (Thali / Dishes)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: PosTheme.muted)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final itemOpt in [
                        ('ALL', 'All Items'),
                        ('THALI', 'Thali / Combo'),
                        ('SINGLE', 'Single Items'),
                        ...categories.map((c) => (c, c)),
                      ])
                        ChoiceChip(
                          label: Text(itemOpt.$2),
                          selected: itemFilter.value == itemOpt.$1,
                          selectedColor: const Color(0xFFD97706),
                          checkmarkColor: Colors.white,
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: itemFilter.value == itemOpt.$1 ? Colors.white : PosTheme.ink,
                          ),
                          onSelected: (_) => setItemFilter(itemOpt.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: PosTheme.ink,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Apply Filters', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String formatTime(DateTime dt) {
    final local = dt.toLocal();
    final hr = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final min = local.minute.toString().padLeft(2, '0');
    final ampm = local.hour >= 12 ? 'PM' : 'AM';
    return '$hr:$min $ampm';
  }
}

class _MiniFilterStat extends StatelessWidget {
  const _MiniFilterStat({
    required this.label,
    required this.value,
    required this.active,
    required this.onTap,
  });

  final String label;
  final String value;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
          decoration: BoxDecoration(
            color: active
                ? PosTheme.primaryBright.withValues(alpha: 0.25)
                : Colors.white.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active ? PosTheme.primaryBright : Colors.white.withValues(alpha: 0.12),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontSize: 9.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 1),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  maxLines: 1,
                  style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}