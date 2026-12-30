import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';
import '../widgets/pos_form_sheet.dart';

class PurchasesController extends GetxController {
  PurchasesController({required this.posApi, required this.session});

  final PosApi posApi;
  final UserSession session;

  List<PurchaseModel> purchases = [];
  bool loading = true;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  Future<void> load() async {
    loading = true;
    update();
    try {
      purchases = await posApi.fetchPurchases(session);
    } on PosApiException catch (e) {
      AppToast.error(e.message);
    } finally {
      loading = false;
      if (!isClosed) update();
    }
  }

  Future<void> openCreatePurchase(BuildContext context) async {
    final productsRes = await posApi.fetchProducts(session, limit: 150);
    if (isClosed) return;
    final products = productsRes.products;
    if (products.isEmpty) {
      AppToast.show(
        'Add at least one product in Stock before recording a purchase.',
      );
      return;
    }

    final supNameCtrl = TextEditingController();
    final supPhoneCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '10');
    final costCtrl =
        TextEditingController(text: products.first.costPrice.toStringAsFixed(0));
    final gstCtrl =
        TextEditingController(text: products.first.gstRate.toStringAsFixed(0));
    final selectedProduct = products.first.obs;
    final mode = 'CASH'.obs;

    if (!context.mounted) return;
    final ok = await PosFormSheet.show<bool>(
      context,
      title: 'Record Stock Purchase',
      subtitle: 'Auto-updates stock quantity, cost price & supplier ledger',
      icon: HugeIcons.strokeRoundedDeliveryTruck01,
      bodyBuilder: (ctx, _) => Obx(
        () => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: supNameCtrl,
              decoration: const InputDecoration(
                labelText: 'Supplier / Distributor Name *',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: supPhoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Supplier Phone (Optional)',
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<PosProduct>(
              initialValue: selectedProduct.value,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Select Product *'),
              items: products
                  .map(
                    (p) => DropdownMenuItem(
                      value: p,
                      child: Text(p.name, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  selectedProduct.value = v;
                  costCtrl.text = v.costPrice.toStringAsFixed(0);
                  gstCtrl.text = v.gstRate.toStringAsFixed(0);
                }
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: qtyCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Inward Qty *'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: costCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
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
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Input GST %'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: mode.value,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Payment Mode'),
                    items: const [
                      DropdownMenuItem(value: 'CASH', child: Text('Cash')),
                      DropdownMenuItem(value: 'UPI', child: Text('UPI')),
                      DropdownMenuItem(value: 'CREDIT', child: Text('Credit')),
                    ],
                    onChanged: (v) => mode.value = v ?? mode.value,
                  ),
                ),
              ],
            ),
          ],
        ),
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
              icon: const AppIcon(HugeIcons.strokeRoundedAddSquare, size: 18),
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

    final sp = selectedProduct.value;
    try {
      await posApi.createPurchase(session, {
        'supplierName': supName,
        'supplierPhone': supPhoneCtrl.text.trim(),
        'paymentMode': mode.value,
        'items': [
          {
            'productId': sp.id,
            'productName': sp.name,
            'barcode': sp.barcode,
            'unit': sp.unit,
            'qty': qty,
            'costPrice': cost,
            'gstRate': gst,
          },
        ],
      });
      load();
    } on PosApiException catch (e) {
      AppToast.error(e.message);
    }
  }
}

class PurchasesScreen extends StatelessWidget {
  const PurchasesScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<PurchasesController>(
      global: false,
      init: PurchasesController(posApi: posApi, session: session),
      builder: (c) {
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
            onPressed: () => c.openCreatePurchase(context),
            icon: const AppIcon(
              HugeIcons.strokeRoundedShoppingCartAdd01,
              size: 20,
            ),
            label: const Text('New Purchase'),
          ),
          body: c.loading
              ? const Center(
                  child: CircularProgressIndicator(color: PosTheme.primary),
                )
              : RefreshIndicator(
                  onRefresh: c.load,
                  child: c.purchases.isEmpty
                      ? const Center(
                          child: Text(
                            'No supplier purchase bills recorded yet.',
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: c.purchases.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final p = c.purchases[i];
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
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${p.purchaseNo} • ${p.supplierName}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        Text(
                                          '${p.itemCount} item(s) • ${p.paymentMode} • Tax ${formatInr(p.taxAmount)}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: PosTheme.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        formatInr(p.grandTotal),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      if (p.dueAmount > 0)
                                        Text(
                                          'Due ${formatInr(p.dueAmount)}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: PosTheme.danger,
                                          ),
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
      },
    );
  }
}
