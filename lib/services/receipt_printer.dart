import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/brand_config.dart';
import '../models/pos_models.dart';

class InvoiceItemSaving {
  const InvoiceItemSaving({
    required this.effectiveMrp,
    required this.mrpOff,
    required this.discountOff,
    required this.totalSaved,
  });

  final double effectiveMrp;
  final double mrpOff;
  final double discountOff;
  final double totalSaved;
}

class InvoiceSavingsSummary {
  const InvoiceSavingsSummary({
    required this.mrpTotal,
    required this.mrpSavings,
    required this.discountSavings,
    required this.totalSaved,
  });

  final double mrpTotal;
  final double mrpSavings;
  final double discountSavings;
  final double totalSaved;
}

class GstBreakupRow {
  const GstBreakupRow({
    required this.gstRate,
    required this.taxableValue,
    required this.cgst,
    required this.sgst,
    required this.netAmount,
  });

  final double gstRate;
  final double taxableValue;
  final double cgst;
  final double sgst;
  final double netAmount;
}

class GstBreakupResult {
  const GstBreakupResult({required this.rows, required this.totals});

  final List<GstBreakupRow> rows;
  final GstBreakupRow totals;
}

class ReceiptPrinter {
  static bool isGroceryStore(StoreProfile? store) {
    final code = (store?.businessCategoryCode ?? store?.category ?? '')
        .trim()
        .toUpperCase();
    return code == 'GROCERY' || code == 'GROCERY_KIRANA';
  }

  static InvoiceItemSaving computeItemSaving(
    PosInvoiceItem item,
    double invoiceSubtotal,
    double invoiceDiscountAmount,
  ) {
    final qty = item.qty > 0 ? item.qty : 1.0;
    final effectiveMrp = item.mrp > item.unitPrice ? item.mrp : item.unitPrice;
    final mrpOff = effectiveMrp > item.unitPrice
        ? (effectiveMrp - item.unitPrice) * qty
        : 0.0;
    final grossLine = item.unitPrice * qty;
    final itemDiscOff =
        item.discountPct > 0 ? grossLine * (item.discountPct / 100.0) : 0.0;
    final netPreBillDisc = grossLine - itemDiscOff;
    final billDiscShare =
        (invoiceSubtotal > 0 && invoiceDiscountAmount > 0 && netPreBillDisc > 0)
            ? invoiceDiscountAmount * (netPreBillDisc / invoiceSubtotal)
            : 0.0;
    final discountOff = itemDiscOff + billDiscShare;
    return InvoiceItemSaving(
      effectiveMrp: effectiveMrp,
      mrpOff: mrpOff,
      discountOff: discountOff,
      totalSaved: mrpOff + discountOff,
    );
  }

  static InvoiceSavingsSummary computeInvoiceSavings(PosInvoice inv) {
    double mrpTotal = 0.0;
    double mrpSavings = 0.0;
    double itemDiscSavings = 0.0;
    for (final it in inv.items) {
      final qty = it.qty > 0 ? it.qty : 1.0;
      final effectiveMrp = it.mrp > it.unitPrice ? it.mrp : it.unitPrice;
      mrpTotal += effectiveMrp * qty;
      if (effectiveMrp > it.unitPrice) {
        mrpSavings += (effectiveMrp - it.unitPrice) * qty;
      }
      if (it.discountPct > 0) {
        itemDiscSavings += (it.unitPrice * qty) * (it.discountPct / 100.0);
      }
    }
    final discountSavings =
        itemDiscSavings + (inv.discountAmount > 0 ? inv.discountAmount : 0.0);
    return InvoiceSavingsSummary(
      mrpTotal: mrpTotal,
      mrpSavings: mrpSavings,
      discountSavings: discountSavings,
      totalSaved: mrpSavings + discountSavings,
    );
  }

