import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/pos_models.dart';

enum BarcodeSheetLayout { a4Grid, thermalRoll }

class StockExportService {
  /// Generates a valid 13-digit EAN-13 barcode with modulo-10 check digit.
  static String generateEan13Barcode([String prefix = '890']) {
    final cleanPrefix =
        prefix.replaceAll(RegExp(r'\D'), '').padRight(3, '8').substring(0, 3);
    final rand = math.Random();
    final buf = StringBuffer(cleanPrefix);
    while (buf.length < 12) {
      buf.write(rand.nextInt(10));
    }
    final body = buf.toString();
    var sum = 0;
    for (var i = 0; i < 12; i++) {
      final d = int.parse(body[i]);
      sum += i.isEven ? d : d * 3;
    }
    final check = (10 - (sum % 10)) % 10;
    return '$body$check';
  }

  static String _csvCell(Object? value) {
    final raw = value?.toString() ?? '';
    if (raw.contains(',') ||
        raw.contains('"') ||
        raw.contains('\n') ||
        raw.contains('\r')) {
      return '"${raw.replaceAll('"', '""')}"';
    }
    return raw;
  }

  static String buildStockCsv(List<PosProduct> products) {
    const headers = [
      'Product Name',
      'SKU',
      'Barcode',
      'Category',
      'Brand',
      'Pack / Size',
      'Unit',
      'GST %',
      'Cost Price',
      'MRP',
      'Selling Price',
      'Stock Qty',
      'Low Alert',
      'Stock Value',
      'Status',
    ];

    final lines = <String>[headers.map(_csvCell).join(',')];
    for (final p in products) {
      final value = (p.stockQty * p.sellingPrice).toStringAsFixed(2);
      final status =
          p.isOutOfStock ? 'OUT_OF_STOCK' : (p.isLowStock ? 'LOW_STOCK' : 'IN_STOCK');
      lines.add(
        [
          p.name,
          p.sku,
          '="${p.barcode}"',
          p.category,
          p.brand ?? '',
          p.packSize ?? p.size ?? '',
          p.unit,
          p.gstRate,
          p.costPrice,
          p.mrp,
          p.sellingPrice,
          p.stockQty,
          p.lowStockAt,
          value,
          status,
        ].map(_csvCell).join(','),
      );
    }
    return '\uFEFF${lines.join('\r\n')}';
  }

  static Future<String?> exportCsvToDeviceAndClipboard(
    StoreProfile? store,
    List<PosProduct> products,
  ) async {
    final csv = buildStockCsv(products);
    await Clipboard.setData(ClipboardData(text: csv));

    final slug = (store?.name ?? 'store')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final stamp = DateTime.now().toIso8601String().sliceSafe(0, 10);
    final fileName = '${slug.isEmpty ? 'store' : slug}-stock-sheet-$stamp.csv';

    final candidates = <String>[
      '/storage/emulated/0/Download/$fileName',
      '${Directory.systemTemp.path}/$fileName',
    ];
    for (final path in candidates) {
      try {
        final file = File(path);
        await file.writeAsString(csv, flush: true);
        return file.path;
      } catch (_) {
        // Fallback to temp directory if Download is scoped
      }
    }
    return null;
  }

