import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/customer_models.dart';
import '../models/pos_models.dart';
import '../services/customer_api.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';
import '../widgets/pos_form_sheet.dart';
import '../widgets/product_thumbnail.dart';

class CustomerStoreCatalogController extends GetxController {
  CustomerStoreCatalogController({
    required this.customerApi,
    required this.session,
    required this.storeCard,
    required this.onOrderPlaced,
  }) : store = storeCard;

  final CustomerApi customerApi;
  final CustomerSession session;
  final PublicStoreCard storeCard;
  final VoidCallback onOrderPlaced;

  PublicStoreCard store;
  List<PosProduct> products = [];
  List<String> categories = [];
  List<String> tables = [];
  String selectedCat = 'ALL';
  String search = '';
  bool loading = true;
  bool submitting = false;
  String? error;

  final Map<String, ({PosProduct product, double qty})> cart = {};

  @override
  void onInit() {
    super.onInit();
    load();
  }

  double get cartTotal => cart.values
      .fold(0, (sum, line) => sum + line.product.sellingPrice * line.qty);

  int get cartItemCount => cart.length;

  void setCategory(String cat) {
    selectedCat = cat;
    update();
    load();
  }

  void setSearch(String value) {
    search = value;
    load();
  }

  Future<void> load() async {
    loading = true;
    error = null;
    update();
    try {
      final res = await customerApi.fetchStoreCatalog(
        session,
        store.id,
        q: search,
        category: selectedCat,
      );
      if (isClosed) return;
      store = res.store;
      products = res.products;
      categories = res.categories;
      tables = res.tables;
    } on PosApiException catch (e) {
      if (!isClosed) error = e.message;
    } catch (_) {
      if (!isClosed) error = 'Failed to load store menu.';
    } finally {
      if (!isClosed) {
        loading = false;
        update();
      }
    }
  }

  void updateQty(PosProduct p, double delta) {
    final current = cart[p.id];
    final step = p.allowDecimalQty ? 0.5 : 1.0;
    final nextQty = (current?.qty ?? 0) + (delta > 0 ? step : -step);
    if (nextQty <= 0.001) {
      cart.remove(p.id);
    } else {
      cart[p.id] = (
        product: p,
        qty: double.parse(nextQty.toStringAsFixed(2)),
      );
    }
    update();
  }

  Future<void> openCheckoutSheet(BuildContext context) async {
    if (cart.isEmpty) return;
    final orderType = (store.features.enableTablesKot ? 'DINE_IN' : 'DELIVERY').obs;
    final selectedTable = RxnString(tables.isNotEmpty ? tables.first : null);
    final addrCtrl = TextEditingController(
      text: session.customer.address ?? '',
    );
    final notesCtrl = TextEditingController();

    final confirmed = await PosFormSheet.show<bool>(
      context,
      title: 'Confirm Order • ${store.name}',
      bodyBuilder: (ctx, _) => Obx(() {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 6,
              children: [
                if (store.features.enableTablesKot)
                  ('DINE_IN', 'Table / On-Site'),
                ('TAKEAWAY', 'Self Pickup'),
                ('DELIVERY', 'Home Delivery'),
                ('ONLINE', 'Booking / Request'),
              ].map((entry) {
                return ChoiceChip(
                  label: Text(entry.$2, style: const TextStyle(fontSize: 11.5)),
                  selected: orderType.value == entry.$1,
                  onSelected: (_) => orderType.value = entry.$1,
                );
              }).toList(),
            ),
            if (orderType.value == 'DINE_IN' && tables.isNotEmpty) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: selectedTable.value,
                decoration: const InputDecoration(
                  labelText: 'Select Table / Room / Station',
                ),
                items: tables
                    .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                    .toList(),
                onChanged: (v) => selectedTable.value = v,
              ),
            ],
            if (orderType.value == 'DELIVERY') ...[
              const SizedBox(height: 10),
              TextField(
                controller: addrCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Delivery Address',
                  hintText: 'House / Shop no, landmark, city',
                ),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: notesCtrl,
              decoration: const InputDecoration(
                labelText: 'Order Instructions / Time Preference',
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: PosTheme.bg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '$cartItemCount item(s)',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    'Est. Total ${formatInr(cartTotal)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                      color: PosTheme.emerald,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: PosTheme.primary),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Send Order to Store'),
            ),
          ],
        );
      }),
    );

    if (confirmed != true) {
      addrCtrl.dispose();
      notesCtrl.dispose();
      return;
    }

    submitting = true;
    update();
    try {
      final order = await customerApi.placeOrder(
        session,
        storeId: store.id,
        orderType: orderType.value,
        deliveryAddress: addrCtrl.text,
        notes: notesCtrl.text,
        tableName: orderType.value == 'DINE_IN' ? selectedTable.value : null,
        items: cart.values
            .map((line) => {'productId': line.product.id, 'qty': line.qty})
            .toList(),
      );
      if (isClosed) return;
      cart.clear();
      update();
      onOrderPlaced();
      AppToast.success('Order ${order.kotNo} sent to ${store.name}!');
      if (context.mounted) {
        Navigator.pop(context);
      }
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.error(e.message);
      }
    } finally {
      addrCtrl.dispose();
      notesCtrl.dispose();
      if (!isClosed) {
        submitting = false;
        update();
      }
    }
  }
}

