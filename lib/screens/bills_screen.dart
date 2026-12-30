import 'dart:async';

import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../services/realtime_socket_service.dart';
import '../theme/pos_theme.dart';
import 'receipt_sheet.dart';
import 'return_exchange_screen.dart';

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

class BillsScreen extends StatefulWidget {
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
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  StreamSubscription<StoreRealtimeEvent>? _realtimeSub;

  List<PosInvoice> _invoices = [];
  late String _dateRange;
  late String _paymentMode;
  String _itemFilter = 'ALL'; // 'ALL' | 'THALI' | 'SINGLE' | category
  String _statusFilter = 'TAX_ACTIVE'; // 'TAX_ACTIVE' | 'ALL' | 'ESTIMATE' | 'CANCELLED'
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _dateRange = widget.initialDateRange;
    _paymentMode = widget.initialPaymentMode;
    final cached = widget.posApi.offlineSync.snapshot?.invoices;
    if (cached != null && cached.isNotEmpty) {
      _invoices = cached;
      _loading = false;
    }
    _load();
    _realtimeSub = widget.posApi.realtime.events.listen((ev) {
      if (ev.type == 'bill' || ev.type == 'sync' || ev.type == 'order') {
        _load(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _realtimeSub?.cancel();
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        if (_invoices.isEmpty) _loading = true;
        _error = null;
      });
    }
    try {
      final list = await widget.posApi.fetchInvoices(widget.session);
      if (mounted) setState(() => _invoices = list);
    } on PosApiException catch (e) {
      if (mounted && !silent) setState(() => _error = e.message);
    } catch (_) {
      if (mounted && !silent) setState(() => _error = 'Failed to load bills.');
    } finally {
      if (mounted && !silent) setState(() => _loading = false);
    }
  }

  Map<String, String> _categoryLookup() {
    final map = <String, String>{};
    final products = widget.posApi.offlineSync.snapshot?.products ?? const [];
    for (final p in products) {
      map[p.id] = p.category;
      map[p.name.trim().toLowerCase()] = p.category;
    }
    return map;
  }

  List<String> _categoryOptions() {
    final set = <String>{};
    final products = widget.posApi.offlineSync.snapshot?.products ?? const [];
    for (final p in products) {
      if (p.category.trim().isNotEmpty) set.add(p.category.trim());
    }
    final list = set.toList()..sort();
    return list;
  }

  List<PosInvoice> _filteredInvoices(Map<String, String> catMap) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final yesterdayStart = todayStart.subtract(const Duration(days: 1));
    final sevenDaysStart = todayStart.subtract(const Duration(days: 6));

    return _invoices.where((inv) {
      final localDt = inv.createdAt.toLocal();
      if (_dateRange == 'TODAY' && localDt.isBefore(todayStart)) return false;
      if (_dateRange == 'YESTERDAY' &&
          (localDt.isBefore(yesterdayStart) || !localDt.isBefore(todayStart))) {
        return false;
      }
      if (_dateRange == '7D' && localDt.isBefore(sevenDaysStart)) return false;

      if (_statusFilter == 'TAX_ACTIVE' &&
          (inv.status == 'CANCELLED' || inv.docType == 'ESTIMATE')) {
        return false;
      } else if (_statusFilter == 'ESTIMATE' && inv.docType != 'ESTIMATE') {
        return false;
      } else if (_statusFilter == 'CANCELLED' && inv.status != 'CANCELLED') {
        return false;
      }

      if (_paymentMode != 'ALL') {
        final splitMatch = (_paymentMode == 'CASH' && inv.cashPaid > 0) ||
            (_paymentMode == 'UPI' && inv.upiPaid > 0) ||
            (_paymentMode == 'CARD' && inv.cardPaid > 0);
        if (inv.paymentMode != _paymentMode && !splitMatch) return false;
      }

      if (_itemFilter != 'ALL') {
        final matchesItem = inv.items.any((it) {
          final cat = (it.productId != null ? catMap[it.productId!] : null) ??
              catMap[it.productName.trim().toLowerCase()] ??
              '';
          if (_itemFilter == 'THALI') return _isThaliOrCombo(it.productName, cat);
          if (_itemFilter == 'SINGLE') return !_isThaliOrCombo(it.productName, cat);
          return cat == _itemFilter;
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

  Future<void> _convertEstimate(PosInvoice inv) async {
    try {
      final taxInv = await widget.posApi.convertEstimateToBill(
        widget.session,
        inv.id,
        paymentMode: inv.paymentMode,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Converted ${inv.invoiceNo} -> Tax Invoice ${taxInv.invoiceNo}!'),
          backgroundColor: PosTheme.primary,
        ),
      );
      _load();
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: PosTheme.danger),
        );
      }
    }
  }

  Future<void> _voidBill(PosInvoice inv) async {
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
      await widget.posApi.cancelInvoice(widget.session, inv.id);
      _load();
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    }
  }

