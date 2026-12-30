import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/pos_models.dart';
import '../services/stock_export_service.dart';
import '../theme/pos_theme.dart';
import '../widgets/app_icon.dart';

class BarcodeLabelController extends GetxController {
  BarcodeLabelController({
    required this.store,
    this.product,
  });

  final StoreProfile? store;
  final PosProduct? product;

  late final TextEditingController nameCtrl;
  late final TextEditingController barcodeCtrl;
  late final TextEditingController priceCtrl;
  late final TextEditingController mrpCtrl;
  int copies = 6;
  BarcodeSheetLayout layout = BarcodeSheetLayout.a4Grid;
  bool busy = false;

  @override
  void onInit() {
    super.onInit();
    final p = product;
    nameCtrl = TextEditingController(text: p?.name ?? 'Custom Store Item');
    barcodeCtrl = TextEditingController(
      text: (p?.barcode.trim().isNotEmpty ?? false)
          ? p!.barcode.trim()
          : StockExportService.generateEan13Barcode('890'),
    );
    priceCtrl = TextEditingController(
      text: p != null ? p.sellingPrice.toStringAsFixed(0) : '199',
    );
    mrpCtrl = TextEditingController(
      text: p != null ? p.mrp.toStringAsFixed(0) : '249',
    );
  }

  @override
  void onClose() {
    nameCtrl.dispose();
    barcodeCtrl.dispose();
    priceCtrl.dispose();
    mrpCtrl.dispose();
    super.onClose();
  }

  void generateNewBarcode() {
    barcodeCtrl.text = StockExportService.generateEan13Barcode('890');
    update();
  }

  void setLayout(BarcodeSheetLayout value) {
    layout = value;
    update();
  }

  void setCopies(int value) {
    copies = value;
    update();
  }

  Future<void> export({required bool shareOnly}) async {
    busy = true;
    update();
    try {
      final barcode = barcodeCtrl.text.trim().isEmpty
          ? StockExportService.generateEan13Barcode('890')
          : barcodeCtrl.text.trim();
      final bytes = await StockExportService.buildBarcodeLabelsPdf(
        store: store,
        productName: nameCtrl.text.trim().isEmpty
            ? 'Item'
            : nameCtrl.text.trim(),
        barcodeValue: barcode,
        sellingPrice: double.tryParse(priceCtrl.text.trim()) ?? 0,
        mrp: double.tryParse(mrpCtrl.text.trim()) ?? 0,
        variantLabel: product?.packSize ?? product?.size,
        copies: copies,
        layout: layout,
      );
      if (shareOnly) {
        await Printing.sharePdf(
          bytes: bytes,
          filename: 'barcode-$barcode.pdf',
        );
      } else {
        await Printing.layoutPdf(
          name: 'Barcode Labels $barcode',
          onLayout: (_) async => bytes,
        );
      }
    } finally {
      busy = false;
      if (!isClosed) update();
    }
  }
}

class BarcodeLabelSheet extends StatelessWidget {
  const BarcodeLabelSheet({
    super.key,
    required this.store,
    this.product,
  });

  final StoreProfile? store;
  final PosProduct? product;

  static Future<void> show(
    BuildContext context, {
    required StoreProfile? store,
    PosProduct? product,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BarcodeLabelSheet(store: store, product: product),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<BarcodeLabelController>(
      global: false,
      init: BarcodeLabelController(store: store, product: product),
      builder: (c) {
        final code = c.barcodeCtrl.text.trim().isEmpty
            ? '8901234567890'
            : c.barcodeCtrl.text.trim();
        final price = double.tryParse(c.priceCtrl.text.trim()) ?? 0;
        final mrp = double.tryParse(c.mrpCtrl.text.trim()) ?? 0;

        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          padding: EdgeInsets.fromLTRB(
            18,
            14,
            18,
            MediaQuery.of(context).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const AppIcon(
                      HugeIcons.strokeRoundedQrCode,
                      color: PosTheme.primary,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Barcode Label & Sticker Studio',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const AppIcon(HugeIcons.strokeRoundedCancel01),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Live Label Preview Card
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: PosTheme.bg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: PosTheme.border),
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: PosTheme.border),
                    ),
                    child: Column(
                      children: [
                        Text(
                          (store?.name ?? 'VASTRA BILL STORE').toUpperCase(),
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1,
                            color: PosTheme.muted,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          c.nameCtrl.text.trim().isEmpty
                              ? 'Product Name'
                              : c.nameCtrl.text.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (mrp > price) ...[
                              Text(
                                'MRP ${formatInr(mrp)}  ',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: PosTheme.muted,
                                  decoration: TextDecoration.lineThrough,
                                ),
                              ),
                            ],
                            Text(
                              formatInr(price),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 54,
                          width: 220,
                          child: CustomPaint(
                            painter: _Code128Painter(code),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          code,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: c.barcodeCtrl,
                        onChanged: (_) => c.update(),
                        decoration: const InputDecoration(
                          labelText: 'Barcode Value',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: PosTheme.ink,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 13,
                        ),
                      ),
                      onPressed: c.generateNewBarcode,
                      icon: const AppIcon(
                        HugeIcons.strokeRoundedSparkles,
                        size: 16,
                      ),
                      label: const Text('New EAN-13'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: c.nameCtrl,
                        onChanged: (_) => c.update(),
                        decoration: const InputDecoration(
                          labelText: 'Label Product Name',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: c.priceCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => c.update(),
                        decoration: const InputDecoration(
                          labelText: 'Price ₹',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SegmentedButton<BarcodeSheetLayout>(
                  segments: const [
                    ButtonSegment(
                      value: BarcodeSheetLayout.a4Grid,
                      label: Text('A4 Sticker Grid'),
                    ),
                    ButtonSegment(
                      value: BarcodeSheetLayout.thermalRoll,
                      label: Text('Thermal Label Roll'),
                    ),
                  ],
                  selected: {c.layout},
                  onSelectionChanged: (v) => c.setLayout(v.first),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  children: [1, 4, 6, 12, 24]
                      .map(
                        (count) => ChoiceChip(
                          label: Text('$count Labels'),
                          selected: c.copies == count,
                          onSelected: (_) => c.setCopies(count),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                        onPressed: c.busy
                            ? null
                            : () => c.export(shareOnly: true),
                        icon: const AppIcon(
                          HugeIcons.strokeRoundedShare01,
                          size: 18,
                        ),
                        label: const Text(
                          'Share PDF',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: PosTheme.emerald,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                        onPressed: c.busy
                            ? null
                            : () => c.export(shareOnly: false),
                        icon: const AppIcon(
                          HugeIcons.strokeRoundedPrinter,
                          size: 18,
                        ),
                        label: Text(
                          c.busy ? 'Generating...' : 'Print ${c.copies} Labels',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Code128Painter extends CustomPainter {
  _Code128Painter(this.value);
  final String value;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = PosTheme.ink;
    final bars = pw.Barcode.code128().make(
      value,
      width: size.width,
      height: size.height,
    );
    for (final el in bars) {
      if (el is pw.BarcodeBar && el.black) {
        canvas.drawRect(
          Rect.fromLTWH(el.left, el.top, el.width, el.height),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Code128Painter old) => old.value != value;
}
