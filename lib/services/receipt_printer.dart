import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/pos_models.dart';

class ReceiptPrinter {
  static Future<pw.MemoryImage?> _tryLoadLogo(String? rawLogoUrl) async {
    final clean = (rawLogoUrl ?? '').trim();
    if (clean.isEmpty) return null;
    try {
      if (clean.startsWith('data:image/') && clean.contains(';base64,')) {
        final b64 = clean.split(';base64,').last;
        return pw.MemoryImage(base64Decode(b64));
      }
      if (clean.startsWith('http://') || clean.startsWith('https://')) {
        final res = await http
            .get(Uri.parse(clean))
            .timeout(const Duration(seconds: 2));
        if (res.statusCode >= 200 && res.statusCode < 300 && res.bodyBytes.isNotEmpty) {
          return pw.MemoryImage(res.bodyBytes);
        }
      }
    } catch (_) {
      // Skip logo cleanly offline
    }
    return null;
  }
  static String _formatDate(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = dt.year;
    final h12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final min = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '$d-$m-$y $h12:$min $ampm';
  }

  static Future<Uint8List> buildThermalPdf(
    PosInvoice invoice,
    StoreProfile? fallbackStore,
  ) async {
    final store = invoice.store ?? fallbackStore;
    final storeName = store?.name ?? 'BillBadshah Store';
    final upiId = (store?.upiId ?? '').trim();
    final upiUri = upiId.isNotEmpty
        ? buildUpiLink(
            upiId: upiId,
            upiName: store?.upiName ?? storeName,
            amount: invoice.grandTotal,
            invoiceNo: invoice.invoiceNo,
          )
        : '';

    final doc = pw.Document();
    final logoImage = await _tryLoadLogo(store?.logoUrl);
    final isEstimate = invoice.docType == 'ESTIMATE';
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.roll80,
        margin: const pw.EdgeInsets.all(10),
        build: (ctx) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              if (logoImage != null) ...[
                pw.Center(
                  child: pw.Image(logoImage, width: 42, height: 42, fit: pw.BoxFit.contain),
                ),
                pw.SizedBox(height: 3),
              ],
              if (isEstimate)
                pw.Container(
                  margin: const pw.EdgeInsets.only(bottom: 4),
                  padding: const pw.EdgeInsets.symmetric(vertical: 2, horizontal: 6),
                  decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.7)),
                  child: pw.Center(
                    child: pw.Text(
                      'ESTIMATE / QUOTATION',
                      style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                ),
              pw.Center(
                child: pw.Text(
                  storeName,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                    fontSize: 13,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              if (store?.tagline != null && store!.tagline!.trim().isNotEmpty)
                pw.Center(
                  child: pw.Text(
                    store.tagline!,
                    textAlign: pw.TextAlign.center,
                    style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
                  ),
                ),
              if (store?.address != null && store!.address!.trim().isNotEmpty)
                pw.Center(
                  child: pw.Text(
                    store.address!,
                    textAlign: pw.TextAlign.center,
                    style: const pw.TextStyle(fontSize: 8),
                  ),
                ),
              if (store?.phone != null && store!.phone.isNotEmpty)
                pw.Center(
                  child: pw.Text(
                    'Ph: ${store.phone}',
                    style: const pw.TextStyle(fontSize: 8),
                  ),
                ),
              if (store?.gstin != null && store!.gstin!.trim().isNotEmpty)
                pw.Center(
                  child: pw.Text(
                    'GSTIN: ${store.gstin}',
                    style: pw.TextStyle(
                      fontSize: 8,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
              pw.SizedBox(height: 6),
              pw.Divider(thickness: 0.6),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'Bill: ${invoice.invoiceNo}',
                    style: pw.TextStyle(
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    _formatDate(invoice.createdAt),
                    style: const pw.TextStyle(fontSize: 8),
                  ),
                ],
              ),
              pw.Text(
                'Customer: ${invoice.customerName}${invoice.customerPhone != null ? " (${invoice.customerPhone})" : ""}',
                style: const pw.TextStyle(fontSize: 8),
              ),
              if (invoice.customerGstin != null && invoice.customerGstin!.trim().isNotEmpty)
                pw.Text(
                  'Party GSTIN: ${invoice.customerGstin}',
                  style: const pw.TextStyle(fontSize: 7.5),
                ),
              if (invoice.cashierName != null)
                pw.Text(
                  'Billed By: ${invoice.cashierName}',
                  style: const pw.TextStyle(fontSize: 8),
                ),
              pw.Divider(thickness: 0.6),
              pw.Row(
                children: [
                  pw.Expanded(
                    flex: 5,
                    child: pw.Text(
                      'Item',
                      style: pw.TextStyle(
                        fontSize: 8,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ),
                  pw.Expanded(
                    flex: 2,
                    child: pw.Text(
                      'Qty',
                      textAlign: pw.TextAlign.right,
                      style: pw.TextStyle(
                        fontSize: 8,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ),
                  pw.Expanded(
                    flex: 3,
                    child: pw.Text(
                      'Amt',
                      textAlign: pw.TextAlign.right,
                      style: pw.TextStyle(
                        fontSize: 8,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 3),
              ...invoice.items.map(
                (item) => pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Expanded(
                        flex: 5,
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(
                              item.productName,
                              style: const pw.TextStyle(fontSize: 8),
                            ),
                            pw.Text(
                              'Rs.${item.unitPrice.toStringAsFixed(2)}${item.gstRate > 0 ? " • GST ${item.gstRate.toStringAsFixed(0)}%" : ""}',
                              style: const pw.TextStyle(
                                fontSize: 6.8,
                                color: PdfColors.grey700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      pw.Expanded(
                        flex: 2,
                        child: pw.Text(
                          formatQtyClean(item.qty),
                          textAlign: pw.TextAlign.right,
                          style: const pw.TextStyle(fontSize: 8),
                        ),
                      ),
                      pw.Expanded(
                        flex: 3,
                        child: pw.Text(
                          item.lineTotal.toStringAsFixed(2),
                          textAlign: pw.TextAlign.right,
                          style: const pw.TextStyle(fontSize: 8),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              pw.Divider(thickness: 0.6),
              _pdfRow('Subtotal', 'Rs.${invoice.subtotal.toStringAsFixed(2)}'),
              if (invoice.discountAmount > 0)
                _pdfRow(
                  'Discount',
                  '-Rs.${invoice.discountAmount.toStringAsFixed(2)}',
                ),
              if (invoice.taxAmount > 0)
                _pdfRow('GST Tax', 'Rs.${invoice.taxAmount.toStringAsFixed(2)}'),
              if (invoice.roundOff.abs() > 0.001)
                _pdfRow(
                  'Round Off',
                  invoice.roundOff.toStringAsFixed(2),
                ),
              pw.Divider(thickness: 0.8),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'GRAND TOTAL',
                    style: pw.TextStyle(
                      fontSize: 10.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    'Rs.${invoice.grandTotal.toStringAsFixed(2)}',
                    style: pw.TextStyle(
                      fontSize: 10.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 3),
              _pdfRow(
                'Payment (${invoice.paymentMode})',
                'Paid Rs.${invoice.paidAmount.toStringAsFixed(2)}',
              ),
              if (invoice.dueAmount > 0)
                _pdfRow('Due Balance', 'Rs.${invoice.dueAmount.toStringAsFixed(2)}'),
              if (upiUri.isNotEmpty) ...[
                pw.SizedBox(height: 8),
                pw.Center(
                  child: pw.BarcodeWidget(
                    barcode: pw.Barcode.qrCode(),
                    data: upiUri,
                    width: 66,
                    height: 66,
                  ),
                ),
                pw.SizedBox(height: 3),
                pw.Center(
                  child: pw.Text(
                    'UPI: $upiId',
                    style: const pw.TextStyle(fontSize: 7.5),
                  ),
                ),
              ],
              if (store?.signatureText != null && store!.signatureText!.trim().isNotEmpty) ...[
                pw.SizedBox(height: 8),
                pw.Align(
                  alignment: pw.Alignment.centerRight,
                  child: pw.Text(
                    'For $storeName\n(${store.signatureText})',
                    textAlign: pw.TextAlign.right,
                    style: const pw.TextStyle(fontSize: 7.2),
                  ),
                ),
              ],
              pw.SizedBox(height: 8),
              pw.Center(
                child: pw.Text(
                  store?.footerNote?.trim().isNotEmpty == true
                      ? store!.footerNote!
                      : 'Thank you for shopping with us!',
                  textAlign: pw.TextAlign.center,
                  style: const pw.TextStyle(fontSize: 7.5),
                ),
              ),
            ],
          );
        },
      ),
    );
    return doc.save();
  }

  static pw.Widget _pdfRow(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: const pw.TextStyle(fontSize: 8)),
          pw.Text(value, style: const pw.TextStyle(fontSize: 8)),
        ],
      ),
    );
  }

  static Future<void> printThermalPdf(
    PosInvoice invoice,
    StoreProfile? fallbackStore,
  ) async {
    final bytes = await buildThermalPdf(invoice, fallbackStore);
    await Printing.layoutPdf(
      name: 'Bill_${invoice.invoiceNo}.pdf',
      onLayout: (_) async => bytes,
    );
  }

  static Future<void> shareThermalPdf(
    PosInvoice invoice,
    StoreProfile? fallbackStore,
  ) async {
    final bytes = await buildThermalPdf(invoice, fallbackStore);
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'Bill_${invoice.invoiceNo}.pdf',
    );
  }

  static Future<bool> shareOnWhatsApp(
    PosInvoice invoice,
    StoreProfile? fallbackStore, {
    String? overridePhone,
  }) async {
    final store = invoice.store ?? fallbackStore;
    final storeName = store?.name ?? 'BillBadshah Store';
    final lines = invoice.items
        .map(
          (i) =>
              '• ${i.productName} x${formatQtyClean(i.qty)} = ${formatInr(i.lineTotal)}',
        )
        .join('\n');

    final msg = [
      '*$storeName* — Tax Invoice',
      'Bill No: *${invoice.invoiceNo}*',
      'Date: ${_formatDate(invoice.createdAt)}',
      'Customer: ${invoice.customerName}',
      '',
      lines,
      '',
      'Total: *${formatInr(invoice.grandTotal)}* (${invoice.paymentMode})',
      if (invoice.dueAmount > 0) 'Due Balance: ${formatInr(invoice.dueAmount)}',
      'Thank you for your business!',
    ].join('\n');

    final rawPhone = (overridePhone ?? invoice.customerPhone ?? '')
        .replaceAll(RegExp(r'[^0-9]'), '');
    final phone = rawPhone.length == 10 ? '91$rawPhone' : rawPhone;
    final uri = phone.isNotEmpty
        ? Uri.parse('https://wa.me/$phone?text=${Uri.encodeComponent(msg)}')
        : Uri.parse('https://wa.me/?text=${Uri.encodeComponent(msg)}');

    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<Uint8List> buildReturnThermalPdf(
    ReturnExchangeModel rec,
    StoreProfile? fallbackStore,
  ) async {
    final store = fallbackStore;
    final storeName = store?.name ?? 'BillBadshah Store';
    final doc = pw.Document();

    String pdfInr(double amt) =>
        formatInr(amt).replaceAll('₹', 'Rs. ');

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.roll80,
        margin: const pw.EdgeInsets.all(10),
        build: (_) {
          final isRefund = rec.netAmount < 0;
          final isPayable = rec.netAmount > 0;
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Center(
                child: pw.Text(
                  storeName,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                    fontSize: 13,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              if (store?.address != null && store!.address!.trim().isNotEmpty)
                pw.Center(
                  child: pw.Text(
                    store.address!,
                    textAlign: pw.TextAlign.center,
                    style: const pw.TextStyle(fontSize: 8),
                  ),
                ),
              if (store?.phone != null && store!.phone.isNotEmpty)
                pw.Center(
                  child: pw.Text(
                    'Ph: ${store.phone}',
                    style: const pw.TextStyle(fontSize: 8),
                  ),
                ),
              pw.SizedBox(height: 4),
              pw.Center(
                child: pw.Text(
                  rec.type == 'EXCHANGE'
                      ? 'EXCHANGE / CREDIT SLIP'
                      : 'RETURN / CREDIT NOTE',
                  style: pw.TextStyle(
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              pw.Divider(thickness: 0.6),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'Ref: ${rec.returnNo}',
                    style: pw.TextStyle(
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    _formatDate(rec.createdAt),
                    style: const pw.TextStyle(fontSize: 8),
                  ),
                ],
              ),
              pw.Text(
                'Orig Bill: ${rec.originalInvoiceNo}',
                style: const pw.TextStyle(fontSize: 8),
              ),
              pw.Text(
                'Customer: ${rec.customerName}${rec.customerPhone != null && rec.customerPhone!.isNotEmpty ? " (${rec.customerPhone})" : ""}',
                style: const pw.TextStyle(fontSize: 8),
              ),
              if (rec.reason != null && rec.reason!.trim().isNotEmpty)
                pw.Text(
                  'Reason: ${rec.reason}',
                  style: const pw.TextStyle(fontSize: 8),
                ),
              pw.Divider(thickness: 0.5),
              pw.Text(
                'RETURNED ITEMS:',
                style: pw.TextStyle(
                  fontSize: 8,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              ...rec.returnedItems.map(
                (i) => pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Expanded(
                      child: pw.Text(
                        '${i.productName} x${formatQtyClean(i.qty)}',
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                    ),
                    pw.Text(
                      '-${pdfInr(i.lineTotal)}',
                      style: const pw.TextStyle(fontSize: 8),
                    ),
                  ],
                ),
              ),
              if (rec.exchangedItems.isNotEmpty) ...[
                pw.SizedBox(height: 4),
                pw.Text(
                  'EXCHANGED / NEW ITEMS:',
                  style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                ...rec.exchangedItems.map(
                  (i) => pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Expanded(
                        child: pw.Text(
                          '${i.productName} x${formatQtyClean(i.qty)}',
                          style: const pw.TextStyle(fontSize: 8),
                        ),
                      ),
                      pw.Text(
                        '+${pdfInr(i.lineTotal)}',
                        style: const pw.TextStyle(fontSize: 8),
                      ),
                    ],
                  ),
                ),
              ],
              pw.Divider(thickness: 0.6),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('Return Credit:', style: const pw.TextStyle(fontSize: 8)),
                  pw.Text(pdfInr(rec.returnTotal), style: const pw.TextStyle(fontSize: 8)),
                ],
              ),
              if (rec.exchangeTotal > 0)
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('Exchange Value:', style: const pw.TextStyle(fontSize: 8)),
                    pw.Text(pdfInr(rec.exchangeTotal), style: const pw.TextStyle(fontSize: 8)),
                  ],
                ),
              pw.SizedBox(height: 3),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    isRefund
                        ? 'NET REFUND (${rec.settlementMode}):'
                        : isPayable
                        ? 'CUSTOMER PAID (${rec.settlementMode}):'
                        : 'EVEN EXCHANGE:',
                    style: pw.TextStyle(
                      fontSize: 9.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    pdfInr(rec.netAmount.abs()),
                    style: pw.TextStyle(
                      fontSize: 9.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ],
              ),
              if (store?.signatureText != null && store!.signatureText!.trim().isNotEmpty) ...[
                pw.SizedBox(height: 8),
                pw.Align(
                  alignment: pw.Alignment.centerRight,
                  child: pw.Text(
                    'For $storeName\n(${store.signatureText})',
                    textAlign: pw.TextAlign.right,
                    style: const pw.TextStyle(fontSize: 7.2),
                  ),
                ),
              ],
              pw.SizedBox(height: 8),
              pw.Center(
                child: pw.Text(
                  'Inventory automatically updated. Thank you!',
                  textAlign: pw.TextAlign.center,
                  style: const pw.TextStyle(fontSize: 7.5),
                ),
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  static Future<void> printReturnThermalPdf(
    ReturnExchangeModel rec,
    StoreProfile? fallbackStore,
  ) async {
    final bytes = await buildReturnThermalPdf(rec, fallbackStore);
    await Printing.layoutPdf(
      name: 'Return_${rec.returnNo}.pdf',
      onLayout: (_) async => bytes,
    );
  }

  static Future<void> shareReturnThermalPdf(
    ReturnExchangeModel rec,
    StoreProfile? fallbackStore,
  ) async {
    final bytes = await buildReturnThermalPdf(rec, fallbackStore);
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'Return_${rec.returnNo}.pdf',
    );
  }
}
