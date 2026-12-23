import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/pos_models.dart';
import '../services/stock_export_service.dart';
import '../theme/pos_theme.dart';

class BarcodeLabelSheet extends StatefulWidget {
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
  State<BarcodeLabelSheet> createState() => _BarcodeLabelSheetState();
}

class _BarcodeLabelSheetState extends State<BarcodeLabelSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _barcodeCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _mrpCtrl;
  int _copies = 6;
  BarcodeSheetLayout _layout = BarcodeSheetLayout.a4Grid;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    _nameCtrl = TextEditingController(text: p?.name ?? 'Custom Store Item');
    _barcodeCtrl = TextEditingController(
      text: (p?.barcode.trim().isNotEmpty ?? false)
          ? p!.barcode.trim()
          : StockExportService.generateEan13Barcode('890'),
    );
    _priceCtrl = TextEditingController(
      text: p != null ? p.sellingPrice.toStringAsFixed(0) : '199',
    );
    _mrpCtrl = TextEditingController(
      text: p != null ? p.mrp.toStringAsFixed(0) : '249',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _barcodeCtrl.dispose();
    _priceCtrl.dispose();
    _mrpCtrl.dispose();
    super.dispose();
  }

  Future<void> _export({required bool shareOnly}) async {
    setState(() => _busy = true);
    try {
      final barcode = _barcodeCtrl.text.trim().isEmpty
          ? StockExportService.generateEan13Barcode('890')
          : _barcodeCtrl.text.trim();
      final bytes = await StockExportService.buildBarcodeLabelsPdf(
        store: widget.store,
        productName:
            _nameCtrl.text.trim().isEmpty ? 'Item' : _nameCtrl.text.trim(),
        barcodeValue: barcode,
        sellingPrice: double.tryParse(_priceCtrl.text.trim()) ?? 0,
        mrp: double.tryParse(_mrpCtrl.text.trim()) ?? 0,
        variantLabel: widget.product?.packSize ?? widget.product?.size,
        copies: _copies,
        layout: _layout,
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
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final code = _barcodeCtrl.text.trim().isEmpty
        ? '8901234567890'
        : _barcodeCtrl.text.trim();
    final price = double.tryParse(_priceCtrl.text.trim()) ?? 0;
    final mrp = double.tryParse(_mrpCtrl.text.trim()) ?? 0;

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
                const Icon(Icons.qr_code_2_rounded, color: PosTheme.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Barcode Label & Sticker Studio',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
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
                      (widget.store?.name ?? 'VASTRA BILL STORE').toUpperCase(),
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                        color: PosTheme.muted,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _nameCtrl.text.trim().isEmpty
                          ? 'Product Name'
                          : _nameCtrl.text.trim(),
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
                    controller: _barcodeCtrl,
                    onChanged: (_) => setState(() {}),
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
                  onPressed: () {
                    setState(() {
                      _barcodeCtrl.text =
                          StockExportService.generateEan13Barcode('890');
                    });
                  },
                  icon: const Icon(Icons.auto_awesome_rounded, size: 16),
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
                    controller: _nameCtrl,
                    onChanged: (_) => setState(() {}),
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
                    controller: _priceCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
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
              selected: {_layout},
              onSelectionChanged: (v) => setState(() => _layout = v.first),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              children: [1, 4, 6, 12, 24]
                  .map(
                    (c) => ChoiceChip(
                      label: Text('$c Labels'),
                      selected: _copies == c,
                      onSelected: (_) => setState(() => _copies = c),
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
                    onPressed: _busy ? null : () => _export(shareOnly: true),
                    icon: const Icon(Icons.share_rounded, size: 18),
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
                    onPressed: _busy ? null : () => _export(shareOnly: false),
                    icon: const Icon(Icons.print_rounded, size: 18),
                    label: Text(
                      _busy ? 'Generating...' : 'Print $_copies Labels',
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