  static Future<Uint8List> buildStockReportPdf(
    StoreProfile? store,
    List<PosProduct> products,
  ) async {
    final storeName = store?.name ?? 'BillBadshah Store';
    final now = DateTime.now();
    final dateStr =
        '${now.day.toString().padLeft(2, '0')}-${now.month.toString().padLeft(2, '0')}-${now.year} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    var totalQty = 0.0;
    var totalVal = 0.0;
    for (final p in products) {
      totalQty += p.stockQty;
      totalVal += p.stockQty * p.sellingPrice;
    }

    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(20),
        header: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  '$storeName — Stock Inventory Sheet',
                  style: pw.TextStyle(
                    fontSize: 15,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.Text(
                  'Generated: $dateStr',
                  style: const pw.TextStyle(fontSize: 9),
                ),
              ],
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'Total SKUs: ${products.length}  |  Total Units: ${formatQtyClean(totalQty)}  |  Stock Value: Rs. ${totalVal.toStringAsFixed(2)}',
              style: const pw.TextStyle(fontSize: 10),
            ),
            pw.SizedBox(height: 8),
            pw.Divider(thickness: 0.8),
          ],
        ),
        build: (_) => [
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              fontSize: 8.5,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColor.fromInt(0xFF0F172A),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 5,
              vertical: 4,
            ),
            headers: [
              '#',
              'Product Name',
              'Barcode',
              'Category',
              'MRP',
              'Rate',
              'Qty',
              'Value',
            ],
            data: List.generate(products.length, (idx) {
              final p = products[idx];
              final val = p.stockQty * p.sellingPrice;
              return [
                '${idx + 1}',
                p.name,
                p.barcode,
                p.category,
                p.mrp.toStringAsFixed(0),
                p.sellingPrice.toStringAsFixed(2),
                '${formatQtyClean(p.stockQty)} ${p.unit}',
                val.toStringAsFixed(2),
              ];
            }),
          ),
        ],
      ),
    );
    return doc.save();
  }

  static Future<void> printOrShareStockPdf({
    required StoreProfile? store,
    required List<PosProduct> products,
    required bool shareOnly,
  }) async {
    final bytes = await buildStockReportPdf(store, products);
    final stamp = DateTime.now().toIso8601String().sliceSafe(0, 10);
    if (shareOnly) {
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'stock-sheet-$stamp.pdf',
      );
    } else {
      await Printing.layoutPdf(
        name: 'Stock Sheet $stamp',
        onLayout: (_) async => bytes,
      );
    }
  }

  static Future<Uint8List> buildBarcodeLabelsPdf({
    required StoreProfile? store,
    required String productName,
    required String barcodeValue,
    required double sellingPrice,
    required double mrp,
    String? variantLabel,
    required int copies,
    required BarcodeSheetLayout layout,
  }) async {
    final storeName = (store?.name ?? 'VASTRA BILL').toUpperCase();
    final safeCode = barcodeValue.trim().isEmpty
        ? generateEan13Barcode('890')
        : barcodeValue.trim();
    final safeCopies = copies.clamp(1, 60);
    final doc = pw.Document();

    pw.Widget buildTag(pw.EdgeInsets padding) {
      return pw.Container(
        padding: padding,
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: PdfColors.grey500, width: 0.6),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
        ),
        child: pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Text(
              storeName,
              maxLines: 1,
              style: pw.TextStyle(
                fontSize: 7.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.grey800,
              ),
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              productName,
              maxLines: 1,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
            ),
            if (variantLabel != null && variantLabel.trim().isNotEmpty)
              pw.Text(
                variantLabel.trim(),
                maxLines: 1,
                style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
              ),
            pw.SizedBox(height: 3),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              children: [
                if (mrp > sellingPrice) ...[
                  pw.Text(
                    'MRP Rs.${mrp.toStringAsFixed(0)}  ',
                    style: const pw.TextStyle(
                      fontSize: 7.5,
                      decoration: pw.TextDecoration.lineThrough,
                      color: PdfColors.grey600,
                    ),
                  ),
                ],
                pw.Text(
                  'Rs. ${sellingPrice.toStringAsFixed(sellingPrice == sellingPrice.roundToDouble() ? 0 : 2)}',
                  style: pw.TextStyle(
                    fontSize: 10.5,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 4),
            pw.BarcodeWidget(
              barcode: pw.Barcode.code128(),
              data: safeCode,
              width: 125,
              height: 34,
              drawText: true,
              textStyle: const pw.TextStyle(fontSize: 7.5),
            ),
          ],
        ),
      );
    }

    if (layout == BarcodeSheetLayout.thermalRoll) {
      const tagPage = PdfPageFormat(
        52 * PdfPageFormat.mm,
        32 * PdfPageFormat.mm,
        marginAll: 2 * PdfPageFormat.mm,
      );
      for (var i = 0; i < safeCopies; i++) {
        doc.addPage(
          pw.Page(
            pageFormat: tagPage,
            build: (_) => pw.Center(
              child: buildTag(const pw.EdgeInsets.all(4)),
            ),
          ),
        );
      }
    } else {
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(14),
          build: (_) => [
            pw.GridView(
              crossAxisCount: 3,
              childAspectRatio: 1.48,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              children: List.generate(
                safeCopies,
                (_) => buildTag(const pw.EdgeInsets.all(7)),
              ),
            ),
          ],
        ),
      );
    }
    return doc.save();
  }
}

extension _SliceSafe on String {
  String sliceSafe(int start, int end) {
    final s = start.clamp(0, length);
    final e = end.clamp(s, length);
    return substring(s, e);
  }
}
