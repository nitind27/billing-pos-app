import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/pos_form_sheet.dart';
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
  List<PosProduct> _catalog = [];
  bool _loading = true;
  String? _error;
  String _areaFilter = 'ALL';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _tables.isEmpty;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.posApi.fetchTables(widget.session),
        widget.posApi.fetchProducts(widget.session, limit: 150).then((r) => r.products),
      ]);
      if (!mounted) return;
      setState(() {
        _tables = results[0] as List<DiningTableModel>;
        _catalog = results[1] as List<PosProduct>;
      });
    } on PosApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to load floor plan.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openCreateTableSheet() async {
    final areaCtrl = TextEditingController(text: 'Main Hall');
    final nameCtrl = TextEditingController();
    final capCtrl = TextEditingController(text: '4');
    final ok = await PosFormSheet.show<bool>(
      context,
      title: 'Add Dining Table',
      bodyBuilder: (ctx, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: areaCtrl,
            decoration: const InputDecoration(labelText: 'Area / Section'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: nameCtrl,
            decoration: const InputDecoration(labelText: 'Table Name (e.g. T5) *'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: capCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Seating Capacity'),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save Table'),
            ),
          ),
        ],
      ),
    );
    if (ok != true || nameCtrl.text.trim().isEmpty) return;
    try {
      await widget.posApi.createTable(
        widget.session,
        areaName: areaCtrl.text.trim().isEmpty ? 'Main Hall' : areaCtrl.text.trim(),
        tableName: nameCtrl.text.trim(),
        capacity: int.tryParse(capCtrl.text.trim()) ?? 4,
      );
      _load();
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _openTableActionSheet(DiningTableModel table) async {
    final activeKot = table.activeKot;
    final selectedMap = <String, double>{};
    await PosFormSheet.show<void>(
      context,
      title: '${table.areaName} · Table ${table.tableName}',
      bodyBuilder: (ctx, setSheetState) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (activeKot != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: PosTheme.amberSoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: PosTheme.amber.withValues(alpha: 0.35)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Running ${activeKot.kotNo} · ${activeKot.status}',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                      ),
                      const SizedBox(height: 4),
                      ...activeKot.items.map(
                        (it) => Text(
                          '• ${formatQtyClean(it.qty)} × ${it.productName} (${formatInr(it.qty * it.unitPrice)})',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      const Divider(),
                      Text(
                        'Total: ${formatInr(activeKot.totalAmount)}',
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: PosTheme.emerald),
                        onPressed: () async {
                          try {
                            final inv = await widget.posApi.createInvoice(
                              widget.session,
                              {
                                'docType': 'TAX_INVOICE',
                                'orderType': 'DINE_IN',
                                'tableId': table.id,
                                'tableName': table.tableName,
                                'kotId': activeKot.id,
                                'kotNo': activeKot.kotNo,
                                'customerName': activeKot.customerName,
                                'paymentMode': 'CASH',
                                'items': activeKot.items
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
                          }
                        },
                        icon: const Icon(Icons.receipt_long_rounded, size: 18),
                        label: const Text('Settle Cash Bill'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              const Text(
                'Fire KOT Items to This Table',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 200,
                child: ListView.builder(
                  itemCount: _catalog.take(30).length,
                  itemBuilder: (_, i) {
                    final p = _catalog[i];
                    final qty = selectedMap[p.id] ?? 0;
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      subtitle: Text(formatInr(p.sellingPrice), style: const TextStyle(fontSize: 11)),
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
                            Text(qty.toInt().toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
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
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: selectedMap.isEmpty
                    ? null
                    : () async {
                        final prodById = {for (final p in _catalog) p.id: p};
                        final items = selectedMap.entries.map((e) {
                          final p = prodById[e.key]!;
                          return {
                            'productId': p.id,
                            'productName': p.name,
                            'unit': p.unit,
                            'qty': e.value,
                            'unitPrice': p.sellingPrice,
                            'gstRate': p.gstRate,
                            'station': 'MAIN_KITCHEN',
                          };
                        }).toList();
                        try {
                          await widget.posApi.fireKot(widget.session, {
                            'channel': 'DINE_IN',
                            'tableId': table.id,
                            'tableName': table.tableName,
                            'customerName': 'Table ${table.tableName}',
                            'items': items,
                          });
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          _load();
                        } on PosApiException catch (e) {
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(content: Text(e.message)),
                            );
                          }
                        }
                      },
                icon: const Icon(Icons.local_fire_department_rounded, size: 18),
                label: Text('Fire KOT (${selectedMap.length} items)'),
              ),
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
    final filtered = _areaFilter == 'ALL'
        ? _tables
        : _tables.where((t) => t.areaName == _areaFilter).toList();
    final runningCount = _tables.where((t) => t.status != 'VACANT').length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tables & Floor Plan'),
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        actions: [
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
                      final isBusy = t.status != 'VACANT';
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
                                  Text(
                                    t.tableName,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                      color: PosTheme.ink,
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: isBusy ? PosTheme.amber : PosTheme.emeraldSoft,
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Text(
                                      isBusy ? 'RUNNING' : 'VACANT',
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
                              if (t.activeKot != null)
                                Text(
                                  '${t.activeKot!.kotNo} · ${formatInr(t.activeKot!.totalAmount)}',
                                  style: const TextStyle(
                                    fontSize: 12,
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
              ),
            ),
    );
  }
}