  static GstBreakupResult computeGroceryGstBreakup(PosInvoice inv) {
    final buckets = <double, ({double tax, double net})>{};
    double rawTaxSum = 0.0;
    double rawNetSum = 0.0;

    for (final item in inv.items) {
      final rate = item.gstRate > 0 ? item.gstRate : 0.0;
      final tax = item.taxAmount > 0 ? item.taxAmount : 0.0;
      final net = item.lineTotal > 0 ? item.lineTotal : 0.0;
      final prev = buckets[rate] ?? (tax: 0.0, net: 0.0);
      buckets[rate] = (tax: prev.tax + tax, net: prev.net + net);
      rawTaxSum += tax;
      rawNetSum += net;
    }

    final targetTax = inv.taxAmount > 0 ? inv.taxAmount : 0.0;
    final targetNet =
        (inv.grandTotal - inv.roundOff) > 0 ? (inv.grandTotal - inv.roundOff) : 0.0;
    final taxScale =
        rawTaxSum > 0.001 && targetTax > 0 ? targetTax / rawTaxSum : 1.0;
    final netScale = rawNetSum > 0.001 ? targetNet / rawNetSum : 1.0;

    final sortedKeys = buckets.keys.toList()..sort();
    final rows = <GstBreakupRow>[];
    for (final rate in sortedKeys) {
      final val = buckets[rate]!;
      if (rate <= 0 && val.net <= 0) continue;
      final scaledNet = val.net * netScale;
      final scaledTax = val.tax * taxScale;
      final cgst = scaledTax / 2.0;
      final sgst = scaledTax - cgst;
      final taxable = (scaledNet - scaledTax) > 0 ? (scaledNet - scaledTax) : 0.0;
      rows.add(
        GstBreakupRow(
          gstRate: rate,
          taxableValue: taxable,
          cgst: cgst,
          sgst: sgst,
          netAmount: scaledNet,
        ),
      );
    }

    double sumTaxable = 0.0;
    double sumCgst = 0.0;
    double sumSgst = 0.0;
    double sumNet = 0.0;
    for (final r in rows) {
      sumTaxable += r.taxableValue;
      sumCgst += r.cgst;
      sumSgst += r.sgst;
      sumNet += r.netAmount;
    }
    return GstBreakupResult(
      rows: rows,
      totals: GstBreakupRow(
        gstRate: 0,
        taxableValue: sumTaxable,
        cgst: sumCgst,
        sgst: sumSgst,
        netAmount: sumNet,
      ),
    );
  }

  static String? resolveLogoUrl(String? rawLogoUrl) {
    final clean = (rawLogoUrl ?? '').trim();
    if (clean.isEmpty) return null;
    if (clean.startsWith('data:')) return clean;
    if (clean.startsWith('//')) return 'https:$clean';
    if (clean.startsWith('/')) return '${BrandConfig.websiteUrl}$clean';
    return clean;
  }

