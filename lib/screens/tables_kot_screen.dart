import 'dart:async';

import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../services/realtime_socket_service.dart';
import '../theme/pos_theme.dart';
import '../widgets/pos_form_sheet.dart';
import '../widgets/product_thumbnail.dart';
import 'receipt_sheet.dart';

class TablesKotScreen extends StatefulWidget {
  const TablesKotScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  State<TablesKotScreen> createState() => _TablesKotScreenState();
}

class _TablesKotScreenState extends State<TablesKotScreen> {
  List<DiningTableModel> _tables = [];
  List<TableBillModel> _tableBills = [];
  List<PosProduct> _catalog = [];
  bool _loading = true;
  String? _error;
  int _viewTab = 0; // 0 = Floor Tables, 1 = Customers & Bills List
  String _areaFilter = 'ALL';
  String _tableFilter = 'ALL';
  String _customerQuery = '';
  String? _paidBanner;
  String? _newOrderNotice;
  final Set<String> _seenKotIds = {};
  bool _firstLoadDone = false;
  bool _settling = false;
  Timer? _liveTimer;
  StreamSubscription<StoreRealtimeEvent>? _realtimeSub;

  @override
  void initState() {
    super.initState();
    _load();
    _liveTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) => _load(silent: true),
    );
    _realtimeSub = widget.posApi.realtime.events.listen((ev) {
      if (ev.type == 'order' || ev.type == 'table' || ev.type == 'bill' || ev.type == 'sync') {
        _load(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _realtimeSub?.cancel();
    _liveTimer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = _tables.isEmpty;
        _error = null;
      });
    }
    try {
      final results = await Future.wait([
        widget.posApi.fetchTablesOverview(widget.session),
        if (!silent || _catalog.isEmpty)
          widget.posApi.fetchProducts(widget.session, limit: 250).then((r) => r.products)
        else
          Future.value(_catalog),
      ]);
      if (!mounted) return;
      final overview = results[0] as ({List<DiningTableModel> tables, List<TableBillModel> tableBills});
      final loadedTables = overview.tables;
      final loadedBills = overview.tableBills;
      final latestOrders = <String, KitchenOrderModel>{
        for (final t in loadedTables)
          for (final k in t.runningOrders) k.id: k,
      };
      if (_firstLoadDone) {
        final arrived = latestOrders.entries
            .where((e) => !_seenKotIds.contains(e.key))
            .map((e) => e.value)
            .toList();
        if (arrived.isNotEmpty) {
          final first = arrived.first;
          _newOrderNotice =
              'New Order: ${first.tableName ?? ""} · ${first.customerName} (${first.kotNo})';
        }
      }
      _seenKotIds
        ..clear()
        ..addAll(latestOrders.keys);
      _firstLoadDone = true;
      setState(() {
        _tables = loadedTables;
        _tableBills = loadedBills;
        _catalog = results[1] as List<PosProduct>;
      });
    } on PosApiException catch (e) {
      if (mounted && !silent) setState(() => _error = e.message);
    } catch (_) {
      if (mounted && !silent) setState(() => _error = 'Failed to load floor plan.');
    } finally {
      if (mounted && !silent) setState(() => _loading = false);
    }
  }

  Future<void> _openCreateTableSheet({DiningTableModel? editing}) async {
    final areaCtrl = TextEditingController(text: editing?.areaName ?? 'Main Hall');
    final nameCtrl = TextEditingController(text: editing?.tableName ?? '');
    final capCtrl = TextEditingController(text: (editing?.capacity ?? 4).toString());
    final ok = await PosFormSheet.show<bool>(
      context,
      title: editing == null ? 'Add Dining Table' : 'Manage Table ${editing.tableName}',
      bodyBuilder: (ctx, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: areaCtrl,
            decoration: const InputDecoration(labelText: 'Area / Section (Main Hall, AC, Garden)'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: nameCtrl,
            decoration: const InputDecoration(labelText: 'Table Name / Number (e.g. T5) *'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: capCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Seating Capacity (Seats)'),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              if (editing != null)
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: PosTheme.danger),
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      try {
                        await widget.posApi.deleteTable(widget.session, editing.id);
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx, false);
                        _load();
                      } on PosApiException catch (e) {
                        messenger.showSnackBar(SnackBar(content: Text(e.message)));
                      }
                    },
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('Delete'),
                  ),
                ),
              if (editing != null) const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(editing == null ? 'Save Table' : 'Update Table'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    if (ok != true || nameCtrl.text.trim().isEmpty) return;
    try {
      if (editing != null) {
        await widget.posApi.updateTable(
          widget.session,
          tableId: editing.id,
          areaName: areaCtrl.text.trim().isEmpty ? 'Main Hall' : areaCtrl.text.trim(),
          tableName: nameCtrl.text.trim(),
          capacity: int.tryParse(capCtrl.text.trim()) ?? 4,
        );
      } else {
        await widget.posApi.createTable(
          widget.session,
          areaName: areaCtrl.text.trim().isEmpty ? 'Main Hall' : areaCtrl.text.trim(),
          tableName: nameCtrl.text.trim(),
          capacity: int.tryParse(capCtrl.text.trim()) ?? 4,
        );
      }
      _load();
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _openTableActionSheet(
    DiningTableModel table, {
    String? initialKotId,
  }) async {
    final runningKots = table.runningOrders;
    String? activeKotId = initialKotId ?? (runningKots.isNotEmpty ? runningKots.first.id : null);
    int bookingStep = runningKots.isNotEmpty ? 2 : 1;
    final seatLabelCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final guestCtrl = TextEditingController(text: '2');
    final noteCtrl = TextEditingController();
    final customSabjiCtrl = TextEditingController();
    final searchCtrl = TextEditingController();
    final thaliPickedSabjis = <String>[];
    String selectedCat = 'ALL';
    String station = 'MAIN_KITCHEN';
    String payMode = 'CASH';
    bool busy = false;
    final selectedMap = <String, double>{};

    final prodById = {for (final p in _catalog) p.id: p};
    final cats = [
      'ALL',
      ...{
        for (final p in _catalog)
          if (p.category.trim().isNotEmpty) p.category.trim(),
      },
    ];

    await PosFormSheet.show<void>(
      context,
      title: '${table.areaName} · Table ${table.tableName}',
      subtitle: runningKots.isEmpty
          ? 'Vacant · Pick Menu / Fixed Thali to Fire KOT'
          : '${runningKots.length} Seat / Party Order(s) • Same table multi-guest',
      bodyBuilder: (ctx, setSheetState) {
        final liveTable = _tables.firstWhere(
          (x) => x.id == table.id,
          orElse: () => table,
        );
        final sheetRunningKots = liveTable.runningOrders;
        KitchenOrderModel? selectedKot;
        if (activeKotId != null) {
          for (final k in sheetRunningKots) {
            if (k.id == activeKotId) {
              selectedKot = k;
              break;
            }
          }
        }

        final q = searchCtrl.text.trim().toLowerCase();
        final filteredMenu = _catalog.where((p) {
          if (selectedCat != 'ALL' && p.category.trim() != selectedCat) {
            return false;
          }
          if (q.isEmpty) return true;
          return p.name.toLowerCase().contains(q) ||
              p.category.toLowerCase().contains(q) ||
              p.sku.toLowerCase().contains(q) ||
              (p.packSize ?? '').toLowerCase().contains(q);
        }).toList();
        final hasThaliSelected = selectedMap.keys.any((id) {
          final p = prodById[id];
          if (p == null) return false;
          return p.unit.toLowerCase() == 'thali' ||
              p.name.toLowerCase().contains('thali') ||
              p.category.toLowerCase().contains('thali');
        });
        final sabjiChoices = <String>{
          ..._catalog
              .where((p) =>
                  p.unit.toLowerCase() != 'thali' &&
                  (p.category.toLowerCase().contains('sabzi') ||
                      p.category.toLowerCase().contains('sabji') ||
                      p.category.toLowerCase().contains('dal')))
              .map((p) => p.name),
          'Paneer Butter Masala',
          'Mix Veg',
          'Dal Fry',
          'Aloo Matar',
          'Chole',
          'No Onion / Jain',
          'Extra Butter',
        }.take(12).toList();

        double draftSubtotal = 0;
        double draftGst = 0;
        for (final entry in selectedMap.entries) {
          final p = prodById[entry.key];
          if (p != null) {
            final line = p.sellingPrice * entry.value;
            draftSubtotal += line;
            draftGst += line * (p.gstRate / 100);
          }
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Multi-Seat Switcher (Allows multiple groups on same table number)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ...sheetRunningKots.asMap().entries.map((e) {
                    final kot = e.value;
                    final isSel = activeKotId == kot.id;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        selected: isSel,
                        selectedColor: PosTheme.amber,
                        label: Text(
                          '${kot.customerName} (${formatInr(kot.totalAmount)})',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: isSel ? Colors.white : PosTheme.ink,
                          ),
                        ),
                        onSelected: (_) => setSheetState(() {
                          activeKotId = kot.id;
                          bookingStep = 2;
                          selectedMap.clear();
                        }),
                      ),
                    );
                  }),
                  ChoiceChip(
                    selected: activeKotId == null,
                    selectedColor: PosTheme.emerald,
                    label: Text(
                      sheetRunningKots.isEmpty ? '+ Book Order' : '+ Share Same Table (New Guest)',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: activeKotId == null ? Colors.white : PosTheme.emerald,
                      ),
                    ),
                    onSelected: (_) => setSheetState(() {
                      activeKotId = null;
                      bookingStep = 1;
                      selectedMap.clear();
                    }),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Running Seat Summary + Status + Cash/UPI/Card Settle
            if (selectedKot != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: PosTheme.amberSoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: PosTheme.amber.withValues(alpha: 0.4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${selectedKot.customerName} · ${selectedKot.kotNo}',
                                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                              ),
                              if (selectedKot.notes?.isNotEmpty == true || selectedKot.createdBy?.isNotEmpty == true)
                                Text(
                                  [
                                    if (selectedKot.notes?.isNotEmpty == true) selectedKot.notes!,
                                    if (selectedKot.createdBy?.isNotEmpty == true) 'By ${selectedKot.createdBy!}',
                                  ].join(' · '),
                                  style: const TextStyle(fontSize: 11, color: PosTheme.slate, fontWeight: FontWeight.w600),
                                ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            selectedKot.status,
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ...selectedKot.items.map(
                      (it) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 1.5),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '• ${formatQtyClean(it.qty)} × ${it.productName} (${it.unit})',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            Text(
                              formatInr(it.qty * it.unitPrice),
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Divider(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Seat Running Total', style: TextStyle(fontWeight: FontWeight.w800)),
                        Text(
                          formatInr(selectedKot.totalAmount),
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: PosTheme.emerald),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      children: [
                        if (selectedKot.status == 'PREPARING')
                          ActionChip(
                            label: const Text('Mark READY', style: TextStyle(fontSize: 11)),
                            onPressed: busy
                                ? null
                                : () async {
                                    setSheetState(() => busy = true);
                                    try {
                                      await widget.posApi.updateKotStatus(
                                        widget.session,
                                        id: selectedKot!.id,
                                        status: 'READY',
                                      );
                                      if (!ctx.mounted) return;
                                      Navigator.pop(ctx);
                                      _load();
                                    } finally {
                                      if (ctx.mounted) setSheetState(() => busy = false);
                                    }
                                  },
                          ),
                        if (selectedKot.status != 'SERVED')
                          ActionChip(
                            label: const Text('Mark SERVED', style: TextStyle(fontSize: 11)),
                            onPressed: busy
                                ? null
                                : () async {
                                    setSheetState(() => busy = true);
                                    try {
                                      await widget.posApi.updateKotStatus(
                                        widget.session,
                                        id: selectedKot!.id,
                                        status: 'SERVED',
                                      );
                                      if (!ctx.mounted) return;
                                      Navigator.pop(ctx);
                                      _load();
                                    } finally {
                                      if (ctx.mounted) setSheetState(() => busy = false);
                                    }
                                  },
                          ),
                        if (widget.session.canBill)
                          ActionChip(
                            label: const Text(
                              'Cancel / Delete Order',
                              style: TextStyle(fontSize: 11, color: PosTheme.danger, fontWeight: FontWeight.w800),
                            ),
                            onPressed: busy
                                ? null
                                : () async {
                                    final confirm = await showDialog<bool>(
                                      context: ctx,
                                      builder: (dCtx) => AlertDialog(
                                        title: const Text('Delete / Cancel Order?'),
                                        content: Text(
                                          '${selectedKot!.customerName} (${selectedKot.kotNo}) order delete/cancel karein?',
                                        ),
                                        actions: [
                                          TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Nahi')),
                                          FilledButton(
                                            style: FilledButton.styleFrom(backgroundColor: PosTheme.danger),
                                            onPressed: () => Navigator.pop(dCtx, true),
                                            child: const Text('Delete Order'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (confirm != true) return;
                                    setSheetState(() => busy = true);
                                    try {
                                      await widget.posApi.deleteKot(widget.session, selectedKot!.id);
                                      if (!ctx.mounted) return;
                                      Navigator.pop(ctx);
                                      _load();
                                    } finally {
                                      if (ctx.mounted) setSheetState(() => busy = false);
                                    }
                                  },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            if (widget.session.canBill) ...[
              const SizedBox(height: 8),
              Row(
                children: ['CASH', 'UPI', 'CARD'].map((pm) {
                  final sel = payMode == pm;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: ChoiceChip(
                        label: Center(
                          child: Text(pm, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                        ),
                        selected: sel,
                        onSelected: (_) => setSheetState(() => payMode = pm),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 6),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: PosTheme.emerald),
                onPressed: busy
                    ? null
                    : () async {
                        setSheetState(() => busy = true);
                        try {
                          final inv = await widget.posApi.createInvoice(
                            widget.session,
                            {
                              'docType': 'TAX_INVOICE',
                              'orderType': 'DINE_IN',
                              'tableId': table.id,
                              'tableName': table.tableName,
                              'kotId': selectedKot!.id,
                              'kotNo': selectedKot.kotNo,
                              'customerName': selectedKot.customerName,
                              'paymentMode': payMode,
                              'cashPaid': payMode == 'CASH' ? selectedKot.totalAmount : 0,
                              'upiPaid': payMode == 'UPI' ? selectedKot.totalAmount : 0,
                              'cardPaid': payMode == 'CARD' ? selectedKot.totalAmount : 0,
                              'items': selectedKot.items
                                  .map((it) => {
                                        'productId': it.productId,
                                        'productName': it.productName,
                                        'unit': it.unit,
                                        'unitPrice': it.unitPrice,
                                        'gstRate': it.gstRate,
                                        'qty': it.qty,
                                        'discountPct': 0,
                                      })
                                  .toList(),
                            },
                          );
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          if (mounted) {
                            setState(() {
                              _paidBanner =
                                  'Payment Done ($payMode) · ${selectedKot!.customerName} -> Bill ${inv.invoiceNo}';
                            });
                          }
                          _load();
                          if (mounted) {
                            ReceiptSheet.show(
                              context,
                              invoice: inv,
                              fallbackStore: widget.session.store,
                            );
                          }
                        } on PosApiException catch (e) {
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(content: Text(e.message)),
                            );
                          }
                        } finally {
                          if (ctx.mounted) setSheetState(() => busy = false);
                        }
                      },
                icon: const Icon(Icons.check_circle_rounded, size: 18),
                label: Text('Payment Done ($payMode · ${formatInr(selectedKot.totalAmount)})'),
              ),
              const SizedBox(height: 12),
            ] else
              const SizedBox(height: 10),
            ] else if (bookingStep == 1) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: PosTheme.emeraldSoft.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: PosTheme.emerald.withValues(alpha: 0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      sheetRunningKots.isEmpty
                          ? 'Step 1 of 2 · Guest & Seat Info'
                          : 'Step 1 of 2 · Same Table Par Naye Guests Add Karein',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: PosTheme.emerald),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: seatLabelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Customer Name * (e.g. Rahul, Family A)',
                        prefixIcon: Icon(Icons.person_outline, size: 18),
                        filled: true,
                        fillColor: Colors.white,
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'Contact No. (Optional)',
                              prefixIcon: Icon(Icons.phone_outlined, size: 18),
                              filled: true,
                              fillColor: Colors.white,
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: guestCtrl,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => setSheetState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Kitne Log',
                              filled: true,
                              fillColor: Colors.white,
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      children: [1, 2, 3, 4, 6, 8].map((g) {
                        final sel = (int.tryParse(guestCtrl.text.trim()) ?? 2) == g;
                        return ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: Text('$g Log', style: const TextStyle(fontSize: 11)),
                          selected: sel,
                          onSelected: (_) => setSheetState(() => guestCtrl.text = '$g'),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: PosTheme.ink),
                      onPressed: () => setSheetState(() => bookingStep = 2),
                      icon: const Icon(Icons.restaurant_menu_rounded, size: 18),
                      label: const Text('Step 2: Pick Menu & Thali Items →'),
                    ),
                  ],
                ),
              ),
            ],

            if (selectedKot != null || bookingStep == 2) ...[
              if (selectedKot == null)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: PosTheme.bg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${seatLabelCtrl.text.trim().isEmpty ? "Guest" : seatLabelCtrl.text.trim()}${phoneCtrl.text.trim().isNotEmpty ? " · 📞 ${phoneCtrl.text.trim()}" : ""} · ${guestCtrl.text.trim().isEmpty ? "2" : guestCtrl.text.trim()} Log',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => setSheetState(() => bookingStep = 1),
                        child: const Text('Edit Guest Info', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                ),
              Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  selectedKot != null
                      ? 'Add More Items to ${selectedKot.customerName}'
                      : 'Select Menu / Fixed Thali Items',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
                DropdownButton<String>(
                  value: station,
                  underline: const SizedBox.shrink(),
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: PosTheme.ink),
                  items: const [
                    DropdownMenuItem(value: 'MAIN_KITCHEN', child: Text('Main Kitchen')),
                    DropdownMenuItem(value: 'TANDOOR', child: Text('Tandoor')),
                    DropdownMenuItem(value: 'BAR', child: Text('Beverage / Bar')),
                    DropdownMenuItem(value: 'BAKERY', child: Text('Bakery')),
                  ],
                  onChanged: (v) {
                    if (v != null) setSheetState(() => station = v);
                  },
                ),
              ],
            ),
            const SizedBox(height: 6),
            TextField(
              controller: searchCtrl,
              onChanged: (_) => setSheetState(() {}),
              decoration: const InputDecoration(
                hintText: 'Search dish, Thali, shortcode...',
                prefixIcon: Icon(Icons.search_rounded, size: 18),
                isDense: true,
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 34,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: cats.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (_, idx) {
                  final c = cats[idx];
                  return ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(c, style: const TextStyle(fontSize: 11)),
                    selected: selectedCat == c,
                    onSelected: (_) => setSheetState(() => selectedCat = c),
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 185,
              child: ListView.builder(
                itemCount: filteredMenu.length,
                itemBuilder: (_, i) {
                  final p = filteredMenu[i];
                  final qty = selectedMap[p.id] ?? 0;
                  final subTag = p.packSize?.isNotEmpty == true
                      ? ' · ${p.packSize}'
                      : '';
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: ProductThumbnail(
                      serverUrl: widget.session.serverUrl,
                      imageUrl: p.imageUrl,
                      size: 42,
                      borderRadius: 8,
                    ),
                    title: Text(
                      p.name,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    subtitle: Text(
                      '${formatInr(p.sellingPrice)} / ${p.unit}$subTag',
                      style: const TextStyle(fontSize: 11, color: PosTheme.muted),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (qty > 0)
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline, size: 20),
                            onPressed: () => setSheetState(() {
                              if (qty <= 1) {
                                selectedMap.remove(p.id);
                              } else {
                                selectedMap[p.id] = qty - 1;
                              }
                            }),
                          ),
                        if (qty > 0)
                          Text(
                            formatQtyClean(qty),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        IconButton(
                          icon: const Icon(Icons.add_circle_outline, size: 20, color: PosTheme.primary),
                          onPressed: () => setSheetState(() {
                            selectedMap[p.id] = qty + 1;
                          }),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            if (selectedKot == null) ...[
              if (hasThaliSelected) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: PosTheme.amberSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Thali me kaunsi Sabji / Choice deni hai (Jitni chahiye tap karein):',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: sabjiChoices.map((s) {
                          final picked = thaliPickedSabjis.contains(s);
                          return FilterChip(
                            visualDensity: VisualDensity.compact,
                            selected: picked,
                            label: Text(s, style: const TextStyle(fontSize: 10.5)),
                            onSelected: (v) => setSheetState(() {
                              if (v) {
                                thaliPickedSabjis.add(s);
                              } else {
                                thaliPickedSabjis.remove(s);
                              }
                              noteCtrl.text = 'Thali: ${thaliPickedSabjis.join(" + ")}';
                            }),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: customSabjiCtrl,
                              decoration: const InputDecoration(
                                hintText: 'Aur sabji likhein (e.g. Bhindi Masala)',
                                isDense: true,
                                fillColor: Colors.white,
                                filled: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          FilledButton.tonal(
                            onPressed: () {
                              final t = customSabjiCtrl.text.trim();
                              if (t.isEmpty) return;
                              setSheetState(() {
                                thaliPickedSabjis.add(t);
                                noteCtrl.text = 'Thali: ${thaliPickedSabjis.join(" + ")}';
                                customSabjiCtrl.clear();
                              });
                            },
                            child: const Text('+ Add'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 6),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Kitchen Note / Thali Sabji Details',
                  isDense: true,
                ),
              ),
            ],
            if (selectedMap.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: PosTheme.emeraldSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Auto Calc (${selectedMap.length} item${selectedMap.length > 1 ? "s" : ""} + GST ~${formatInr(draftGst)})',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: PosTheme.emerald),
                    ),
                    Text(
                      formatInr(draftSubtotal),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: PosTheme.emerald),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: selectedMap.isEmpty || busy
                  ? null
                  : () async {
                      setSheetState(() => busy = true);
                      final items = selectedMap.entries.map((e) {
                        final p = prodById[e.key]!;
                        return {
                          'productId': p.id,
                          'productName': p.name,
                          'unit': p.unit,
                          'qty': e.value,
                          'unitPrice': p.sellingPrice,
                          'gstRate': p.gstRate,
                          'station': station,
                        };
                      }).toList();
                      try {
                        if (selectedKot != null) {
                          await widget.posApi.appendKotItems(
                            widget.session,
                            kotId: selectedKot.id,
                            appendItems: items,
                          );
                        } else {
                          final seatTxt = seatLabelCtrl.text.trim();
                          final cust = seatTxt.isNotEmpty
                              ? seatTxt
                              : '${table.tableName} · Seat ${String.fromCharCode(65 + sheetRunningKots.length.clamp(0, 25))}';
                          await widget.posApi.fireKot(widget.session, {
                            'orderType': 'DINE_IN',
                            'channel': 'COUNTER',
                            'station': station,
                            'tableId': table.id,
                            'tableName': table.tableName,
                            'customerName': cust,
                            if (phoneCtrl.text.trim().isNotEmpty)
                              'customerPhone': phoneCtrl.text.trim(),
                            'guestCount': int.tryParse(guestCtrl.text.trim()) ?? 2,
                            if (noteCtrl.text.trim().isNotEmpty) 'notes': noteCtrl.text.trim(),
                            'items': items,
                          });
                        }
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        _load();
                      } on PosApiException catch (e) {
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(content: Text(e.message)),
                          );
                        }
                      } finally {
                        if (ctx.mounted) setSheetState(() => busy = false);
                      }
                    },
              icon: const Icon(Icons.local_fire_department_rounded, size: 18),
              label: Text(
                selectedKot != null
                    ? 'Add to ${selectedKot.customerName} KOT (${formatInr(draftSubtotal)})'
                    : 'Fire Order to Kitchen (${formatInr(draftSubtotal)})',
              ),
            ),
            ],
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final feat = widget.session.store?.features ?? const CategoryFeaturesModel();
    if (!feat.enableTablesKot) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Tables & Floor Plan'),
          backgroundColor: PosTheme.ink,
          foregroundColor: Colors.white,
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Tables & KOT module is disabled for this store by Super Admin.',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      );
    }

    final areas = {'ALL', ..._tables.map((t) => t.areaName)}.toList();
    int naturalTableCmp(String a, String b) {
      final na = int.tryParse(a.replaceAll(RegExp(r'[^0-9]'), ''));
      final nb = int.tryParse(b.replaceAll(RegExp(r'[^0-9]'), ''));
      final pa = a.replaceAll(RegExp(r'[0-9]'), '').toLowerCase();
      final pb = b.replaceAll(RegExp(r'[0-9]'), '').toLowerCase();
      if (pa == pb && na != null && nb != null) return na.compareTo(nb);
      return a.toLowerCase().compareTo(b.toLowerCase());
    }
    final filtered = (_areaFilter == 'ALL'
        ? List<DiningTableModel>.from(_tables)
        : _tables.where((t) => t.areaName == _areaFilter).toList())
      ..sort((a, b) => naturalTableCmp(a.tableName, b.tableName));
    final runningCount = _tables.where((t) => t.status != 'VACANT').length;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.session.isWaiter
              ? 'Waiter · Book Table Order'
              : 'Tables & Counter Payments',
        ),
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        actions: [
          if (widget.session.canBill)
            IconButton(icon: const Icon(Icons.add_rounded), onPressed: _openCreateTableSheet),
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _load),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  if (_newOrderNotice != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: PosTheme.ink,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.notifications_active_rounded, color: PosTheme.primaryBright, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _newOrderNotice!,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12),
                            ),
                          ),
                          InkWell(
                            onTap: () => setState(() => _newOrderNotice = null),
                            child: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
                          ),
                        ],
                      ),
                    ),
                  if (_paidBanner != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: PosTheme.emeraldSoft,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: PosTheme.emerald),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.check_circle_rounded, color: PosTheme.emerald, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _paidBanner!,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                                color: PosTheme.emerald,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (widget.session.canBill && runningCount > 0) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: PosTheme.emerald.withValues(alpha: 0.4)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Counter Payment Done (Search Customer Name)',
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            onChanged: (v) => setState(() => _customerQuery = v),
                            decoration: const InputDecoration(
                              hintText: 'Customer naam ya table search karein (e.g. Rahul)...',
                              prefixIcon: Icon(Icons.search_rounded, size: 18),
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...() {
                            final q = _customerQuery.trim().toLowerCase();
                            final pending = <({DiningTableModel table, KitchenOrderModel kot})>[
                              for (final t in _tables)
                                for (final k in t.runningOrders)
                                  if (q.isEmpty ||
                                      k.customerName.toLowerCase().contains(q) ||
                                      (k.customerPhone ?? '').toLowerCase().contains(q) ||
                                      t.tableName.toLowerCase().contains(q) ||
                                      k.kotNo.toLowerCase().contains(q))
                                    (table: t, kot: k),
                            ];
                            return pending.map((pair) {
                              final t = pair.table;
                              final k = pair.kot;
                              return Container(
                                margin: const EdgeInsets.only(top: 6),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: PosTheme.amberSoft,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${k.customerName} · ${t.tableName} (${k.kotNo})',
                                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5),
                                          ),
                                        ),
                                        Text(
                                          formatInr(k.totalAmount),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 13,
                                            color: PosTheme.emerald,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: ['CASH', 'UPI', 'CARD'].map((pm) {
                                        return Expanded(
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 2),
                                            child: FilledButton(
                                              style: FilledButton.styleFrom(
                                                backgroundColor: pm == 'UPI'
                                                    ? const Color(0xFF4F46E5)
                                                    : pm == 'CASH'
                                                    ? PosTheme.emerald
                                                    : PosTheme.ink,
                                                padding: const EdgeInsets.symmetric(vertical: 6),
                                                minimumSize: Size.zero,
                                              ),
                                              onPressed: _settling
                                                  ? null
                                                  : () async {
                                                      final messenger = ScaffoldMessenger.of(context);
                                                      setState(() => _settling = true);
                                                      try {
                                                        final inv = await widget.posApi.createInvoice(
                                                          widget.session,
                                                          {
                                                            'docType': 'TAX_INVOICE',
                                                            'orderType': 'DINE_IN',
                                                            'tableId': t.id,
                                                            'tableName': t.tableName,
                                                            'kotId': k.id,
                                                            'kotNo': k.kotNo,
                                                            'customerName': k.customerName,
                                                            'paymentMode': pm,
                                                            'cashPaid': pm == 'CASH' ? k.totalAmount : 0,
                                                            'upiPaid': pm == 'UPI' ? k.totalAmount : 0,
                                                            'cardPaid': pm == 'CARD' ? k.totalAmount : 0,
                                                            'items': k.items
                                                                .map((it) => {
                                                                      'productId': it.productId,
                                                                      'productName': it.productName,
                                                                      'unit': it.unit,
                                                                      'unitPrice': it.unitPrice,
                                                                      'gstRate': it.gstRate,
                                                                      'qty': it.qty,
                                                                      'discountPct': 0,
                                                                    })
                                                                .toList(),
                                                          },
                                                        );
                                                        if (!mounted) return;
                                                        setState(() {
                                                          _paidBanner =
                                                              'Payment Done ($pm) · ${k.customerName} -> Bill ${inv.invoiceNo}';
                                                        });
                                                        _load();
                                                        if (!context.mounted) return;
                                                        ReceiptSheet.show(
                                                          context,
                                                          invoice: inv,
                                                          fallbackStore: widget.session.store,
                                                        );
                                                      } on PosApiException catch (e) {
                                                        messenger.showSnackBar(
                                                          SnackBar(content: Text(e.message)),
                                                        );
                                                      } finally {
                                                        if (mounted) setState(() => _settling = false);
                                                      }
                                                    },
                                              child: Text(
                                                '$pm Done',
                                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                                              ),
                                            ),
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ],
                                ),
                              );
                            }).toList();
                          }(),
                        ],
                      ),
                    ),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: Center(
                            child: Text(
                              'Floor Tables (${_tables.length})',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: _viewTab == 0 ? Colors.white : PosTheme.ink,
                              ),
                            ),
                          ),
                          selected: _viewTab == 0,
                          selectedColor: PosTheme.ink,
                          onSelected: (_) => setState(() => _viewTab = 0),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: Center(
                            child: Text(
                              'Customers & Bills (${_tables.fold<int>(0, (s, t) => s + t.runningOrders.length) + _tableBills.length})',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: _viewTab == 1 ? Colors.white : PosTheme.ink,
                              ),
                            ),
                          ),
                          selected: _viewTab == 1,
                          selectedColor: PosTheme.emerald,
                          onSelected: (_) => setState(() => _viewTab = 1),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_viewTab == 1) ...[
                    TextField(
                      onChanged: (v) => setState(() => _customerQuery = v),
                      decoration: const InputDecoration(
                        hintText: 'Customer name, mobile, table no (T1) ya bill no search...',
                        prefixIcon: Icon(Icons.search_rounded, size: 18),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: ['ALL', ..._tables.map((t) => t.tableName)].map((tn) {
                          final active = _tableFilter == tn;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(tn == 'ALL' ? 'All Tables' : tn, style: const TextStyle(fontSize: 11)),
                              selected: active,
                              onSelected: (_) => setState(() => _tableFilter = tn),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    ...() {
                      final q = _customerQuery.trim().toLowerCase();
                      final activeRows = <({DiningTableModel table, KitchenOrderModel kot})>[
                        for (final t in _tables)
                          if (_tableFilter == 'ALL' || t.tableName == _tableFilter)
                            for (final k in t.runningOrders)
                              if (q.isEmpty ||
                                  k.customerName.toLowerCase().contains(q) ||
                                  (k.customerPhone ?? '').toLowerCase().contains(q) ||
                                  t.tableName.toLowerCase().contains(q) ||
                                  k.kotNo.toLowerCase().contains(q))
                                (table: t, kot: k),
                      ];
                      final paidRows = _tableBills.where((b) {
                        if (_tableFilter != 'ALL' &&
                            (b.tableName ?? '').trim().toLowerCase() != _tableFilter.trim().toLowerCase()) {
                          return false;
                        }
                        if (q.isEmpty) return true;
                        return b.customerName.toLowerCase().contains(q) ||
                            (b.customerPhone ?? '').toLowerCase().contains(q) ||
                            (b.tableName ?? '').toLowerCase().contains(q) ||
                            b.invoiceNo.toLowerCase().contains(q);
                      }).toList();

                      return [
                        Text(
                          'UNPAID CUSTOMERS ON TABLES (${activeRows.length})',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: PosTheme.amber),
                        ),
                        const SizedBox(height: 6),
                        if (activeRows.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text('Koi unpaid table customer nahi mila.', style: TextStyle(fontSize: 12, color: PosTheme.muted)),
                          )
                        else
                          ...activeRows.map((pair) {
                            final t = pair.table;
                            final k = pair.kot;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: PosTheme.amber, width: 1.2),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: PosTheme.ink,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          t.tableName,
                                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${k.customerName}${k.customerPhone?.isNotEmpty == true ? " · 📞 ${k.customerPhone!}" : ""}',
                                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                                        ),
                                      ),
                                      Text(
                                        formatInr(k.totalAmount),
                                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: PosTheme.emerald),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${k.kotNo} · ${k.status} · ${k.items.map((it) => "${formatQtyClean(it.qty)}× ${it.productName}").join(", ")}',
                                    style: const TextStyle(fontSize: 11.5, color: PosTheme.slate),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      OutlinedButton(
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                          minimumSize: Size.zero,
                                        ),
                                        onPressed: () => _openTableActionSheet(t, initialKotId: k.id),
                                        child: const Text('Add / Manage', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                                      ),
                                      if (widget.session.canBill) ...[
                                        const SizedBox(width: 6),
                                        ...['CASH', 'UPI', 'CARD'].map((pm) => Expanded(
                                              child: Padding(
                                                padding: const EdgeInsets.symmetric(horizontal: 2),
                                                child: FilledButton(
                                                  style: FilledButton.styleFrom(
                                                    backgroundColor: pm == 'UPI'
                                                        ? const Color(0xFF4F46E5)
                                                        : pm == 'CASH'
                                                        ? PosTheme.emerald
                                                        : PosTheme.ink,
                                                    padding: const EdgeInsets.symmetric(vertical: 6),
                                                    minimumSize: Size.zero,
                                                  ),
                                                  onPressed: _settling
                                                      ? null
                                                      : () async {
                                                          final messenger = ScaffoldMessenger.of(context);
                                                          setState(() => _settling = true);
                                                          try {
                                                            final inv = await widget.posApi.createInvoice(
                                                              widget.session,
                                                              {
                                                                'docType': 'TAX_INVOICE',
                                                                'orderType': 'DINE_IN',
                                                                'tableId': t.id,
                                                                'tableName': t.tableName,
                                                                'kotId': k.id,
                                                                'kotNo': k.kotNo,
                                                                'customerName': k.customerName,
                                                                if (k.customerPhone != null) 'customerPhone': k.customerPhone,
                                                                'paymentMode': pm,
                                                                'cashPaid': pm == 'CASH' ? k.totalAmount : 0,
                                                                'upiPaid': pm == 'UPI' ? k.totalAmount : 0,
                                                                'cardPaid': pm == 'CARD' ? k.totalAmount : 0,
                                                                'items': k.items
                                                                    .map((it) => {
                                                                          'productId': it.productId,
                                                                          'productName': it.productName,
                                                                          'unit': it.unit,
                                                                          'unitPrice': it.unitPrice,
                                                                          'gstRate': it.gstRate,
                                                                          'qty': it.qty,
                                                                          'discountPct': 0,
                                                                        })
                                                                    .toList(),
                                                              },
                                                            );
                                                            if (!mounted) return;
                                                            setState(() {
                                                              _paidBanner =
                                                                  'Payment Done ($pm) · ${k.customerName} (${t.tableName}) -> Bill ${inv.invoiceNo}';
                                                            });
                                                            _load();
                                                            if (!context.mounted) return;
                                                            ReceiptSheet.show(
                                                              context,
                                                              invoice: inv,
                                                              fallbackStore: widget.session.store,
                                                            );
                                                          } on PosApiException catch (e) {
                                                            messenger.showSnackBar(SnackBar(content: Text(e.message)));
                                                          } finally {
                                                            if (mounted) setState(() => _settling = false);
                                                          }
                                                        },
                                                  child: Text(pm, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800)),
                                                ),
                                              ),
                                            )),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            );
                          }),
                        const SizedBox(height: 12),
                        Text(
                          'PAID BILLS BY TABLE & CUSTOMER (${paidRows.length})',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: PosTheme.emerald),
                        ),
                        const SizedBox(height: 6),
                        if (paidRows.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text('Abhi koi paid table bill nahi hai.', style: TextStyle(fontSize: 12, color: PosTheme.muted)),
                          )
                        else
                          ...paidRows.map((b) => Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: PosTheme.emerald.withValues(alpha: 0.4)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        if (b.tableName?.isNotEmpty == true)
                                          Container(
                                            margin: const EdgeInsets.only(right: 6),
                                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: PosTheme.emeraldSoft,
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              b.tableName!,
                                              style: const TextStyle(color: PosTheme.emerald, fontWeight: FontWeight.w900, fontSize: 11),
                                            ),
                                          ),
                                        Expanded(
                                          child: Text(
                                            '${b.customerName}${b.customerPhone?.isNotEmpty == true ? " · ${b.customerPhone!}" : ""}',
                                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                                          ),
                                        ),
                                        Text(
                                          '${formatInr(b.grandTotal)} (${b.paymentMode})',
                                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5, color: PosTheme.emerald),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      'Bill #${b.invoiceNo}${b.kotNo?.isNotEmpty == true ? " · ${b.kotNo!}" : ""}${b.itemSummary.isNotEmpty ? " · ${b.itemSummary}" : ""}',
                                      style: const TextStyle(fontSize: 11, color: PosTheme.slate),
                                    ),
                                  ],
                                ),
                              )),
                      ];
                    }(),
                  ] else ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_tables.length} Tables · $runningCount Running',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: areas.map((a) {
                        final active = _areaFilter == a;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(a == 'ALL' ? 'All Areas' : a),
                            selected: active,
                            onSelected: (_) => setState(() => _areaFilter = a),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 1.28,
                    ),
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final t = filtered[i];
                      final kots = t.runningOrders;
                      final isBusy = t.status != 'VACANT' || kots.isNotEmpty;
                      return InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => _openTableActionSheet(t),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isBusy ? PosTheme.amberSoft : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isBusy ? PosTheme.amber : PosTheme.border,
                              width: isBusy ? 1.6 : 1,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      t.tableName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w900,
                                        color: PosTheme.ink,
                                      ),
                                    ),
                                  ),
                                  if (widget.session.canBill)
                                    InkWell(
                                      onTap: () => _openCreateTableSheet(editing: t),
                                      child: const Padding(
                                        padding: EdgeInsets.only(right: 4),
                                        child: Icon(Icons.edit_outlined, size: 15, color: PosTheme.slate),
                                      ),
                                    ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: isBusy ? PosTheme.amber : PosTheme.emeraldSoft,
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Text(
                                      isBusy
                                          ? (kots.length > 1
                                              ? '${kots.length} SEATS'
                                              : 'RUNNING')
                                          : 'VACANT',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: isBusy ? Colors.white : PosTheme.emerald,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                '${t.areaName} · ${t.capacity} seats',
                                style: const TextStyle(fontSize: 11, color: PosTheme.muted),
                              ),
                              if (kots.isNotEmpty)
                                Text(
                                  kots.length > 1
                                      ? '${kots.map((k) => k.customerName).join(", ")} · ${formatInr(t.combinedRunningTotal)}'
                                      : '${kots.first.customerName} · ${formatInr(kots.first.totalAmount)}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: PosTheme.ink,
                                  ),
                                )
                              else
                                const Text(
                                  'Tap to punch KOT',
                                  style: TextStyle(fontSize: 11, color: PosTheme.primary),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  ],
                ],
              ),
            ),
    );
  }
}
