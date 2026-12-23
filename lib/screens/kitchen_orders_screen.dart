import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/pos_form_sheet.dart';
import 'receipt_sheet.dart';

class KitchenOrdersScreen extends StatefulWidget {
  const KitchenOrdersScreen({
    super.key,
    required this.posApi,
    required this.session,
    this.initialChannel = 'ALL',
  });

  final PosApi posApi;
  final UserSession session;
  final String initialChannel;

  @override
  State<KitchenOrdersScreen> createState() => _KitchenOrdersScreenState();
}

class _KitchenOrdersScreenState extends State<KitchenOrdersScreen> {
  List<KitchenOrderModel> _orders = [];
  List<PosProduct> _catalog = [];
  bool _loading = true;
  String? _error;
  late String _channelFilter;

  @override
  void initState() {
    super.initState();
    _channelFilter = widget.initialChannel;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _orders.isEmpty;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.posApi.fetchKots(widget.session),
        widget.posApi.fetchProducts(widget.session, limit: 150).then((r) => r.products),
      ]);
      if (!mounted) return;
      setState(() {
        _orders = results[0] as List<KitchenOrderModel>;
        _catalog = results[1] as List<PosProduct>;
      });
    } on PosApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to load kitchen queue.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openCreateOnlineOrderSheet() async {
    String channel = 'SWIGGY';
    final nameCtrl = TextEditingController(text: 'Online Customer');
    final phoneCtrl = TextEditingController();
    final selectedMap = <String, double>{};

    await PosFormSheet.show<void>(
      context,
      title: 'New Online / Delivery Order',
      bodyBuilder: (ctx, setSheetState) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 6,
                children: ['SWIGGY', 'ZOMATO', 'WHATSAPP', 'DIRECT', 'TAKEAWAY']
                    .map(
                      (c) => ChoiceChip(
                        label: Text(c, style: const TextStyle(fontSize: 11)),
                        selected: channel == c,
                        onSelected: (_) => setSheetState(() => channel = c),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Customer Name'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'Phone'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 190,
                child: ListView.builder(
                  itemCount: _catalog.take(30).length,
                  itemBuilder: (_, i) {
                    final p = _catalog[i];
                    final qty = selectedMap[p.id] ?? 0;
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(p.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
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
                            onPressed: () => setSheetState(() => selectedMap[p.id] = qty + 1),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: selectedMap.isEmpty
                    ? null
                    : () async {
                        final prodById = {for (final p in _catalog) p.id: p};
                        try {
                          await widget.posApi.fireKot(widget.session, {
                            'channel': channel,
                            'customerName': nameCtrl.text.trim(),
                            'customerPhone': phoneCtrl.text.trim(),
                            'items': selectedMap.entries.map((e) {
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
                            }).toList(),
                          });
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          _load();
                        } on PosApiException catch (e) {
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(e.message)));
                          }
                        }
                      },
                child: Text('Accept & Send to Kitchen (${selectedMap.length} items)'),
              ),
            ],
          );
      },
    );
  }

  Future<void> _setStatus(KitchenOrderModel order, String status) async {
    try {
      await widget.posApi.updateKotStatus(widget.session, id: order.id, status: status);
      _load();
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _convertToBill(KitchenOrderModel order) async {
    try {
      final inv = await widget.posApi.createInvoice(widget.session, {
        'docType': 'TAX_INVOICE',
        'orderType': order.channel,
        'kotId': order.id,
        'kotNo': order.kotNo,
        'tableId': order.tableId,
        'tableName': order.tableName,
        'customerName': order.customerName,
        'customerPhone': order.customerPhone,
        'paymentMode': 'CASH',
        'items': order.items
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
      });
      _load();
      if (mounted) {
        ReceiptSheet.show(
          context,
          invoice: inv,
          fallbackStore: widget.session.store,
        );
      }
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final feat = widget.session.store?.features ?? const CategoryFeaturesModel();
    if (!feat.enableKdsKitchen && !feat.enableOnlineOrders && !feat.enableTablesKot) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('KDS Kitchen & Online Orders'),
          backgroundColor: PosTheme.ink,
          foregroundColor: Colors.white,
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Kitchen & Online Orders module is disabled for this store by Super Admin.',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      );
    }

    final visible = _channelFilter == 'ALL'
        ? _orders
        : _orders.where((o) => o.channel == _channelFilter).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('KDS Kitchen & Online Orders'),
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.add_rounded), onPressed: _openCreateOnlineOrderSheet),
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
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: ['ALL', 'DINE_IN', 'SWIGGY', 'ZOMATO', 'TAKEAWAY', 'WHATSAPP']
                          .map((ch) => Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ChoiceChip(
                                  label: Text(ch, style: const TextStyle(fontSize: 11)),
                                  selected: _channelFilter == ch,
                                  onSelected: (_) => setState(() => _channelFilter = ch),
                                ),
                              ))
                          .toList(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (visible.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 48),
                      child: Center(
                        child: Text('No kitchen orders right now.', style: TextStyle(color: PosTheme.muted)),
                      ),
                    )
                  else
                    ...visible.map((o) {
                      final isReady = o.status == 'READY';
                      final isDone = o.status == 'SERVED' || o.status == 'CANCELLED';
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isReady ? PosTheme.emerald : PosTheme.border,
                            width: isReady ? 1.5 : 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '${o.kotNo} · ${o.channel}${o.tableName != null ? " (${o.tableName})" : ""}',
                                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: isReady
                                        ? PosTheme.emeraldSoft
                                        : isDone
                                        ? PosTheme.bg
                                        : PosTheme.amberSoft,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    o.status,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: isReady
                                          ? PosTheme.emerald
                                          : isDone
                                          ? PosTheme.muted
                                          : PosTheme.amber,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${o.customerName} · ${formatInr(o.totalAmount)}',
                              style: const TextStyle(fontSize: 12, color: PosTheme.muted),
                            ),
                            const Divider(height: 14),
                            ...o.items.map(
                              (it) => Text(
                                '• ${formatQtyClean(it.qty)} × ${it.productName}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ),
                            if (!isDone) ...[
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  if (o.status == 'PREPARING')
                                    Expanded(
                                      child: OutlinedButton(
                                        onPressed: () => _setStatus(o, 'READY'),
                                        child: const Text('Mark Ready'),
                                      ),
                                    ),
                                  if (o.status == 'PREPARING') const SizedBox(width: 8),
                                  Expanded(
                                    child: FilledButton(
                                      style: FilledButton.styleFrom(backgroundColor: PosTheme.emerald),
                                      onPressed: () => _convertToBill(o),
                                      child: const Text('Convert to Bill'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
    );
  }
}