  static Future<Uint8List?> _convertBytesToCrispBwPng(Uint8List rawBytes) async {
    try {
      final codec = await ui.instantiateImageCodec(rawBytes, targetWidth: 240);
      final frame = await codec.getNextFrame();
      final srcImg = frame.image;
      final w = srcImg.width;
      final h = srcImg.height;
      final byteData = await srcImg.toByteData(format: ui.ImageByteFormat.rawRgba);
      srcImg.dispose();
      if (byteData == null || w <= 0 || h <= 0) return null;

      final rgba = byteData.buffer.asUint8List();
      final total = w * h;
      int opaqueCount = 0;
      int darkOpaqueCount = 0;
      double opaqueLumSum = 0.0;

      for (int i = 0; i < total; i++) {
        final idx = i * 4;
        final a = rgba[idx + 3];
        if (a > 35) {
          final lum = 0.299 * rgba[idx] + 0.587 * rgba[idx + 1] + 0.114 * rgba[idx + 2];
          opaqueCount++;
          opaqueLumSum += lum;
          if (lum < 180) darkOpaqueCount++;
        }
      }
      final isTransparentLightInk = opaqueCount > 8 &&
          opaqueCount < total * 0.92 &&
          darkOpaqueCount < (opaqueCount * 0.08).clamp(6, opaqueCount) &&
          (opaqueLumSum / opaqueCount) > 195;

      final lums = Float64List(total);
      double minLum = 255.0;
      double maxLum = 0.0;
      for (int i = 0; i < total; i++) {
        final idx = i * 4;
        final alpha = rgba[idx + 3] / 255.0;
        double rawLum = 0.299 * rgba[idx] + 0.587 * rgba[idx + 1] + 0.114 * rgba[idx + 2];
        if (isTransparentLightInk && alpha > 0.12) {
          rawLum = (255.0 - rawLum).clamp(0.0, 255.0);
        }
        final compLum = rawLum * alpha + 255.0 * (1.0 - alpha);
        lums[i] = compLum;
        if (compLum < minLum) minLum = compLum;
        if (compLum > maxLum) maxLum = compLum;
      }
      final span = maxLum - minLum;
      if (span > 12.0) {
        for (int i = 0; i < total; i++) {
          lums[i] = (((lums[i] - minLum) / span) * 255.0).clamp(0.0, 255.0);
        }
      }

      final bwPixels = Uint8List(total * 4);
      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final i = y * w + x;
          final oldVal = lums[i];
          final int newVal = oldVal < 155.0 ? 0 : 255;
          final err = oldVal - newVal;
          if (x + 1 < w) lums[i + 1] += err * (7.0 / 16.0);
          if (y + 1 < h) {
            if (x > 0) lums[i + w - 1] += err * (3.0 / 16.0);
            lums[i + w] += err * (5.0 / 16.0);
            if (x + 1 < w) lums[i + w + 1] += err * (1.0 / 16.0);
          }
          final idx = i * 4;
          bwPixels[idx] = newVal;
          bwPixels[idx + 1] = newVal;
          bwPixels[idx + 2] = newVal;
          bwPixels[idx + 3] = 255;
        }
      }

