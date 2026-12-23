import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/pos_form_sheet.dart';

class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> {
  List<PurchaseModel> _purchases = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await widget.posApi.fetchPurchases(widget.session);
      if (mounted) setState(() => _purchases = list);
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: PosTheme.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openCreatePurchase() async {
    final productsRes = await widget.posApi.fetchProducts(widget.session, limit: 150);
    if (!mounted) return;
    final products = productsRes.products;
    if (products.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one product in Stock before recording a purchase.')),
      );
      return;
    }

    final supNameCtrl = TextEditingController();
    final supPhoneCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '10');
    final costCtrl = TextEditingController(text: products.first.costPrice.toStringAsFixed(0));
    final gstCtrl = TextEditingController(text: products.first.gstRate.toStringAsFixed(0));
    var selectedProduct = products.first;
    var mode = 'CASH';

    final ok = await PosFormSheet.show<bool>(
      context,
      title: 'Record Stock Purchase',
      subtitle: 'Auto-updates stock quantity, cost price & supplier ledger',
      icon: Icons.local_shipping_rounded,
      bodyBuilder: (ctx, setS) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: supNameCtrl,
            decoration: const InputDecoration(labelText: 'Supplier / Distributor Name *'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: supPhoneCtrl,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Supplier Phone (Optional)'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<PosProduct>(
            initialValue: selectedProduct,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Select Product *'),
            items: products
                .map((p) => DropdownMenuItem(value: p, child: Text(p.name, overflow: TextOverflow.ellipsis)))
                .toList(),
            onChanged: (v) {
              if (v != null) {
                setS(() {
                  selectedProduct = v;
                  costCtrl.text = v.costPrice.toStringAsFixed(0);
                  gstCtrl.text = v.gstRate.toStringAsFixed(0);
                });
              }
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: qtyCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Inward Qty *'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: costCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Cost / Unit (₹)'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: gstCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Input GST %'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: mode,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Payment Mode'),
                  items: const [
                    DropdownMenuItem(value: 'CASH', child: Text('Cash')),
                    DropdownMenuItem(value: 'UPI', child: Text('UPI')),
                    DropdownMenuItem(value: 'CREDIT', child: Text('Credit')),
                  ],
                  onChanged: (v) => setS(() => mode = v ?? mode),
                ),
              ),
            ],
          ),
        ],
      ),
      footerBuilder: (ctx, _) => Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: PosTheme.primary),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.add_box_rounded, size: 18),
              label: const Text('Save & Add Stock'),
            ),
          ),
        ],
      ),
    );

    if (ok != true) return;
    final supName = supNameCtrl.text.trim();
    final qty = double.tryParse(qtyCtrl.text.trim()) ?? 0;
    final cost = double.tryParse(costCtrl.text.trim()) ?? 0;
    final gst = double.tryParse(gstCtrl.text.trim()) ?? 0;
    if (supName.isEmpty || qty <= 0) return;

    try {
      await widget.posApi.createPurchase(widget.session, {
        'supplierName': supName,
        'supplierPhone': supPhoneCtrl.text.trim(),
        'paymentMode': mode,
        'items': [
          {
            'productId': selectedProduct.id,
            'productName': selectedProduct.name,
            'barcode': selectedProduct.barcode,
            'unit': selectedProduct.unit,
            'qty': qty,
            'costPrice': cost,
            'gstRate': gst,
          },
        ],
      });
      _load();
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: PosTheme.danger),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PosTheme.bg,
      appBar: AppBar(
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        title: const Text('Purchases & Supplier Bills'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: PosTheme.primary,
        foregroundColor: Colors.white,
        onPressed: _openCreatePurchase,
        icon: const Icon(Icons.add_shopping_cart_rounded),
        label: const Text('New Purchase'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: PosTheme.primary))
          : RefreshIndicator(
              onRefresh: _load,
              child: _purchases.isEmpty
                  ? const Center(child: Text('No supplier purchase bills recorded yet.'))
                  : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: _purchases.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final p = _purchases[i];
                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: PosTheme.border),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${p.purchaseNo} • ${p.supplierName}',
                                      style: const TextStyle(fontWeight: FontWeight.bold),
                                    ),
                                    Text(
                                      '${p.itemCount} item(s) • ${p.paymentMode} • Tax ${formatInr(p.taxAmount)}',
                                      style: const TextStyle(fontSize: 12, color: PosTheme.muted),
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    formatInr(p.grandTotal),
                                    style: const TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                  if (p.dueAmount > 0)
                                    Text(
                                      'Due ${formatInr(p.dueAmount)}',
                                      style: const TextStyle(fontSize: 11, color: PosTheme.danger),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
    );
  }
}