  void _openItemsSoldSheet(List<_SoldItemStat> soldList, double totalSales) {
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
                          _dateRange == 'TODAY'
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
                    icon: const Icon(Icons.close_rounded),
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
                            setState(() => _searchCtrl.text = item.name);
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
                            child: Icon(
                              item.isThali
                                  ? Icons.restaurant_rounded
                                  : Icons.shopping_bag_outlined,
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

  void _openAllFiltersSheet(List<String> categories) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          void apply(VoidCallback fn) {
            setState(fn);
            setSheetState(() {});
          }

          return SafeArea(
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
                            apply(() {
                              _dateRange = 'TODAY';
                              _paymentMode = 'ALL';
                              _itemFilter = 'ALL';
                              _statusFilter = 'TAX_ACTIVE';
                              _searchCtrl.clear();
                            });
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
                            selected: _dateRange == d.$1,
                            selectedColor: PosTheme.ink,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _dateRange == d.$1 ? Colors.white : PosTheme.ink,
                            ),
                            onSelected: (_) => apply(() => _dateRange = d.$1),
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
                            selected: _paymentMode == m,
                            selectedColor: PosTheme.primary,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _paymentMode == m ? Colors.white : PosTheme.ink,
                            ),
                            onSelected: (_) => apply(() => _paymentMode = m),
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
                            selected: _statusFilter == st.$1,
                            selectedColor: PosTheme.indigo,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _statusFilter == st.$1 ? Colors.white : PosTheme.ink,
                            ),
                            onSelected: (_) => apply(() => _statusFilter = st.$1),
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
                            selected: _itemFilter == itemOpt.$1,
                            selectedColor: const Color(0xFFD97706),
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _itemFilter == itemOpt.$1 ? Colors.white : PosTheme.ink,
                            ),
                            onSelected: (_) => apply(() => _itemFilter = itemOpt.$1),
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
          );
        },
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    final hr = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final min = local.minute.toString().padLeft(2, '0');
    final ampm = local.hour >= 12 ? 'PM' : 'AM';
    return '$hr:$min $ampm';
  }

  @override
  Widget build(BuildContext context) {
    final catMap = _categoryLookup();
    final categories = _categoryOptions();
    final filtered = _filteredInvoices(catMap);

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
    if (_paymentMode != 'ALL') activeFilterCount++;
    if (_itemFilter != 'ALL') activeFilterCount++;
    if (_statusFilter != 'TAX_ACTIVE') activeFilterCount++;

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
                      controller: _searchCtrl,
                      onChanged: (_) {
                        _debounce?.cancel();
                        _debounce = Timer(const Duration(milliseconds: 220), () {
                          if (mounted) setState(() {});
                        });
                      },
                      decoration: InputDecoration(
                        hintText: 'Bill #, Naam, Table ya Item...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 19),
                        suffixIcon: _searchCtrl.text.isNotEmpty
                            ? IconButton(
                                onPressed: () => setState(() => _searchCtrl.clear()),
                                icon: const Icon(Icons.clear_rounded, size: 17),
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
                    onPressed: () => _openAllFiltersSheet(categories),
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
                    icon: Icon(
                      Icons.tune_rounded,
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
                          posApi: widget.posApi,
                          session: widget.session,
                        ),
                      ),
                    ).then((_) {
                      if (mounted) _load();
                    }),
                    tooltip: 'Return / Exchange',
                    style: IconButton.styleFrom(
                      backgroundColor: PosTheme.amber,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.assignment_return_rounded, size: 19),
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
                                onTap: () => setState(() => _dateRange = d.$1),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _dateRange == d.$1 ? PosTheme.ink : Colors.transparent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    d.$2,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: _dateRange == d.$1 ? Colors.white : PosTheme.muted,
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
                        color: _paymentMode != 'ALL' ? PosTheme.emeraldSoft : PosTheme.bg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _paymentMode != 'ALL' ? PosTheme.primary : PosTheme.border,
                        ),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: _paymentMode,
                          isExpanded: true,
                          isDense: true,
                          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 16),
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
                            if (v != null) setState(() => _paymentMode = v);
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
                        color: _itemFilter != 'ALL' ? PosTheme.amberSoft : PosTheme.bg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _itemFilter != 'ALL' ? PosTheme.amber : PosTheme.border,
                        ),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: _itemFilter,
                          isExpanded: true,
                          isDense: true,
                          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 16),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: PosTheme.ink,
                          ),
                          items: [
                            const DropdownMenuItem(value: 'ALL', child: Text('All Items')),
                            const DropdownMenuItem(value: 'THALI', child: Text('Thali/Combo')),
                            const DropdownMenuItem(value: 'SINGLE', child: Text('Single Items')),
                            for (final c in categories)
                              DropdownMenuItem(
                                value: c,
                                child: Text(c, overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _itemFilter = v);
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
                        '${countingBills.length} ${ _dateRange == 'TODAY' ? "TODAY BILLS" : "ACTIVE BILLS" }',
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
                    onPressed: () => _openItemsSoldSheet(soldList, totalSales),
                    icon: const Icon(Icons.bar_chart_rounded, size: 15),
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
                    active: _paymentMode == 'CASH',
                    onTap: () => setState(() => _paymentMode = _paymentMode == 'CASH' ? 'ALL' : 'CASH'),
                  ),
                  const SizedBox(width: 6),
                  _MiniFilterStat(
                    label: 'UPI',
                    value: formatInr(upiTotal),
                    active: _paymentMode == 'UPI',
                    onTap: () => setState(() => _paymentMode = _paymentMode == 'UPI' ? 'ALL' : 'UPI'),
                  ),
                  const SizedBox(width: 6),
                  _MiniFilterStat(
                    label: 'Card',
                    value: formatInr(cardTotal),
                    active: _paymentMode == 'CARD',
                    onTap: () => setState(() => _paymentMode = _paymentMode == 'CARD' ? 'ALL' : 'CARD'),
                  ),
                  const SizedBox(width: 6),
                  _MiniFilterStat(
                    label: 'Thali (${formatQtyClean(thaliQty)})',
                    value: formatInr(thaliAmount),
                    active: _itemFilter == 'THALI',
                    onTap: () => setState(() => _itemFilter = _itemFilter == 'THALI' ? 'ALL' : 'THALI'),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Clean Bills List
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(color: PosTheme.primary),
                  )
                : _error != null
                ? Center(child: Text(_error!))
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
                          fallbackStore: widget.session.store,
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
                                    _formatTime(inv.createdAt),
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
                                      icon: const Icon(Icons.more_vert_rounded, size: 19, color: PosTheme.muted),
                                      onSelected: (val) {
                                        if (val == 'PRINT') {
                                          ReceiptSheet.show(
                                            context,
                                            invoice: inv,
                                            fallbackStore: widget.session.store,
                                          );
                                        } else if (val == 'CONVERT') {
                                          _convertEstimate(inv);
                                        } else if (val == 'RETURN') {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) => ReturnExchangeScreen(
                                                posApi: widget.posApi,
                                                session: widget.session,
                                                initialInvoice: inv,
                                              ),
                                            ),
                                          ).then((_) {
                                            if (mounted) _load();
                                          });
                                        } else if (val == 'VOID') {
                                          _voidBill(inv);
                                        }
                                      },
                                      itemBuilder: (_) => [
                                        const PopupMenuItem(value: 'PRINT', child: Text('View / Print Bill')),
                                        if (isEstimate)
                                          const PopupMenuItem(value: 'CONVERT', child: Text('Convert to Tax Bill')),
                                        const PopupMenuItem(value: 'RETURN', child: Text('Return / Exchange')),
                                        if (widget.session.isManagerOrOwner)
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

    if (!widget.showAppBar) return body;
    return Scaffold(
      backgroundColor: PosTheme.bg,
      appBar: AppBar(
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        title: Text(
          _dateRange == 'TODAY' ? 'Today All Bills & Sales' : 'All Bills & Returns',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            onPressed: _load,
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: body,
    );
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