      final completer = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        bwPixels,
        w,
        h,
        ui.PixelFormat.rgba8888,
        completer.complete,
      );
      final outImg = await completer.future;
      final pngData = await outImg.toByteData(format: ui.ImageByteFormat.png);
      outImg.dispose();
      return pngData?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  static Future<pw.MemoryImage?> _tryLoadLogo(String? rawLogoUrl) async {
    final clean = resolveLogoUrl(rawLogoUrl);
    if (clean == null || clean.isEmpty) return null;
    try {
      Uint8List? rawBytes;
      if (clean.startsWith('data:image/') && clean.contains(';base64,')) {
        final b64 = clean.split(';base64,').last;
        rawBytes = base64Decode(b64);
      } else if (clean.startsWith('http://') || clean.startsWith('https://')) {
        final res = await http
            .get(Uri.parse(clean))
            .timeout(const Duration(seconds: 4));
        if (res.statusCode >= 200 && res.statusCode < 300 && res.bodyBytes.isNotEmpty) {
          rawBytes = res.bodyBytes;
        }
      }
      if (rawBytes == null || rawBytes.isEmpty) return null;
      final bwPng = await _convertBytesToCrispBwPng(rawBytes);
      return pw.MemoryImage(bwPng ?? rawBytes);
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
    StoreProfile? fallbackStore, {
    bool is58mm = false,
  }) async {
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
    final isGrocery = isGroceryStore(store);
    final savings = computeInvoiceSavings(invoice);
    doc.addPage(
      pw.Page(
        pageFormat: is58mm ? PdfPageFormat.roll57 : PdfPageFormat.roll80,
        margin: pw.EdgeInsets.all(is58mm ? 6 : 10),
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
                    '${isGrocery ? "GST NO. :" : "GSTIN:"} ${store.gstin}',
                    style: pw.TextStyle(
                      fontSize: 8,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
              if (isGrocery) ...[
                pw.SizedBox(height: 3),
                pw.Center(
                  child: pw.Text(
                    isEstimate ? 'ESTIMATE / QUOTATION' : 'TAX INVOICE',
                    style: pw.TextStyle(
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
              ],
              pw.SizedBox(height: 4),
              pw.Divider(thickness: 0.6),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'Bill No: ${invoice.invoiceNo}',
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
              if (isGrocery) ...[
                pw.Row(
                  children: [
                    pw.Expanded(
                      flex: 4,
                      child: pw.Text(
                        'Particulars',
                        style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold),
                      ),
                    ),
                    pw.Expanded(
                      flex: 2,
                      child: pw.Text(
                        'Qty',
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold),
                      ),
                    ),
                    pw.Expanded(
                      flex: 2,
                      child: pw.Text(
                        'MRP',
                        textAlign: pw.TextAlign.right,
                        style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold),
                      ),
                    ),
                    pw.Expanded(
                      flex: 2,
                      child: pw.Text(
                        'Rate',
                        textAlign: pw.TextAlign.right,
                        style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold),
                      ),
                    ),
                    pw.Expanded(
                      flex: 2,
                      child: pw.Text(
                        'Amt',
                        textAlign: pw.TextAlign.right,
                        style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 3),
                ...invoice.items.map((item) {
                  final itSav = computeItemSaving(
                    item,
                    invoice.subtotal,
                    invoice.discountAmount,
                  );
                  return pw.Padding(
                    padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          item.productName.toUpperCase(),
                          style: pw.TextStyle(
                            fontSize: 7.5,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.Row(
                          children: [
                            pw.Expanded(flex: 4, child: pw.SizedBox()),
                            pw.Expanded(
                              flex: 2,
                              child: pw.Text(
                                formatQtyClean(item.qty),
                                textAlign: pw.TextAlign.center,
                                style: const pw.TextStyle(fontSize: 7.5),
                              ),
                            ),
                            pw.Expanded(
                              flex: 2,
                              child: pw.Text(
                                itSav.effectiveMrp.toStringAsFixed(1),
                                textAlign: pw.TextAlign.right,
                                style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
                              ),
                            ),
                            pw.Expanded(
                              flex: 2,
                              child: pw.Text(
                                item.unitPrice.toStringAsFixed(2),
                                textAlign: pw.TextAlign.right,
                                style: const pw.TextStyle(fontSize: 7.5),
                              ),
                            ),
                            pw.Expanded(
                              flex: 2,
                              child: pw.Text(
                                item.lineTotal.toStringAsFixed(2),
                                textAlign: pw.TextAlign.right,
                                style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                        if (itSav.totalSaved > 0.01)
                          pw.Text(
                            'Saved Rs.${itSav.totalSaved.toStringAsFixed(2)}',
                            style: pw.TextStyle(
                              fontSize: 6.8,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                      ],
                    ),
                  );
                }),
                pw.Divider(thickness: 0.6),
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      flex: 5,
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text('Tot Items/Qty', style: const pw.TextStyle(fontSize: 7.5)),
                          pw.Text(
                            '${invoice.items.length} / ${invoice.items.fold<double>(0.0, (s, i) => s + i.qty).toStringAsFixed(3)}',
                            style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                    pw.Expanded(
                      flex: 7,
                      child: pw.Column(
                        children: [
                          _pdfRow('Amount In MRP :', savings.mrpTotal.toStringAsFixed(2)),
                          if (invoice.discountAmount > 0)
                            _pdfRow('Discount :', '-${invoice.discountAmount.toStringAsFixed(2)}'),
                          _pdfRow('Other Chrg. :', invoice.roundOff.toStringAsFixed(2)),
                          pw.Divider(thickness: 0.6),
                          pw.Row(
                            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                            children: [
                              pw.Text(
                                'Net Amt :',
                                style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
                              ),
                              pw.Text(
                                invoice.grandTotal.toStringAsFixed(2),
                                style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                pw.Divider(thickness: 0.6),
                pw.Text(
                  'Payment Details :',
                  style: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold),
                ),
                _pdfRow('Cash: ${invoice.cashPaid.toStringAsFixed(2)}', 'UPI: ${invoice.upiPaid.toStringAsFixed(2)}'),
                _pdfRow('Bill Amt: ${invoice.grandTotal.toStringAsFixed(2)}', 'Card: ${invoice.cardPaid.toStringAsFixed(2)}'),
                if (invoice.dueAmount > 0)
                  _pdfRow('Due Balance', 'Rs.${invoice.dueAmount.toStringAsFixed(2)}'),
                if (savings.totalSaved > 0.01) ...[
                  pw.Divider(thickness: 0.6),
                  pw.Center(
                    child: pw.Text(
                      'YOU HAVE SAVED Rs. ${savings.totalSaved.toStringAsFixed(2)}',
                      textAlign: pw.TextAlign.center,
                      style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
                    ),
                  ),
                  pw.Center(
                    child: pw.Text(
                      savings.mrpSavings > 0.01 && savings.discountSavings > 0.01
                          ? '(MRP Off Rs.${savings.mrpSavings.toStringAsFixed(2)} + Disc Rs.${savings.discountSavings.toStringAsFixed(2)})'
                          : '(Aapki Kul Bachat)',
                      style: const pw.TextStyle(fontSize: 6.8),
                    ),
                  ),
                ],
                ...(() {
                  final gst = computeGroceryGstBreakup(invoice);
                  if (gst.rows.isEmpty || invoice.taxAmount <= 0) return <pw.Widget>[];
                  return <pw.Widget>[
                    pw.Divider(thickness: 0.6),
                    pw.Center(
                      child: pw.Text(
                        '==== GST BREAKUP (${store?.taxInclusive == true ? "INCLUSIVE" : "EXCLUSIVE"}) ====',
                        style: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold),
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Row(
                      children: [
                        pw.Expanded(flex: 2, child: pw.Text('GST%', style: pw.TextStyle(fontSize: 6.8, fontWeight: pw.FontWeight.bold))),
                        pw.Expanded(flex: 3, child: pw.Text('Taxable', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 6.8, fontWeight: pw.FontWeight.bold))),
                        pw.Expanded(flex: 2, child: pw.Text('CGST', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 6.8, fontWeight: pw.FontWeight.bold))),
                        pw.Expanded(flex: 2, child: pw.Text('SGST', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 6.8, fontWeight: pw.FontWeight.bold))),
                        pw.Expanded(flex: 3, child: pw.Text('NET', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 6.8, fontWeight: pw.FontWeight.bold))),
                      ],
                    ),
                    ...gst.rows.map(
                      (r) => pw.Row(
                        children: [
                          pw.Expanded(flex: 2, child: pw.Text('${r.gstRate.toStringAsFixed(0)}%', style: const pw.TextStyle(fontSize: 6.8))),
                          pw.Expanded(flex: 3, child: pw.Text(r.taxableValue.toStringAsFixed(2), textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 6.8))),
                          pw.Expanded(flex: 2, child: pw.Text(r.cgst.toStringAsFixed(2), textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 6.8))),
                          pw.Expanded(flex: 2, child: pw.Text(r.sgst.toStringAsFixed(2), textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 6.8))),
                          pw.Expanded(flex: 3, child: pw.Text(r.netAmount.toStringAsFixed(2), textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 6.8))),
                        ],
                      ),
                    ),
                    pw.Divider(thickness: 0.4),
                    pw.Row(
                      children: [
                        pw.Expanded(flex: 2, child: pw.Text('NET', style: pw.TextStyle(fontSize: 6.8, fontWeight: pw.FontWeight.bold))),
                        pw.Expanded(flex: 3, child: pw.Text(gst.totals.taxableValue.toStringAsFixed(2), textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 6.8, fontWeight: pw.FontWeight.bold))),
                        pw.Expanded(flex: 2, child: pw.Text(gst.totals.cgst.toStringAsFixed(2), textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 6.8, fontWeight: pw.FontWeight.bold))),
                        pw.Expanded(flex: 2, child: pw.Text(gst.totals.sgst.toStringAsFixed(2), textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 6.8, fontWeight: pw.FontWeight.bold))),
                        pw.Expanded(flex: 3, child: pw.Text(gst.totals.netAmount.toStringAsFixed(2), textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 6.8, fontWeight: pw.FontWeight.bold))),
                      ],
                    ),
                  ];
                })(),
              ] else ...[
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
              ],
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
                  isGrocery
                      ? '*** Thank You!! Visit Again!! ***'
                      : store?.footerNote?.trim().isNotEmpty == true
                          ? store!.footerNote!
                          : 'Thank you for shopping with us!',
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                    fontSize: 7.5,
                    fontWeight: isGrocery ? pw.FontWeight.bold : pw.FontWeight.normal,
                  ),
                ),
              ),
              if (isGrocery) ...[
                pw.SizedBox(height: 4),
                pw.Text(
                  'Terms & Condition :-',
                  style: pw.TextStyle(fontSize: 6.8, fontWeight: pw.FontWeight.bold),
                ),
                pw.Text(
                  store?.footerNote?.trim().isNotEmpty == true
                      ? store!.footerNote!
                      : 'Goods once purchased can be exchanged/returned along with original invoice as per store policy.',
                  style: const pw.TextStyle(fontSize: 6.5),
                ),
              ],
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
    StoreProfile? fallbackStore, {
    bool is58mm = false,
  }) async {
    final bytes = await buildThermalPdf(
      invoice,
      fallbackStore,
      is58mm: is58mm,
    );
    await Printing.layoutPdf(
      name: 'Bill_${invoice.invoiceNo}.pdf',
      onLayout: (_) async => bytes,
    );
  }

  static Future<void> shareThermalPdf(
    PosInvoice invoice,
    StoreProfile? fallbackStore, {
    bool is58mm = false,
  }) async {
    final bytes = await buildThermalPdf(
      invoice,
      fallbackStore,
      is58mm: is58mm,
    );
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
    final isGrocery = isGroceryStore(store);
    final savings = computeInvoiceSavings(invoice);
    final lines = invoice.items.map((i) {
      final base =
          '• ${i.productName} x${formatQtyClean(i.qty)} = ${formatInr(i.lineTotal)}';
      if (!isGrocery) return base;
      final itSav = computeItemSaving(
        i,
        invoice.subtotal,
        invoice.discountAmount,
      );
      if (itSav.totalSaved <= 0.01) return base;
      final mrpText = itSav.mrpOff > 0.01
          ? 'MRP ${formatInr(itSav.effectiveMrp)}, '
          : '';
      return '$base (${mrpText}Saved ${formatInr(itSav.totalSaved)})';
    }).join('\n');

    final msg = [
      '*$storeName* — Tax Invoice',
      'Bill No: *${invoice.invoiceNo}*',
      'Date: ${_formatDate(invoice.createdAt)}',
      'Customer: ${invoice.customerName}',
      '',
      lines,
      '',
      'Total: *${formatInr(invoice.grandTotal)}* (${invoice.paymentMode})',
      if (isGrocery && savings.totalSaved > 0.01) ...[
        '*YOU SAVED ${formatInr(savings.totalSaved)} ON THIS BILL!* (Aapki Kul Bachat)',
        if (savings.mrpSavings > 0.01 || savings.discountSavings > 0.01)
          [
            if (savings.mrpSavings > 0.01)
              'MRP Off: ${formatInr(savings.mrpSavings)}',
            if (savings.discountSavings > 0.01)
              'Discount: ${formatInr(savings.discountSavings)}',
          ].join(' • '),
      ],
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
    StoreProfile? fallbackStore, {
    bool is58mm = false,
  }) async {
    final store = fallbackStore;
    final storeName = store?.name ?? 'BillBadshah Store';
    final doc = pw.Document();

    String pdfInr(double amt) =>
        formatInr(amt).replaceAll('₹', 'Rs. ');

    doc.addPage(
      pw.Page(
        pageFormat: is58mm ? PdfPageFormat.roll57 : PdfPageFormat.roll80,
        margin: pw.EdgeInsets.all(is58mm ? 6 : 10),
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
