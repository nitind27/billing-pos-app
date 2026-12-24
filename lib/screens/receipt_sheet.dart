import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/pos_models.dart';
import '../services/receipt_printer.dart';
import '../theme/pos_theme.dart';

class ReceiptSheet extends StatefulWidget {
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
  State<ReceiptSheet> createState() => _ReceiptSheetState();
}

class _ReceiptSheetState extends State<ReceiptSheet> {
  final _phoneController = TextEditingController();
  bool _printing = false;

  @override
  void initState() {
    super.initState();
    _phoneController.text = widget.invoice.customerPhone ?? '';
  }

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _printBill() async {
    setState(() => _printing = true);
    try {
      await ReceiptPrinter.printThermalPdf(
        widget.invoice,
        widget.fallbackStore,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open Android print dialog.')),
        );
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _sharePdf() async {
    setState(() => _printing = true);
    try {
      await ReceiptPrinter.shareThermalPdf(
        widget.invoice,
        widget.fallbackStore,
      );
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _shareWhatsApp() async {
    final ok = await ReceiptPrinter.shareOnWhatsApp(
      widget.invoice,
      widget.fallbackStore,
      overridePhone: _phoneController.text.trim(),
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('WhatsApp app not available to launch.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final inv = widget.invoice;
    final store = inv.store ?? widget.fallbackStore;
    final storeName = store?.name ?? 'BillBadshah Store';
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
                    const Icon(
                      Icons.receipt_long_rounded,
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
                            '80mm Thermal Receipt • ${inv.paymentMode}',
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
                      icon: const Icon(Icons.close, color: Colors.white70),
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
                                'GSTIN: ${store.gstin}',
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            const Divider(height: 18),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Bill: ${inv.invoiceNo}',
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
                            ...inv.items.map(
                              (item) => Padding(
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
                              ),
                            ),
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
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                        labelText: 'Customer WhatsApp Mobile',
                        hintText: '10-digit mobile number',
                        prefixIcon: const Icon(Icons.phone_outlined),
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
                            onPressed: _printing ? null : _printBill,
                            icon: const Icon(Icons.print_rounded, size: 18),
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
                            onPressed: _shareWhatsApp,
                            icon: const Icon(Icons.chat_rounded, size: 18),
                            label: const Text(
                              'WhatsApp',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _printing ? null : _sharePdf,
                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                        label: const Text('Share 80mm PDF'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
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
