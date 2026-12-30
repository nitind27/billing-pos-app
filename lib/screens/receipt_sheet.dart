import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/pos_models.dart';
import '../services/receipt_printer.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import 'package:hugeicons/hugeicons.dart';
import '../widgets/app_icon.dart';

class ReceiptSheet extends StatelessWidget {
  const ReceiptSheet({
    super.key,
    required this.invoice,
    this.fallbackStore,
  });

  final PosInvoice invoice;
  final StoreProfile? fallbackStore;

  static Future<void> show(
    BuildContext context, {
    required PosInvoice invoice,
    StoreProfile? fallbackStore,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ReceiptSheet(
        invoice: invoice,
        fallbackStore: fallbackStore,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<_ReceiptSheetController>(
      global: false,
      init: _ReceiptSheetController(
        invoice: invoice,
        fallbackStore: fallbackStore,
      ),
      builder: (c) {
        final inv = c.invoice;
        final store = inv.store ?? c.fallbackStore;
        final storeName = store?.name ?? 'BillBadshah Store';
        final resolvedLogoUrl = ReceiptPrinter.resolveLogoUrl(store?.logoUrl);
        final isGrocery = ReceiptPrinter.isGroceryStore(store);
        final savings = ReceiptPrinter.computeInvoiceSavings(inv);
        final upiId = (store?.upiId ?? '').trim();
        final upiUri = upiId.isNotEmpty
            ? buildUpiLink(
                upiId: upiId,
                upiName: store?.upiName ?? storeName,
                amount: inv.grandTotal,
                invoiceNo: inv.invoiceNo,
              )
            : '';

        return DraggableScrollableSheet(
          initialChildSize: 0.9,
          maxChildSize: 0.96,
          minChildSize: 0.55,
          builder: (_, scrollCtrl) {
            return Container(
              decoration: const BoxDecoration(
                color: PosTheme.bg,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                children: [
                  // Header bar
                  Container(
                    padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
                    decoration: const BoxDecoration(
                      color: PosTheme.ink,
                      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                    ),
                    child: Row(
                      children: [
                        const AppIcon(
                          HugeIcons.strokeRoundedReceiptDollar,
                          color: Color(0xFF34D399),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Bill #${inv.invoiceNo}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                '${c.is58mm ? "58mm" : "80mm"} Thermal Receipt • ${inv.paymentMode}',
                                style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const AppIcon(HugeIcons.strokeRoundedCancel01, color: Colors.white70),
                        ),
                      ],
                    ),
                  ),

              // Thermal 80mm Preview Card
              Expanded(
                child: ListView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.all(16),
                  children: [
                    Center(
                      child: Container(
                        width: double.infinity,
                        constraints: const BoxConstraints(maxWidth: 360),
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: PosTheme.border),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 12,
                            ),
                          ],
                        ),
                        child: Column(
                          children: [
                            if (resolvedLogoUrl != null) ...[
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: ColorFiltered(
                                  colorFilter: const ColorFilter.matrix(<double>[
                                    0.598, 1.174, 0.228, 0, -110,
                                    0.598, 1.174, 0.228, 0, -110,
                                    0.598, 1.174, 0.228, 0, -110,
                                    0, 0, 0, 1, 0,
                                  ]),
                                  child: resolvedLogoUrl.startsWith('data:image/') &&
                                          resolvedLogoUrl.contains(';base64,')
                                      ? Image.memory(
                                          base64Decode(resolvedLogoUrl.split(';base64,').last),
                                          height: 46,
                                          fit: BoxFit.contain,
                                        )
                                      : Image.network(
                                          resolvedLogoUrl,
                                          height: 46,
                                          fit: BoxFit.contain,
                                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                                        ),
                                ),
                              ),
                            ],
                            Text(
                              storeName.toUpperCase(),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: PosTheme.ink,
                              ),
                            ),
                            if (store?.address != null &&
                                store!.address!.trim().isNotEmpty)
                              Text(
                                store.address!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  color: PosTheme.slate,
                                ),
                              ),
                            if (store?.phone != null)
                              Text(
                                'Ph: ${store!.phone}',
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  color: PosTheme.slate,
                                ),
                              ),
                            if (store?.gstin != null &&
                                store!.gstin!.trim().isNotEmpty)
                              Text(
                                '${isGrocery ? "GST NO. :" : "GSTIN:"} ${store.gstin}',
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            if (isGrocery) ...[
                              const SizedBox(height: 4),
                              Text(
                                inv.docType == 'ESTIMATE' ? 'ESTIMATE / QUOTATION' : 'TAX INVOICE',
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1,
                                ),
                              ),
                            ],
                            const Divider(height: 18),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Bill No: ${inv.invoiceNo}',
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  '${inv.createdAt.day}/${inv.createdAt.month}/${inv.createdAt.year}',
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'Cust: ${inv.customerName}',
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            const Divider(height: 16),
                            if (isGrocery) ...[
                              const Row(
                                children: [
                                  Expanded(
                                    flex: 4,
                                    child: Text(
                                      'Particulars',
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      'Qty',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      'MRP',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      'Rate',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      'Amt',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const Divider(height: 10),
                              ...inv.items.map((item) {
                                final itSav = ReceiptPrinter.computeItemSaving(
                                  item,
                                  inv.subtotal,
                                  inv.discountAmount,
                                );
                                return Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 3),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.productName.toUpperCase(),
                                        style: const TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Row(
                                        children: [
                                          const Expanded(flex: 4, child: SizedBox()),
                                          Expanded(
                                            flex: 2,
                                            child: Text(
                                              formatQtyClean(item.qty),
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(
                                                fontFamily: 'monospace',
                                                fontSize: 10.5,
                                              ),
                                            ),
                                          ),
                                          Expanded(
                                            flex: 2,
                                            child: Text(
                                              itSav.effectiveMrp.toStringAsFixed(1),
                                              textAlign: TextAlign.right,
                                              style: const TextStyle(
                                                fontFamily: 'monospace',
                                                fontSize: 10,
                                                color: PosTheme.slate,
                                              ),
                                            ),
                                          ),
                                          Expanded(
                                            flex: 2,
                                            child: Text(
                                              item.unitPrice.toStringAsFixed(2),
                                              textAlign: TextAlign.right,
                                              style: const TextStyle(
                                                fontFamily: 'monospace',
                                                fontSize: 10.5,
                                              ),
                                            ),
                                          ),
                                          Expanded(
                                            flex: 2,
                                            child: Text(
                                              item.lineTotal.toStringAsFixed(2),
                                              textAlign: TextAlign.right,
                                              style: const TextStyle(
                                                fontFamily: 'monospace',
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (itSav.totalSaved > 0.01)
                                        Text(
                                          'Saved: Rs.${itSav.totalSaved.toStringAsFixed(2)}',
                                          style: const TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF047857),
                                          ),
                                        ),
                                    ],
                                  ),
                                );
                              }),
                              const Divider(height: 14),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    flex: 5,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Tot Items/Qty',
                                          style: TextStyle(fontFamily: 'monospace', fontSize: 10),
                                        ),
                                        Text(
                                          '${inv.items.length} / ${inv.items.fold<double>(0.0, (s, i) => s + i.qty).toStringAsFixed(3)}',
                                          style: const TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    flex: 7,
                                    child: Column(
                                      children: [
                                        _ReceiptRow('Amount In MRP :', savings.mrpTotal.toStringAsFixed(2)),
                                        if (inv.discountAmount > 0)
                                          _ReceiptRow('Discount :', '-${inv.discountAmount.toStringAsFixed(2)}'),
                                        _ReceiptRow('Other Chrg. :', inv.roundOff.toStringAsFixed(2)),
                                        const Divider(height: 8),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            const Text(
                                              'Net Amt :',
                                              style: TextStyle(
                                                fontFamily: 'monospace',
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                            Text(
                                              inv.grandTotal.toStringAsFixed(2),
                                              style: const TextStyle(
                                                fontFamily: 'monospace',
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const Divider(height: 14),
                              const Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Payment Details :',
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              _ReceiptRow('Cash: ${inv.cashPaid.toStringAsFixed(2)}', 'UPI: ${inv.upiPaid.toStringAsFixed(2)}'),
                              _ReceiptRow('Bill Amt: ${inv.grandTotal.toStringAsFixed(2)}', 'Card: ${inv.cardPaid.toStringAsFixed(2)}'),
                              if (inv.dueAmount > 0)
                                _ReceiptRow('Balance Due', formatInr(inv.dueAmount)),
                              if (savings.totalSaved > 0.01) ...[
                                const Divider(height: 14),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFECFDF5),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: const Color(0xFF6EE7B7)),
                                  ),
                                  child: Column(
                                    children: [
                                      Text(
                                        'YOU HAVE SAVED Rs. ${savings.totalSaved.toStringAsFixed(2)}',
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w900,
                                          color: Color(0xFF065F46),
                                        ),
                                      ),
                                      Text(
                                        savings.mrpSavings > 0.01 && savings.discountSavings > 0.01
                                            ? '(MRP Off Rs.${savings.mrpSavings.toStringAsFixed(2)} + Disc Rs.${savings.discountSavings.toStringAsFixed(2)})'
                                            : '(Aapki Kul Bachat)',
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF047857),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              ...(() {
                                final gst = ReceiptPrinter.computeGroceryGstBreakup(inv);
                                if (gst.rows.isEmpty || inv.taxAmount <= 0) return <Widget>[];
                                return <Widget>[
                                  const Divider(height: 14),
                                  Text(
                                    '==== GST BREAKUP (${store?.taxInclusive == true ? "INCLUSIVE" : "EXCLUSIVE"}) ====',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  const Row(
                                    children: [
                                      Expanded(flex: 2, child: Text('GST%', style: TextStyle(fontFamily: 'monospace', fontSize: 9.5, fontWeight: FontWeight.w800))),
                                      Expanded(flex: 3, child: Text('Taxable', textAlign: TextAlign.right, style: TextStyle(fontFamily: 'monospace', fontSize: 9.5, fontWeight: FontWeight.w800))),
                                      Expanded(flex: 2, child: Text('CGST', textAlign: TextAlign.right, style: TextStyle(fontFamily: 'monospace', fontSize: 9.5, fontWeight: FontWeight.w800))),
                                      Expanded(flex: 2, child: Text('SGST', textAlign: TextAlign.right, style: TextStyle(fontFamily: 'monospace', fontSize: 9.5, fontWeight: FontWeight.w800))),
                                      Expanded(flex: 3, child: Text('NET', textAlign: TextAlign.right, style: TextStyle(fontFamily: 'monospace', fontSize: 9.5, fontWeight: FontWeight.w800))),
                                    ],
                                  ),
                                  ...gst.rows.map(
                                    (r) => Row(
                                      children: [
                                        Expanded(flex: 2, child: Text('${r.gstRate.toStringAsFixed(0)}%', style: const TextStyle(fontFamily: 'monospace', fontSize: 9.5))),
                                        Expanded(flex: 3, child: Text(r.taxableValue.toStringAsFixed(2), textAlign: TextAlign.right, style: const TextStyle(fontFamily: 'monospace', fontSize: 9.5))),
                                        Expanded(flex: 2, child: Text(r.cgst.toStringAsFixed(2), textAlign: TextAlign.right, style: const TextStyle(fontFamily: 'monospace', fontSize: 9.5))),
                                        Expanded(flex: 2, child: Text(r.sgst.toStringAsFixed(2), textAlign: TextAlign.right, style: const TextStyle(fontFamily: 'monospace', fontSize: 9.5))),
                                        Expanded(flex: 3, child: Text(r.netAmount.toStringAsFixed(2), textAlign: TextAlign.right, style: const TextStyle(fontFamily: 'monospace', fontSize: 9.5))),
                                      ],
                                    ),
                                  ),
                                  const Divider(height: 8),
                                  Row(
                                    children: [
                                      const Expanded(flex: 2, child: Text('NET', style: TextStyle(fontFamily: 'monospace', fontSize: 9.5, fontWeight: FontWeight.w800))),
                                      Expanded(flex: 3, child: Text(gst.totals.taxableValue.toStringAsFixed(2), textAlign: TextAlign.right, style: const TextStyle(fontFamily: 'monospace', fontSize: 9.5, fontWeight: FontWeight.w800))),
                                      Expanded(flex: 2, child: Text(gst.totals.cgst.toStringAsFixed(2), textAlign: TextAlign.right, style: const TextStyle(fontFamily: 'monospace', fontSize: 9.5, fontWeight: FontWeight.w800))),
                                      Expanded(flex: 2, child: Text(gst.totals.sgst.toStringAsFixed(2), textAlign: TextAlign.right, style: const TextStyle(fontFamily: 'monospace', fontSize: 9.5, fontWeight: FontWeight.w800))),
                                      Expanded(flex: 3, child: Text(gst.totals.netAmount.toStringAsFixed(2), textAlign: TextAlign.right, style: const TextStyle(fontFamily: 'monospace', fontSize: 9.5, fontWeight: FontWeight.w800))),
                                    ],
                                  ),
                                ];
                              })(),
                            ] else ...[
                              ...inv.items.map((item) {
                                return Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 3),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        flex: 5,
                                        child: Text(
                                          '${item.productName}\n  ${formatQtyClean(item.qty)} ${item.unit} × ${formatInr(item.unitPrice)}',
                                          style: const TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Text(
                                          formatInr(item.lineTotal),
                                          textAlign: TextAlign.right,
                                          style: const TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }),
                              const Divider(height: 16),
                              _ReceiptRow('Subtotal', formatInr(inv.subtotal)),
                              if (inv.discountAmount > 0)
                                _ReceiptRow(
                                  'Discount',
                                  '-${formatInr(inv.discountAmount)}',
                                ),
                              if (inv.taxAmount > 0)
                                _ReceiptRow('GST Tax', formatInr(inv.taxAmount)),
                              const Divider(height: 14),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'GRAND TOTAL',
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 14,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  Text(
                                    formatInr(inv.grandTotal),
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 14,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              _ReceiptRow(
                                'Paid (${inv.paymentMode})',
                                formatInr(inv.paidAmount),
                              ),
                              if (inv.dueAmount > 0)
                                _ReceiptRow(
                                  'Balance Due',
                                  formatInr(inv.dueAmount),
                                ),
                            ],
                            if (upiUri.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              QrImageView(
                                data: upiUri,
                                size: 110,
                                backgroundColor: Colors.white,
                              ),
                              Text(
                                'UPI: $upiId',
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 10,
                                  color: PosTheme.slate,
                                ),
                              ),
                            ],
                            if (isGrocery) ...[
                              const SizedBox(height: 10),
                              const Text(
                                '*** Thank You!! Visit Again!! ***',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Terms & Condition :-\n${store?.footerNote?.trim().isNotEmpty == true ? store!.footerNote! : "Goods once purchased can be exchanged/returned along with original invoice as per store policy."}',
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 9,
                                    color: PosTheme.slate,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: c.phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        labelText: 'Customer WhatsApp Mobile',
                        hintText: '10-digit mobile number',
                        prefixIcon: const AppIcon(HugeIcons.strokeRoundedCall, size: 18),
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: PosTheme.border),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Action Bar
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: PosTheme.border)),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: PosTheme.primary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: c.printing ? null : c.printBill,
                            icon: const AppIcon(HugeIcons.strokeRoundedPrinter, size: 18),
                            label: const Text(
                              'Print Bill / PDF',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: PosTheme.emerald,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: c.shareWhatsApp,
                            icon: const AppIcon(HugeIcons.strokeRoundedMessage01, size: 18),
                            label: const Text(
                              'WhatsApp',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        SegmentedButton<bool>(
                          segments: const [
                            ButtonSegment(
                              value: true,
                              label: Text('58mm', style: TextStyle(fontSize: 11)),
                            ),
                            ButtonSegment(
                              value: false,
                              label: Text('80mm', style: TextStyle(fontSize: 11)),
                            ),
                          ],
                          selected: {c.is58mm},
                          onSelectionChanged: (s) => c.togglePaperSize(s.first),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: c.printing ? null : c.sharePdf,
                            icon: const AppIcon(HugeIcons.strokeRoundedPdf01, size: 18),
                            label: Text('Share ${c.is58mm ? "58mm" : "80mm"} PDF'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
      },
    );
  }
}

class _ReceiptSheetController extends GetxController {
  _ReceiptSheetController({
    required this.invoice,
    this.fallbackStore,
  });

  final PosInvoice invoice;
  final StoreProfile? fallbackStore;

  final phoneController = TextEditingController();
  bool printing = false;
  bool is58mm = true;

  @override
  void onInit() {
    super.onInit();
    phoneController.text = invoice.customerPhone ?? '';
    _loadPrinterPref();
  }

  Future<void> _loadPrinterPref() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getBool('pos_roll_58mm');
    if (!isClosed && saved != null) {
      is58mm = saved;
      update();
    }
  }

  Future<void> togglePaperSize(bool roll58) async {
    is58mm = roll58;
    update();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('pos_roll_58mm', roll58);
  }

  @override
  void onClose() {
    phoneController.dispose();
    super.onClose();
  }

  Future<void> printBill() async {
    printing = true;
    update();
    try {
      await ReceiptPrinter.printThermalPdf(
        invoice,
        fallbackStore,
        is58mm: is58mm,
      );
    } catch (_) {
      if (!isClosed) {
        AppToast.show('Could not open Android print dialog.');
      }
    } finally {
      if (!isClosed) {
        printing = false;
        update();
      }
    }
  }

  Future<void> sharePdf() async {
    printing = true;
    update();
    try {
      await ReceiptPrinter.shareThermalPdf(
        invoice,
        fallbackStore,
        is58mm: is58mm,
      );
    } finally {
      if (!isClosed) {
        printing = false;
        update();
      }
    }
  }

  Future<void> shareWhatsApp() async {
    final ok = await ReceiptPrinter.shareOnWhatsApp(
      invoice,
      fallbackStore,
      overridePhone: phoneController.text.trim(),
    );
    if (!ok && !isClosed) {
      AppToast.show('WhatsApp app not available to launch.');
    }
  }
}

class _ReceiptRow extends StatelessWidget {
  const _ReceiptRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
          ),
          Text(
            value,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
