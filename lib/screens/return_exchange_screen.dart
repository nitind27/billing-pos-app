import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../services/receipt_printer.dart';
import '../theme/pos_theme.dart';
import '../widgets/barcode_scan_modal.dart';
import '../widgets/product_thumbnail.dart';
import '../utils/app_toast.dart';
import 'package:hugeicons/hugeicons.dart';
import '../widgets/app_icon.dart';

class ReturnExchangeScreen extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return GetBuilder<_ReturnExchangeController>(
      global: false,
      init: _ReturnExchangeController(
        posApi: posApi,
        session: session,
        initialInvoice: initialInvoice,
      ),
      builder: (c) => _buildContent(context, c),
    );
  }

  Widget _buildContent(BuildContext context, _ReturnExchangeController c) {
    final inv = c.selectedInvoice;
    final store = session.store;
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
                        controller: c.searchCtrl,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (v) => c.searchBill(v),
                        decoration: InputDecoration(
                          hintText: 'Bill No (URB-0012), Phone or Barcode...',
                          prefixIcon: const AppIcon(HugeIcons.strokeRoundedSearch01, size: 20),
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
                      onPressed: c.loading ? null : () => c.searchBill(c.searchCtrl.text),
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
                        onTap: c.loading ? null : () => c.scanBillOrProductForLookup(context),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: PosTheme.primary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const AppIcon(
                            HugeIcons.strokeRoundedQrCodeScan,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (c.loading) ...[
                  const SizedBox(height: 10),
                  const LinearProgressIndicator(minHeight: 3),
                ],
                if (c.error != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: PosTheme.dangerSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      c.error!,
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

          if (c.completedRecord != null) ...[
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
                      const AppIcon(
                        HugeIcons.strokeRoundedCheckmarkCircle02,
                        color: PosTheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Saved: ${c.completedRecord!.returnNo} (${c.completedRecord!.type})',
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
                    'Orig Bill: ${c.completedRecord!.originalInvoiceNo} • '
                    '${c.completedRecord!.netAmount < 0 ? "Refund ${formatInr(c.completedRecord!.netAmount.abs())}" : c.completedRecord!.netAmount > 0 ? "Collected ${formatInr(c.completedRecord!.netAmount)}" : "Even Exchange"} '
                    '(${c.completedRecord!.settlementMode})',
                    style: const TextStyle(fontSize: 12.5, color: PosTheme.slate),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => ReceiptPrinter.printReturnThermalPdf(
                            c.completedRecord!,
                            store,
                          ),
                          icon: const AppIcon(HugeIcons.strokeRoundedPrinter, size: 18),
                          label: const Text('Print Slip'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => ReceiptPrinter.shareReturnThermalPdf(
                            c.completedRecord!,
                            store,
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: PosTheme.primary,
                          ),
                          icon: const AppIcon(HugeIcons.strokeRoundedShare01, size: 18),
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
          if (c.matchedInvoices.length > 1 && inv == null) ...[
            const SizedBox(height: 12),
            const Text(
              'Select Bill',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
            ),
            const SizedBox(height: 6),
            ...c.matchedInvoices.map(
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
                  trailing: const AppIcon(HugeIcons.strokeRoundedArrowRight01),
                  onTap: () => c.pickInvoice(m),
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
                        onPressed: () => c.scanReturnItemInSelectedBill(context),
                        style: FilledButton.styleFrom(
                          backgroundColor: PosTheme.indigo,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                        ),
                        icon: const AppIcon(HugeIcons.strokeRoundedQrCodeScan, size: 16),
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
                    final key = c.itemKey(item, idx);
                    final prevRet = c.alreadyReturnedQty(inv, item);
                    final maxRet = (item.qty - prevRet).clamp(0.0, item.qty);
                    final selQty = c.returnQtyByItemKey[key] ?? 0;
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
                            icon: const AppIcon(HugeIcons.strokeRoundedRemoveCircle),
                            onPressed: selQty > 0
                                ? () => c.decrementReturnItem(key, item, selQty, maxRet)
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
                            icon: const AppIcon(HugeIcons.strokeRoundedAddCircle),
                            color: PosTheme.primary,
                            onPressed: selQty < maxRet
                                ? () => c.incrementReturnItem(key, item, selQty, maxRet)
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
                        onPressed: () => c.scanExchangeProduct(context),
                        style: FilledButton.styleFrom(
                          backgroundColor: PosTheme.primary,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                        ),
                        icon: const AppIcon(HugeIcons.strokeRoundedQrCodeScan, size: 16),
                        label: const Text('Scan New', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: c.exchangeSearchCtrl,
                    onChanged: (_) => c.refreshUi(),
                    decoration: InputDecoration(
                      hintText: 'Search catalog product to exchange...',
                      prefixIcon: const AppIcon(HugeIcons.strokeRoundedSearch01, size: 18),
                      isDense: true,
                      filled: true,
                      fillColor: PosTheme.bg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: PosTheme.border),
                      ),
                    ),
                  ),
                  if (c.exchangeSearchCtrl.text.trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: c.exchangeSuggestions.map((p) {
                        return ActionChip(
                          avatar: ProductThumbnail(
                            serverUrl: session.serverUrl,
                            imageUrl: p.imageUrl,
                            size: 22,
                            borderRadius: 6,
                          ),
                          label: Text(
                            '${p.name} • ${formatInr(p.sellingPrice)} (${formatQtyClean(p.stockQty)})',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          onPressed: () => c.addExchangeProduct(p),
                        );
                      }).toList(),
                    ),
                  ],
                  if (c.exchangeLines.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    ...c.exchangeLines.values.map((line) {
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
                              serverUrl: session.serverUrl,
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
                              icon: const AppIcon(HugeIcons.strokeRoundedRemoveCircle, size: 20),
                              onPressed: () => c.decrementExchangeLine(line),
                            ),
                            Text(
                              formatQtyClean(line.qty),
                              style: const TextStyle(fontWeight: FontWeight.w900),
                            ),
                            IconButton(
                              icon: const AppIcon(HugeIcons.strokeRoundedAddCircle, size: 20),
                              onPressed: line.qty < line.product.stockQty
                                  ? () => c.addExchangeProduct(line.product)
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
                        formatInr(c.returnTotal),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  if (c.exchangeTotal > 0) ...[
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Exchange Items Value'),
                        Text(
                          formatInr(c.exchangeTotal),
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
                        c.netAmount < 0
                            ? 'Net Refund to Customer'
                            : c.netAmount > 0
                            ? 'Balance Customer Pays'
                            : 'Even Exchange',
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        formatInr(c.netAmount.abs()),
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 17,
                          color: c.netAmount < 0
                              ? PosTheme.danger
                              : PosTheme.primary,
                        ),
                      ),
                    ],
                  ),
                  if (c.netAmount != 0) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      children: ['CASH', 'UPI', 'CARD', 'CREDIT'].map((m) {
                        final active = c.settlementMode == m;
                        return ChoiceChip(
                          label: Text(m == 'CREDIT' ? 'UDHAAR ADJ' : m),
                          selected: active,
                          onSelected: (_) => c.setSettlementMode(m),
                          selectedColor: PosTheme.ink,
                          checkmarkColor: Colors.white,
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
                    controller: c.reasonCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Reason / Note (Size issue, Damaged, etc.)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: (c.submitting || c.returnTotal <= 0) ? null : c.submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: PosTheme.primary,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: c.submitting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const AppIcon(HugeIcons.strokeRoundedReturnRequest),
                    label: Text(
                      c.exchangeLines.isNotEmpty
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
          if (c.recentReturns.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text(
              'Recent Returns & Exchanges',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
            ),
            const SizedBox(height: 8),
            ...c.recentReturns.take(10).map((r) {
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

class _ReturnExchangeController extends GetxController {
  _ReturnExchangeController({
    required this.posApi,
    required this.session,
    this.initialInvoice,
  });

  final PosApi posApi;
  final UserSession session;
  final PosInvoice? initialInvoice;

  final searchCtrl = TextEditingController();
  final exchangeSearchCtrl = TextEditingController();
  final reasonCtrl = TextEditingController();

  bool loading = false;
  bool submitting = false;
  String? error;

  List<PosInvoice> matchedInvoices = [];
  List<ReturnExchangeModel> recentReturns = [];
  PosInvoice? selectedInvoice;

  final Map<String, double> returnQtyByItemKey = {};
  final Map<String, ({PosProduct product, double qty})> exchangeLines = {};
  String settlementMode = 'CASH';
  ReturnExchangeModel? completedRecord;

  @override
  void onInit() {
    super.onInit();
    recentReturns = List.of(
      posApi.offlineSync.snapshot?.returns ?? const [],
    );
    if (initialInvoice != null) {
      selectedInvoice = initialInvoice;
      searchCtrl.text = initialInvoice!.invoiceNo;
      matchedInvoices = [initialInvoice!];
    }
    _loadRecent();
  }

  @override
  void onClose() {
    searchCtrl.dispose();
    exchangeSearchCtrl.dispose();
    reasonCtrl.dispose();
    super.onClose();
  }

  void refreshUi() => update();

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
      final res = await posApi.lookupForReturn(session);
      if (isClosed) return;
      recentReturns = res.returns;
      update();
    } catch (_) {}
  }

  Future<void> searchBill(String rawQuery, {bool preferBarcode = false}) async {
    final query = _extractLookupQuery(rawQuery);
    if (query.isEmpty) {
      error = 'Enter Bill No, Phone, or Scan Barcode / QR.';
      update();
      return;
    }
    searchCtrl.text = query;
    loading = true;
    error = null;
    completedRecord = null;
    update();
    try {
      var res = preferBarcode
          ? await posApi.lookupForReturn(session, barcode: query)
          : await posApi.lookupForReturn(
              session,
              invoiceNo: query,
            );

      if (res.matchedInvoices.isEmpty) {
        res = preferBarcode
            ? await posApi.lookupForReturn(
                session,
                invoiceNo: query,
              )
            : await posApi.lookupForReturn(
                session,
                barcode: query,
              );
      }

      if (isClosed) return;
      final nonCancelled = res.matchedInvoices
          .where((inv) => inv.status != 'CANCELLED')
          .toList();

      recentReturns = res.returns;
      matchedInvoices = nonCancelled;
      loading = false;
      if (nonCancelled.isEmpty) {
        selectedInvoice = null;
        error = 'No active bill found for "$query".';
      } else if (nonCancelled.length == 1) {
        _selectInvoice(nonCancelled.first);
      } else {
        selectedInvoice = null;
      }
      update();
    } on PosApiException catch (e) {
      if (!isClosed) {
        loading = false;
        error = e.message;
        update();
      }
    } catch (_) {
      if (!isClosed) {
        loading = false;
        error = 'Lookup failed. Check connection or offline cache.';
        update();
      }
    }
  }

  void _selectInvoice(PosInvoice inv) {
    selectedInvoice = inv;
    returnQtyByItemKey.clear();
    exchangeLines.clear();
    error = null;
  }

  void pickInvoice(PosInvoice inv) {
    _selectInvoice(inv);
    update();
  }

  String itemKey(PosInvoiceItem item, int idx) {
    if (item.id.isNotEmpty) return item.id;
    return '${item.productId ?? item.barcode ?? item.productName}_$idx';
  }

  double alreadyReturnedQty(PosInvoice inv, PosInvoiceItem item) {
    double sum = 0;
    for (final r in recentReturns) {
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

  void decrementReturnItem(String key, PosInvoiceItem item, double selQty, double maxRet) {
    final step = item.qty % 1 == 0 ? 1.0 : 0.5;
    final next = (selQty - step).clamp(0.0, maxRet);
    if (next <= 0) {
      returnQtyByItemKey.remove(key);
    } else {
      returnQtyByItemKey[key] = next;
    }
    update();
  }

  void incrementReturnItem(String key, PosInvoiceItem item, double selQty, double maxRet) {
    final step = item.qty % 1 == 0 ? 1.0 : 0.5;
    returnQtyByItemKey[key] = (selQty + step).clamp(0.0, maxRet);
    update();
  }

  void decrementExchangeLine(({PosProduct product, double qty}) line) {
    if (line.qty <= 1) {
      exchangeLines.remove(line.product.id);
    } else {
      exchangeLines[line.product.id] = (
        product: line.product,
        qty: line.qty - 1,
      );
    }
    update();
  }

  void setSettlementMode(String mode) {
    settlementMode = mode;
    update();
  }

  Future<void> scanBillOrProductForLookup(BuildContext context) async {
    final code = await BarcodeScanModal.scanOnce(
      context,
      title: 'Scan Receipt QR or Item Barcode',
      subtitle: 'Scan printed bill QR or any product barcode on the bill',
    );
    if (code == null || code.trim().isEmpty || isClosed) return;
    final extracted = _extractLookupQuery(code);
    final isJsonQr = code.trim().startsWith('{');
    await searchBill(extracted, preferBarcode: !isJsonQr);
  }

  Future<void> scanReturnItemInSelectedBill(BuildContext context) async {
    final inv = selectedInvoice;
    if (inv == null) return;
    final code = await BarcodeScanModal.scanOnce(
      context,
      title: 'Scan Item to Return',
      subtitle: 'Point camera at item barcode from ${inv.invoiceNo}',
    );
    if (code == null || code.trim().isEmpty || isClosed) return;
    final clean = code.trim().toLowerCase();
    final idx = inv.items.indexWhere(
      (it) => (it.barcode ?? '').toLowerCase() == clean,
    );
    if (idx < 0) {
      AppToast.error('Barcode "$code" is not in bill ${inv.invoiceNo}.');
      return;
    }
    final item = inv.items[idx];
    final key = itemKey(item, idx);
    final maxRet = (item.qty - alreadyReturnedQty(inv, item)).clamp(
      0.0,
      item.qty,
    );
    final cur = returnQtyByItemKey[key] ?? 0;
    if (cur >= maxRet) {
      AppToast.show('Max returnable qty already selected for ${item.productName}.');
      return;
    }
    final step = item.qty % 1 == 0 ? 1.0 : 0.5;
    returnQtyByItemKey[key] = (cur + step).clamp(0.0, maxRet);
    update();
  }

  Future<void> scanExchangeProduct(BuildContext context) async {
    final code = await BarcodeScanModal.scanOnce(
      context,
      title: 'Scan Replacement Item',
      subtitle: 'Scan new product barcode to add in exchange',
    );
    if (code == null || code.trim().isEmpty || isClosed) return;
    try {
      final res = await posApi.lookupBarcode(session, code);
      if (isClosed) return;
      final p = res.inStoreProduct;
      if (p == null) {
        AppToast.error('Product barcode "$code" not found in store catalog.');
        return;
      }
      addExchangeProduct(p);
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.error(e.message);
      }
    }
  }

  void addExchangeProduct(PosProduct p) {
    final cur = exchangeLines[p.id]?.qty ?? 0;
    if (p.stockQty <= 0 || cur + 1 > p.stockQty) {
      AppToast.error('Stock limit reached for ${p.name} (Available: ${formatQtyClean(p.stockQty)})');
      return;
    }
    exchangeLines[p.id] = (product: p, qty: cur + 1);
    update();
  }

  double get returnTotal {
    final inv = selectedInvoice;
    if (inv == null) return 0;
    double sum = 0;
    for (int i = 0; i < inv.items.length; i++) {
      final item = inv.items[i];
      final key = itemKey(item, i);
      final q = returnQtyByItemKey[key] ?? 0;
      if (q > 0 && item.qty > 0) {
        sum += (item.lineTotal / item.qty) * q;
      }
    }
    return double.parse(sum.toStringAsFixed(2));
  }

  double get exchangeTotal {
    double sum = 0;
    for (final e in exchangeLines.values) {
      sum += e.product.sellingPrice * e.qty;
    }
    return double.parse(sum.toStringAsFixed(2));
  }

  double get netAmount =>
      double.parse((exchangeTotal - returnTotal).toStringAsFixed(2));

  Future<void> submit() async {
    final inv = selectedInvoice;
    if (inv == null) return;

    final returned = <ReturnLineItemModel>[];
    for (int i = 0; i < inv.items.length; i++) {
      final item = inv.items[i];
      final q = returnQtyByItemKey[itemKey(item, i)] ?? 0;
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
      error = 'Select at least one item quantity to return.';
      update();
      return;
    }

    final exchanged = exchangeLines.values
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

    submitting = true;
    error = null;
    update();

    try {
      final rec = await posApi.createReturnExchange(
        session,
        invoice: inv,
        returnedItems: returned,
        exchangedItems: exchanged,
        returnTotal: returnTotal,
        exchangeTotal: exchangeTotal,
        settlementMode: netAmount == 0 ? 'NONE' : settlementMode,
        reason: reasonCtrl.text.trim(),
      );
      if (isClosed) return;
      submitting = false;
      completedRecord = rec;
      recentReturns = [rec, ...recentReturns];
      returnQtyByItemKey.clear();
      exchangeLines.clear();
      update();
      AppToast.success('${rec.type == 'EXCHANGE' ? 'Exchange' : 'Return'} ${rec.returnNo} saved & stock updated!');
    } on PosApiException catch (e) {
      if (!isClosed) {
        submitting = false;
        error = e.message;
        update();
      }
    } catch (_) {
      if (!isClosed) {
        submitting = false;
        error = 'Failed to save Return / Exchange.';
        update();
      }
    }
  }

  List<PosProduct> get exchangeSuggestions {
    final all =
        posApi.offlineSync.snapshot?.products ?? const <PosProduct>[];
    final q = exchangeSearchCtrl.text.trim().toLowerCase();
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
}