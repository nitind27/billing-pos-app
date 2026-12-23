import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/customer_models.dart';
import '../models/pos_models.dart';
import '../services/customer_api.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import 'receipt_sheet.dart';

class CustomerBillsScreen extends StatefulWidget {
  const CustomerBillsScreen({
    super.key,
    required this.customerApi,
    required this.session,
    required this.onSessionUpdated,
  });

  final CustomerApi customerApi;
  final CustomerSession session;
  final ValueChanged<CustomerSession> onSessionUpdated;

  @override
  State<CustomerBillsScreen> createState() => _CustomerBillsScreenState();
}

class _CustomerBillsScreenState extends State<CustomerBillsScreen> {
  List<CustomerBillModel> _bills = [];
  String _statusFilter = 'ALL';
  String _storeFilter = 'ALL';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _bills.isEmpty;
      _error = null;
    });
    try {
      final res = await widget.customerApi.fetchBillsAndKhata(widget.session);
      if (!mounted) return;
      widget.onSessionUpdated(widget.session.copyWith(summary: res.summary));
      setState(() => _bills = res.bills);
    } on PosApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to fetch your bills.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showUpiPayDialog(CustomerBillModel bill) {
    final upiId = bill.storeUpiId ?? '';
    final payable =
        bill.invoice.dueAmount > 0 ? bill.invoice.dueAmount : bill.invoice.grandTotal;
    final upiUri =
        'upi://pay?pa=${Uri.encodeComponent(upiId)}&pn=${Uri.encodeComponent(bill.storeUpiName ?? bill.storeName)}&am=${payable.toStringAsFixed(2)}&cu=INR&tn=${Uri.encodeComponent("Bill ${bill.invoice.invoiceNo}")}';

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Pay ${bill.storeName}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QrImageView(data: upiUri, size: 190, backgroundColor: Colors.white),
            const SizedBox(height: 10),
            Text(
              'Amount: ${formatInr(payable)}',
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
            ),
            Text(
              'UPI: $upiId',
              style: const TextStyle(fontSize: 12, color: PosTheme.slate),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              launchUrl(Uri.parse(upiUri), mode: LaunchMode.externalApplication);
            },
            child: const Text('Open UPI App'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final storeNames = {'ALL', ..._bills.map((b) => b.storeName)}.toList();
    final filtered = _bills.where((b) {
      if (_storeFilter != 'ALL' && b.storeName != _storeFilter) return false;
      if (_statusFilter == 'DUE') return b.invoice.dueAmount > 0;
      if (_statusFilter == 'PAID') return b.invoice.dueAmount <= 0;
      return true;
    }).toList();

    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            const SizedBox(height: 10),
            FilledButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Wrap(
            spacing: 6,
            children: ['ALL', 'PAID', 'DUE']
                .map(
                  (f) => ChoiceChip(
                    label: Text(
                      f == 'ALL' ? 'All Bills (${_bills.length})' : f,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    selected: _statusFilter == f,
                    onSelected: (_) => setState(() => _statusFilter = f),
                  ),
                )
                .toList(),
          ),
          if (storeNames.length > 2) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 42,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: storeNames
                    .map(
                      (sn) => Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(
                            sn == 'ALL' ? 'All Stores' : sn,
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: _storeFilter == sn,
                          onSelected: (_) => setState(() => _storeFilter = sn),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (filtered.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No bills linked to your contact number yet.\nWhenever any store creates a bill with your phone number, it appears here automatically!',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: PosTheme.muted),
                ),
              ),
            )
          else
            ...filtered.map((b) {
              final inv = b.invoice;
              final hasDue = inv.dueAmount > 0;
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => ReceiptSheet.show(
                    context,
                    invoice: inv,
                    fallbackStore: b.toStoreProfileFallback(),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                b.storeName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: hasDue
                                    ? PosTheme.amberSoft
                                    : PosTheme.emeraldSoft,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                hasDue ? 'DUE ${formatInr(inv.dueAmount)}' : inv.paymentMode,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: hasDue ? PosTheme.amber : PosTheme.emerald,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${inv.invoiceNo} • ${inv.items.length} item(s) • ${inv.docType}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: PosTheme.slate,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              Text(
                                formatInr(inv.grandTotal),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 16,
                                ),
                              ),
                              Wrap(
                                spacing: 4,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (hasDue &&
                                      b.storeUpiId != null &&
                                      b.storeUpiId!.isNotEmpty)
                                    TextButton.icon(
                                      onPressed: () => _showUpiPayDialog(b),
                                      icon: const Icon(Icons.qr_code_2_rounded, size: 17),
                                      label: const Text('Pay UPI'),
                                    ),
                                  FilledButton.tonalIcon(
                                    onPressed: () => ReceiptSheet.show(
                                      context,
                                      invoice: inv,
                                      fallbackStore: b.toStoreProfileFallback(),
                                    ),
                                    icon: const Icon(Icons.receipt_long_rounded, size: 16),
                                    label: const Text('Receipt / PDF'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
