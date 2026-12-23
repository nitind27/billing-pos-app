import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../services/receipt_printer.dart';
import '../theme/pos_theme.dart';
import '../widgets/barcode_scan_modal.dart';
import '../widgets/product_thumbnail.dart';

class ReturnExchangeScreen extends StatefulWidget {
  const ReturnExchangeScreen({
    super.key,
    required this.posApi,
    required this.session,
    this.initialInvoice,
  });

  final PosApi posApi;
  final UserSession session;
  final PosInvoice? initialInvoice;

  @override
  State<ReturnExchangeScreen> createState() => _ReturnExchangeScreenState();
}

class _ReturnExchangeScreenState extends State<ReturnExchangeScreen> {
  final _searchCtrl = TextEditingController();
  final _exchangeSearchCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();

  bool _loading = false;
  bool _submitting = false;
  String? _error;

  List<PosInvoice> _matchedInvoices = [];
  List<ReturnExchangeModel> _recentReturns = [];
  PosInvoice? _selectedInvoice;

  final Map<String, double> _returnQtyByItemKey = {};
  final Map<String, ({PosProduct product, double qty})> _exchangeLines = {};
  String _settlementMode = 'CASH';
  ReturnExchangeModel? _completedRecord;

  @override
  void initState() {
    super.initState();
    _recentReturns = List.of(
      widget.posApi.offlineSync.snapshot?.returns ?? const [],
    );
    if (widget.initialInvoice != null) {
      _selectedInvoice = widget.initialInvoice;
      _searchCtrl.text = widget.initialInvoice!.invoiceNo;
      _matchedInvoices = [widget.initialInvoice!];
    }
    _loadRecent();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _exchangeSearchCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  String _extractLookupQuery(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          final inv = (decoded['inv'] ?? decoded['invoiceNo'] ?? '')
              .toString()
              .trim();
          if (inv.isNotEmpty) return inv;
        }
      } catch (_) {}
    }
    return trimmed;
  }

  Future<void> _loadRecent() async {
    try {
      final res = await widget.posApi.lookupForReturn(widget.session);
      if (!mounted) return;
      setState(() {
        _recentReturns = res.returns;
      });
    } catch (_) {}
  }

  Future<void> _searchBill(String rawQuery, {bool preferBarcode = false}) async {
    final query = _extractLookupQuery(rawQuery);
    if (query.isEmpty) {
      setState(() => _error = 'Enter Bill No, Phone, or Scan Barcode / QR.');
      return;
    }
    _searchCtrl.text = query;
    setState(() {
      _loading = true;
      _error = null;
      _completedRecord = null;
    });
    try {
      var res = preferBarcode
          ? await widget.posApi.lookupForReturn(widget.session, barcode: query)
          : await widget.posApi.lookupForReturn(
              widget.session,
              invoiceNo: query,
            );

      if (res.matchedInvoices.isEmpty) {
        res = preferBarcode
            ? await widget.posApi.lookupForReturn(
                widget.session,
                invoiceNo: query,
              )
            : await widget.posApi.lookupForReturn(
                widget.session,
                barcode: query,
              );
      }

      if (!mounted) return;
      final nonCancelled = res.matchedInvoices
          .where((inv) => inv.status != 'CANCELLED')
          .toList();

      setState(() {
        _recentReturns = res.returns;
        _matchedInvoices = nonCancelled;
        _loading = false;
        if (nonCancelled.isEmpty) {
          _selectedInvoice = null;
          _error = 'No active bill found for "$query".';
        } else if (nonCancelled.length == 1) {
          _selectInvoice(nonCancelled.first);
        } else {
          _selectedInvoice = null;
        }
      });
    } on PosApiException catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Lookup failed. Check connection or offline cache.';
        });
      }
    }
  }

  void _selectInvoice(PosInvoice inv) {
    _selectedInvoice = inv;
    _returnQtyByItemKey.clear();
    _exchangeLines.clear();
    _error = null;
  }

  String _itemKey(PosInvoiceItem item, int idx) {
    if (item.id.isNotEmpty) return item.id;
    return '${item.productId ?? item.barcode ?? item.productName}_$idx';
  }

  double _alreadyReturnedQty(PosInvoice inv, PosInvoiceItem item) {
    double sum = 0;
    for (final r in _recentReturns) {
      final sameInv =
          (r.originalInvoiceId != null &&
              inv.id.isNotEmpty &&
              r.originalInvoiceId == inv.id) ||
          r.originalInvoiceNo == inv.invoiceNo;
      if (!sameInv) continue;
      for (final ri in r.returnedItems) {
        final matchById =
            item.productId != null &&
            item.productId!.isNotEmpty &&
            ri.productId == item.productId;
        final matchByBarcode =
            (item.barcode ?? '').isNotEmpty &&
            (ri.barcode ?? '').toLowerCase() ==
                (item.barcode ?? '').toLowerCase();
        final matchByName =
            ri.productName.toLowerCase() == item.productName.toLowerCase();
        if (matchById || matchByBarcode || matchByName) {
          sum += ri.qty;
        }
      }
    }
    return sum;
  }

  Future<void> _scanBillOrProductForLookup() async {
    final code = await BarcodeScanModal.scanOnce(
      context,
      title: 'Scan Receipt QR or Item Barcode',
      subtitle: 'Scan printed bill QR or any product barcode on the bill',
    );
    if (code == null || code.trim().isEmpty || !mounted) return;
    final extracted = _extractLookupQuery(code);
    final isJsonQr = code.trim().startsWith('{');
    await _searchBill(extracted, preferBarcode: !isJsonQr);
  }

  Future<void> _scanReturnItemInSelectedBill() async {
    final inv = _selectedInvoice;
    if (inv == null) return;
    final code = await BarcodeScanModal.scanOnce(
      context,
      title: 'Scan Item to Return',
      subtitle: 'Point camera at item barcode from ${inv.invoiceNo}',
    );
    if (code == null || code.trim().isEmpty || !mounted) return;
    final clean = code.trim().toLowerCase();
    final idx = inv.items.indexWhere(
      (it) => (it.barcode ?? '').toLowerCase() == clean,
    );
    if (idx < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Barcode "$code" is not in bill ${inv.invoiceNo}.'),
          backgroundColor: PosTheme.danger,
        ),
      );
      return;
    }
    final item = inv.items[idx];
    final key = _itemKey(item, idx);
    final maxRet = (item.qty - _alreadyReturnedQty(inv, item)).clamp(
      0.0,
      item.qty,
    );
    final cur = _returnQtyByItemKey[key] ?? 0;
    if (cur >= maxRet) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Max returnable qty already selected for ${item.productName}.'),
        ),
      );
      return;
    }
    setState(() {
      final step = item.qty % 1 == 0 ? 1.0 : 0.5;
      _returnQtyByItemKey[key] = (cur + step).clamp(0.0, maxRet);
    });
  }

  Future<void> _scanExchangeProduct() async {
    final code = await BarcodeScanModal.scanOnce(
      context,
      title: 'Scan Replacement Item',
      subtitle: 'Scan new product barcode to add in exchange',
    );
    if (code == null || code.trim().isEmpty || !mounted) return;
    try {
      final res = await widget.posApi.lookupBarcode(widget.session, code);
      if (!mounted) return;
      final p = res.inStoreProduct;
      if (p == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Product barcode "$code" not found in store catalog.'),
            backgroundColor: PosTheme.danger,
          ),
        );
        return;
      }
      _addExchangeProduct(p);
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: PosTheme.danger),
        );
      }
    }
  }

  void _addExchangeProduct(PosProduct p) {
    final cur = _exchangeLines[p.id]?.qty ?? 0;
    if (p.stockQty <= 0 || cur + 1 > p.stockQty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Stock limit reached for ${p.name} (Available: ${formatQtyClean(p.stockQty)})',
          ),
          backgroundColor: PosTheme.danger,
        ),
      );
      return;
    }
    setState(() {
      _exchangeLines[p.id] = (product: p, qty: cur + 1);
    });
  }

  double get _returnTotal {
    final inv = _selectedInvoice;
    if (inv == null) return 0;
    double sum = 0;
    for (int i = 0; i < inv.items.length; i++) {
      final item = inv.items[i];
      final key = _itemKey(item, i);
      final q = _returnQtyByItemKey[key] ?? 0;
      if (q > 0 && item.qty > 0) {
        sum += (item.lineTotal / item.qty) * q;
      }
    }
    return double.parse(sum.toStringAsFixed(2));
  }

  double get _exchangeTotal {
    double sum = 0;
    for (final e in _exchangeLines.values) {
      sum += e.product.sellingPrice * e.qty;
    }
    return double.parse(sum.toStringAsFixed(2));
  }

  double get _netAmount =>
      double.parse((_exchangeTotal - _returnTotal).toStringAsFixed(2));

  Future<void> _submit() async {
    final inv = _selectedInvoice;
    if (inv == null) return;

    final returned = <ReturnLineItemModel>[];
    for (int i = 0; i < inv.items.length; i++) {
      final item = inv.items[i];
      final q = _returnQtyByItemKey[_itemKey(item, i)] ?? 0;
      if (q > 0 && item.qty > 0) {
        final unitEff = item.lineTotal / item.qty;
        returned.add(
          ReturnLineItemModel(
            productId: item.productId ?? '',
            productName: item.productName,
            barcode: item.barcode,
            unit: item.unit,
            qty: q,
            unitPrice: double.parse(unitEff.toStringAsFixed(2)),
            lineTotal: double.parse((unitEff * q).toStringAsFixed(2)),
          ),
        );
      }
    }

    if (returned.isEmpty) {
      setState(() => _error = 'Select at least one item quantity to return.');
      return;
    }

    final exchanged = _exchangeLines.values
        .map(
          (e) => ReturnLineItemModel(
            productId: e.product.id,
            productName: e.product.name,
            barcode: e.product.barcode,
            unit: e.product.unit,
            qty: e.qty,
            unitPrice: e.product.sellingPrice,
            lineTotal: double.parse(
              (e.product.sellingPrice * e.qty).toStringAsFixed(2),
            ),
          ),
        )
        .toList();

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final rec = await widget.posApi.createReturnExchange(
        widget.session,
        invoice: inv,
        returnedItems: returned,
        exchangedItems: exchanged,
        returnTotal: _returnTotal,
        exchangeTotal: _exchangeTotal,
        settlementMode: _netAmount == 0 ? 'NONE' : _settlementMode,
        reason: _reasonCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _completedRecord = rec;
        _recentReturns = [rec, ..._recentReturns];
        _returnQtyByItemKey.clear();
        _exchangeLines.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${rec.type == 'EXCHANGE' ? 'Exchange' : 'Return'} ${rec.returnNo} saved & stock updated!',
          ),
          backgroundColor: PosTheme.primary,
        ),
      );
    } on PosApiException catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = 'Failed to save Return / Exchange.';
        });
      }
    }
  }

  List<PosProduct> get _exchangeSuggestions {
    final all =
        widget.posApi.offlineSync.snapshot?.products ?? const <PosProduct>[];
    final q = _exchangeSearchCtrl.text.trim().toLowerCase();
    return all
        .where((p) {
          if (p.stockQty <= 0) return false;
          if (q.isEmpty) return true;
          return p.name.toLowerCase().contains(q) ||
              p.barcode.toLowerCase().contains(q) ||
              p.sku.toLowerCase().contains(q);
        })
        .take(12)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final inv = _selectedInvoice;
    final store = widget.session.store;
    return Scaffold(
      backgroundColor: PosTheme.bg,
      appBar: AppBar(
        title: const Text('Return & Exchange Desk'),
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // Search + Scan Bar
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: PosTheme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (v) => _searchBill(v),
                        decoration: InputDecoration(
                          hintText: 'Bill No (URB-0012), Phone or Barcode...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 20),
                          isDense: true,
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
                    FilledButton(
                      onPressed: _loading ? null : () => _searchBill(_searchCtrl.text),
                      style: FilledButton.styleFrom(
                        backgroundColor: PosTheme.ink,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 13,
                        ),
                      ),
                      child: const Text('Find'),
                    ),
                    const SizedBox(width: 6),
                    Tooltip(
                      message: 'Scan Bill QR or Barcode',
                      child: InkWell(
                        onTap: _loading ? null : _scanBillOrProductForLookup,
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: PosTheme.primary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.qr_code_scanner_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_loading) ...[
                  const SizedBox(height: 10),
                  const LinearProgressIndicator(minHeight: 3),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: PosTheme.dangerSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: PosTheme.dangerDark,
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          if (_completedRecord != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: PosTheme.emeraldSoft,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: PosTheme.primary),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.check_circle_rounded,
                        color: PosTheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Saved: ${_completedRecord!.returnNo} (${_completedRecord!.type})',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: PosTheme.emeraldDeep,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Orig Bill: ${_completedRecord!.originalInvoiceNo} • '
                    '${_completedRecord!.netAmount < 0 ? "Refund ${formatInr(_completedRecord!.netAmount.abs())}" : _completedRecord!.netAmount > 0 ? "Collected ${formatInr(_completedRecord!.netAmount)}" : "Even Exchange"} '
                    '(${_completedRecord!.settlementMode})',
                    style: const TextStyle(fontSize: 12.5, color: PosTheme.slate),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => ReceiptPrinter.printReturnThermalPdf(
                            _completedRecord!,
                            store,
                          ),
                          icon: const Icon(Icons.print_rounded, size: 18),
                          label: const Text('Print Slip'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => ReceiptPrinter.shareReturnThermalPdf(
                            _completedRecord!,
                            store,
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: PosTheme.primary,
                          ),
                          icon: const Icon(Icons.share_rounded, size: 18),
                          label: const Text('Share PDF'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],

          // Multiple bill picker
          if (_matchedInvoices.length > 1 && inv == null) ...[
            const SizedBox(height: 12),
            const Text(
              'Select Bill',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
            const SizedBox(height: 6),
            ..._matchedInvoices.map(
              (m) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(
                    '${m.invoiceNo} • ${m.customerName}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${m.items.length} items • ${formatInr(m.grandTotal)}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => setState(() => _selectInvoice(m)),
                ),
              ),
            ),
          ],

          // Active Bill Return & Exchange Workspace
          if (inv != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: PosTheme.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Bill ${inv.invoiceNo} • ${inv.customerName}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 14,
                              ),
                            ),
                            Text(
                              'Total: ${formatInr(inv.grandTotal)} (${inv.paymentMode})',
                              style: const TextStyle(
                                color: PosTheme.muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: _scanReturnItemInSelectedBill,
                        style: FilledButton.styleFrom(
                          backgroundColor: PosTheme.indigo,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                        ),
                        icon: const Icon(Icons.qr_code_scanner_rounded, size: 16),
                        label: const Text('Scan Return', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  const Divider(height: 18),
                  const Text(
                    '1. Select Items to Return',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  ...inv.items.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final item = entry.value;
                    final key = _itemKey(item, idx);
                    final prevRet = _alreadyReturnedQty(inv, item);
                    final maxRet = (item.qty - prevRet).clamp(0.0, item.qty);
                    final selQty = _returnQtyByItemKey[key] ?? 0;
                    final unitEff = item.qty > 0 ? item.lineTotal / item.qty : item.unitPrice;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: selQty > 0 ? PosTheme.amberSoft : PosTheme.bg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selQty > 0 ? PosTheme.amber : PosTheme.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.productName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  'Billed: ${formatQtyClean(item.qty)} ${item.unit}'
                                  '${prevRet > 0 ? " • Returned: ${formatQtyClean(prevRet)}" : ""}'
                                  ' • ${formatInr(unitEff)}/unit',
                                  style: const TextStyle(
                                    color: PosTheme.muted,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: selQty > 0
                                ? () => setState(() {
                                      final step = item.qty % 1 == 0 ? 1.0 : 0.5;
                                      final next = (selQty - step).clamp(
                                        0.0,
                                        maxRet,
                                      );
                                      if (next <= 0) {
                                        _returnQtyByItemKey.remove(key);
                                      } else {
                                        _returnQtyByItemKey[key] = next;
                                      }
                                    })
                                : null,
                          ),
                          Text(
                            formatQtyClean(selQty),
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 14,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            color: PosTheme.primary,
                            onPressed: selQty < maxRet
                                ? () => setState(() {
                                      final step = item.qty % 1 == 0 ? 1.0 : 0.5;
                                      _returnQtyByItemKey[key] = (selQty + step)
                                          .clamp(0.0, maxRet);
                                    })
                                : null,
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // 2. Replacement / Exchange Items (Optional)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: PosTheme.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '2. Exchange Replacement Items (Optional)',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: _scanExchangeProduct,
                        style: FilledButton.styleFrom(
                          backgroundColor: PosTheme.primary,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                        ),
                        icon: const Icon(Icons.qr_code_scanner_rounded, size: 16),
                        label: const Text('Scan New', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _exchangeSearchCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Search catalog product to exchange...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      isDense: true,
                      filled: true,
                      fillColor: PosTheme.bg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: PosTheme.border),
                      ),
                    ),
                  ),
                  if (_exchangeSearchCtrl.text.trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _exchangeSuggestions.map((p) {
                      return ActionChip(
                        avatar: ProductThumbnail(
                          serverUrl: widget.session.serverUrl,
                          imageUrl: p.imageUrl,
                          size: 22,
                          borderRadius: 6,
                        ),
                        label: Text(
                          '${p.name} • ${formatInr(p.sellingPrice)} (${formatQtyClean(p.stockQty)})',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        onPressed: () => _addExchangeProduct(p),
                      );
                      }).toList(),
                    ),
                  ],
                  if (_exchangeLines.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    ..._exchangeLines.values.map((line) {
                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: PosTheme.emeraldSoft,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: PosTheme.primarySoft),
                        ),
                        child: Row(
                          children: [
                            ProductThumbnail(
                              serverUrl: widget.session.serverUrl,
                              imageUrl: line.product.imageUrl,
                              size: 32,
                              borderRadius: 8,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${line.product.name} (${formatInr(line.product.sellingPrice)})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.remove_circle_outline, size: 20),
                              onPressed: () => setState(() {
                                if (line.qty <= 1) {
                                  _exchangeLines.remove(line.product.id);
                                } else {
                                  _exchangeLines[line.product.id] = (
                                    product: line.product,
                                    qty: line.qty - 1,
                                  );
                                }
                              }),
                            ),
                            Text(
                              formatQtyClean(line.qty),
                              style: const TextStyle(fontWeight: FontWeight.w900),
                            ),
                            IconButton(
                              icon: const Icon(Icons.add_circle_outline, size: 20),
                              onPressed: line.qty < line.product.stockQty
                                  ? () => _addExchangeProduct(line.product)
                                  : null,
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 12),

            // 3. Settlement & Submit
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: PosTheme.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Return Credit Value'),
                      Text(
                        formatInr(_returnTotal),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  if (_exchangeTotal > 0) ...[
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Exchange Items Value'),
                        Text(
                          formatInr(_exchangeTotal),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ],
                  const Divider(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _netAmount < 0
                            ? 'Net Refund to Customer'
                            : _netAmount > 0
                            ? 'Balance Customer Pays'
                            : 'Even Exchange',
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        formatInr(_netAmount.abs()),
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 17,
                          color: _netAmount < 0
                              ? PosTheme.danger
                              : PosTheme.primary,
                        ),
                      ),
                    ],
                  ),
                  if (_netAmount != 0) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      children: ['CASH', 'UPI', 'CARD', 'CREDIT'].map((m) {
                        final active = _settlementMode == m;
                        return ChoiceChip(
                          label: Text(m == 'CREDIT' ? 'UDHAAR ADJ' : m),
                          selected: active,
                          onSelected: (_) => setState(() => _settlementMode = m),
                          selectedColor: PosTheme.ink,
                          labelStyle: TextStyle(
                            color: active ? Colors.white : PosTheme.ink,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: _reasonCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Reason / Note (Size issue, Damaged, etc.)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: (_submitting || _returnTotal <= 0) ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: PosTheme.primary,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: _submitting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.assignment_return_rounded),
                    label: Text(
                      _exchangeLines.isNotEmpty
                          ? 'Confirm Exchange & Update Stock'
                          : 'Confirm Return & Refund',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Recent Returns History
          if (_recentReturns.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text(
              'Recent Returns & Exchanges',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
            ),
            const SizedBox(height: 8),
            ..._recentReturns.take(10).map((r) {
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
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
                            '${r.returnNo} (${r.type}) • ${r.originalInvoiceNo}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                          Text(
                            '${r.customerName} • ${r.returnedItems.length} ret'
                            '${r.exchangedItems.isNotEmpty ? " / ${r.exchangedItems.length} exch" : ""}',
                            style: const TextStyle(
                              color: PosTheme.muted,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          r.netAmount < 0
                              ? '-${formatInr(r.netAmount.abs())}'
                              : formatInr(r.netAmount),
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            color: r.netAmount < 0
                                ? PosTheme.danger
                                : PosTheme.primary,
                          ),
                        ),
                        InkWell(
                          onTap: () =>
                              ReceiptPrinter.printReturnThermalPdf(r, store),
                          child: const Padding(
                            padding: EdgeInsets.only(top: 2),
                            child: Text(
                              'Print Slip',
                              style: TextStyle(
                                color: PosTheme.indigo,
                                fontWeight: FontWeight.w700,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}
