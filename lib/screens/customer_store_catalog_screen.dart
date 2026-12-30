import 'package:flutter/material.dart';

import '../models/customer_models.dart';
import '../models/pos_models.dart';
import '../services/customer_api.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/pos_form_sheet.dart';
import '../widgets/product_thumbnail.dart';

class CustomerStoreCatalogScreen extends StatefulWidget {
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
  State<CustomerStoreCatalogScreen> createState() =>
      _CustomerStoreCatalogScreenState();
}

class _CustomerStoreCatalogScreenState
    extends State<CustomerStoreCatalogScreen> {
  late PublicStoreCard _store;
  List<PosProduct> _products = [];
  List<String> _categories = [];
  List<String> _tables = [];
  String _selectedCat = 'ALL';
  String _search = '';
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  final Map<String, ({PosProduct product, double qty})> _cart = {};

  @override
  void initState() {
    super.initState();
    _store = widget.storeCard;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.customerApi.fetchStoreCatalog(
        widget.session,
        _store.id,
        q: _search,
        category: _selectedCat,
      );
      if (!mounted) return;
      setState(() {
        _store = res.store;
        _products = res.products;
        _categories = res.categories;
        _tables = res.tables;
      });
    } on PosApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to load store menu.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  double get _cartTotal => _cart.values
      .fold(0, (sum, line) => sum + line.product.sellingPrice * line.qty);

  int get _cartItemCount => _cart.length;

  void _updateQty(PosProduct p, double delta) {
    setState(() {
      final current = _cart[p.id];
      final step = p.allowDecimalQty ? 0.5 : 1.0;
      final nextQty =
          (current?.qty ?? 0) + (delta > 0 ? step : -step);
      if (nextQty <= 0.001) {
        _cart.remove(p.id);
      } else {
        _cart[p.id] = (product: p, qty: double.parse(nextQty.toStringAsFixed(2)));
      }
    });
  }

  Future<void> _openCheckoutSheet() async {
    if (_cart.isEmpty) return;
    String orderType = _store.features.enableTablesKot ? 'DINE_IN' : 'DELIVERY';
    String? selectedTable = _tables.isNotEmpty ? _tables.first : null;
    final addrCtrl = TextEditingController(
      text: widget.session.customer.address ?? '',
    );
    final notesCtrl = TextEditingController();

    final confirmed = await PosFormSheet.show<bool>(
      context,
      title: 'Confirm Order • ${_store.name}',
      bodyBuilder: (ctx, setSheetState) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 6,
              children: [
                if (_store.features.enableTablesKot)
                  ('DINE_IN', 'Table / On-Site'),
                ('TAKEAWAY', 'Self Pickup'),
                ('DELIVERY', 'Home Delivery'),
                ('ONLINE', 'Booking / Request'),
              ].map((entry) {
                return ChoiceChip(
                  label: Text(entry.$2, style: const TextStyle(fontSize: 11.5)),
                  selected: orderType == entry.$1,
                  onSelected: (_) => setSheetState(() => orderType = entry.$1),
                );
              }).toList(),
            ),
            if (orderType == 'DINE_IN' && _tables.isNotEmpty) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: selectedTable,
                decoration: const InputDecoration(
                  labelText: 'Select Table / Room / Station',
                ),
                items: _tables
                    .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                    .toList(),
                onChanged: (v) => setSheetState(() => selectedTable = v),
              ),
            ],
            if (orderType == 'DELIVERY') ...[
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
                    '$_cartItemCount item(s)',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    'Est. Total ${formatInr(_cartTotal)}',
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
      },
    );

    if (confirmed != true) return;
    setState(() => _submitting = true);
    try {
      final order = await widget.customerApi.placeOrder(
        widget.session,
        storeId: _store.id,
        orderType: orderType,
        deliveryAddress: addrCtrl.text,
        notes: notesCtrl.text,
        tableName: orderType == 'DINE_IN' ? selectedTable : null,
        items: _cart.values
            .map((line) => {'productId': line.product.id, 'qty': line.qty})
            .toList(),
      );
      if (!mounted) return;
      setState(() => _cart.clear());
      widget.onOrderPlaced();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Order ${order.kotNo} sent to ${_store.name}!'),
          backgroundColor: PosTheme.emerald,
        ),
      );
      Navigator.pop(context);
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: PosTheme.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PosTheme.bg,
      appBar: AppBar(
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _store.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
            ),
            Text(
              '${_store.categoryLabel} • ${_store.phone}',
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _cart.isEmpty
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
                            '$_cartItemCount item(s) in order',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: PosTheme.slate,
                            ),
                          ),
                          Text(
                            formatInr(_cartTotal),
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
                      onPressed: _submitting ? null : _openCheckoutSheet,
                      icon: const Icon(Icons.shopping_bag_rounded, size: 18),
                      label: Text(_submitting ? 'Sending...' : 'Place Order'),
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
                prefixIcon: Icon(Icons.search_rounded),
              ),
              onChanged: (v) {
                _search = v;
                _load();
              },
            ),
          ),
          if (_categories.isNotEmpty)
            SizedBox(
              height: 42,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: const Text('All', style: TextStyle(fontSize: 11.5)),
                      selected: _selectedCat == 'ALL',
                      onSelected: (_) {
                        setState(() => _selectedCat = 'ALL');
                        _load();
                      },
                    ),
                  ),
                  ..._categories.map(
                    (cat) => Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(cat, style: const TextStyle(fontSize: 11.5)),
                        selected: _selectedCat == cat,
                        onSelected: (_) {
                          setState(() => _selectedCat = cat);
                          _load();
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text(_error!))
                : _products.isEmpty
                ? const Center(
                    child: Text(
                      'No items listed in this store yet.',
                      style: TextStyle(color: PosTheme.muted),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(14),
                    itemCount: _products.length,
                    itemBuilder: (_, idx) {
                      final p = _products[idx];
                      final qtyInCart = _cart[p.id]?.qty ?? 0;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Row(
                            children: [
                              ProductThumbnail(
                                serverUrl: widget.session.serverUrl,
                                imageUrl: p.imageUrl,
                                size: 54,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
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
                                      '${p.category}${_store.features.hasSizeColor && p.size != null && p.size!.isNotEmpty ? " • ${p.size}" : (p.packSize != null && p.packSize!.isNotEmpty ? " • ${p.packSize}" : "")}',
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
                                  onPressed: () => _updateQty(p, 1),
                                  child: const Text('ADD'),
                                )
                              else
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(
                                        Icons.remove_circle_outline,
                                        color: PosTheme.primary,
                                      ),
                                      onPressed: () => _updateQty(p, -1),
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
                                      icon: const Icon(
                                        Icons.add_circle_outline,
                                        color: PosTheme.primary,
                                      ),
                                      onPressed: () => _updateQty(p, 1),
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
    );
  }
}