class CustomerStoreCatalogScreen extends StatelessWidget {
  const CustomerStoreCatalogScreen({
    super.key,
    required this.customerApi,
    required this.session,
    required this.storeCard,
    required this.onOrderPlaced,
  });

  final CustomerApi customerApi;
  final CustomerSession session;
  final PublicStoreCard storeCard;
  final VoidCallback onOrderPlaced;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<CustomerStoreCatalogController>(
      global: false,
      init: CustomerStoreCatalogController(
        customerApi: customerApi,
        session: session,
        storeCard: storeCard,
        onOrderPlaced: onOrderPlaced,
      ),
      builder: (c) => Scaffold(
        backgroundColor: PosTheme.bg,
        appBar: AppBar(
          backgroundColor: PosTheme.ink,
          foregroundColor: Colors.white,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                c.store.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                '${c.store.categoryLabel} • ${c.store.phone}',
                style: const TextStyle(fontSize: 11, color: Colors.white70),
              ),
            ],
          ),
        ),
        bottomNavigationBar: c.cart.isEmpty
            ? null
            : SafeArea(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(top: BorderSide(color: PosTheme.border)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${c.cartItemCount} item(s) in order',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: PosTheme.slate,
                              ),
                            ),
                            Text(
                              formatInr(c.cartTotal),
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                                color: PosTheme.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: PosTheme.primary,
                        ),
                        onPressed: c.submitting
                            ? null
                            : () => c.openCheckoutSheet(context),
                        icon: const AppIcon(
                          HugeIcons.strokeRoundedShoppingBag01,
                          size: 18,
                        ),
                        label: Text(
                          c.submitting ? 'Sending...' : 'Place Order',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Search menu items, products or services...',
                  prefixIcon: AppIcon(HugeIcons.strokeRoundedSearch01, size: 18),
                ),
                onChanged: c.setSearch,
              ),
            ),
            if (c.categories.isNotEmpty)
              SizedBox(
                height: 42,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: const Text(
                          'All',
                          style: TextStyle(fontSize: 11.5),
                        ),
                        selected: c.selectedCat == 'ALL',
                        onSelected: (_) => c.setCategory('ALL'),
                      ),
                    ),
                    ...c.categories.map(
                      (cat) => Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(
                            cat,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          selected: c.selectedCat == cat,
                          onSelected: (_) => c.setCategory(cat),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            Expanded(
              child: c.loading
                  ? const Center(child: CircularProgressIndicator())
                  : c.error != null
                  ? Center(child: Text(c.error!))
                  : c.products.isEmpty
                  ? const Center(
                      child: Text(
                        'No items listed in this store yet.',
                        style: TextStyle(color: PosTheme.muted),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(14),
                      itemCount: c.products.length,
                      itemBuilder: (_, idx) {
                        final p = c.products[idx];
                        final qtyInCart = c.cart[p.id]?.qty ?? 0;
                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Row(
                              children: [
                                ProductThumbnail(
                                  serverUrl: session.serverUrl,
                                  imageUrl: p.imageUrl,
                                  size: 54,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        p.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                      Text(
                                        '${p.category}${c.store.features.hasSizeColor && p.size != null && p.size!.isNotEmpty ? " • ${p.size}" : (p.packSize != null && p.packSize!.isNotEmpty ? " • ${p.packSize}" : "")}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: PosTheme.muted,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 2,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            '${formatInr(p.sellingPrice)} / ${p.unit}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w900,
                                              color: PosTheme.emerald,
                                              fontSize: 13,
                                            ),
                                          ),
                                          if (p.mrp > p.sellingPrice)
                                            Text(
                                              formatInr(p.mrp),
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: PosTheme.muted,
                                                decoration:
                                                    TextDecoration.lineThrough,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                if (qtyInCart <= 0)
                                  OutlinedButton(
                                    onPressed: () => c.updateQty(p, 1),
                                    child: const Text('ADD'),
                                  )
                                else
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const AppIcon(
                                          HugeIcons.strokeRoundedRemoveCircle,
                                          color: PosTheme.primary,
                                        ),
                                        onPressed: () => c.updateQty(p, -1),
                                      ),
                                      Text(
                                        p.allowDecimalQty
                                            ? qtyInCart.toStringAsFixed(1)
                                            : '${qtyInCart.toInt()}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                      IconButton(
                                        icon: const AppIcon(
                                          HugeIcons.strokeRoundedAddCircle,
                                          color: PosTheme.primary,
                                        ),
                                        onPressed: () => c.updateQty(p, 1),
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
          ],
        ),
      ),
    );
  }
}
