import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/customer_models.dart';
import '../models/pos_models.dart';
import '../services/customer_api.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/app_icon.dart';
import 'receipt_sheet.dart';

class CustomerBillsController extends GetxController {
  CustomerBillsController({
    required this.customerApi,
    required this.session,
    required this.onSessionUpdated,
  });

  final CustomerApi customerApi;
  final CustomerSession session;
  final ValueChanged<CustomerSession> onSessionUpdated;

  List<CustomerBillModel> bills = [];
  String statusFilter = 'ALL';
  String storeFilter = 'ALL';
  bool loading = true;
  String? error;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  void setStatusFilter(String filter) {
    statusFilter = filter;
    update();
  }

  void setStoreFilter(String filter) {
    storeFilter = filter;
    update();
  }

  Future<void> load() async {
    loading = bills.isEmpty;
    error = null;
    update();
    try {
      final res = await customerApi.fetchBillsAndKhata(session);
      if (isClosed) return;
      onSessionUpdated(session.copyWith(summary: res.summary));
      bills = res.bills;
    } on PosApiException catch (e) {
      if (!isClosed) error = e.message;
    } catch (_) {
      if (!isClosed) error = 'Failed to fetch your bills.';
    } finally {
      if (!isClosed) {
        loading = false;
        update();
      }
    }
  }

  void showUpiPayDialog(BuildContext context, CustomerBillModel bill) {
    final upiId = bill.storeUpiId ?? '';
    final payable = bill.invoice.dueAmount > 0
        ? bill.invoice.dueAmount
        : bill.invoice.grandTotal;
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
              launchUrl(
                Uri.parse(upiUri),
                mode: LaunchMode.externalApplication,
              );
            },
            child: const Text('Open UPI App'),
          ),
        ],
      ),
    );
  }
}

class CustomerBillsScreen extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return GetBuilder<CustomerBillsController>(
      global: false,
      init: CustomerBillsController(
        customerApi: customerApi,
        session: session,
        onSessionUpdated: onSessionUpdated,
      ),
      builder: (c) {
        final storeNames = {'ALL', ...c.bills.map((b) => b.storeName)}.toList();
        final filtered = c.bills.where((b) {
          if (c.storeFilter != 'ALL' && b.storeName != c.storeFilter) {
            return false;
          }
          if (c.statusFilter == 'DUE') return b.invoice.dueAmount > 0;
          if (c.statusFilter == 'PAID') return b.invoice.dueAmount <= 0;
          return true;
        }).toList();

        if (c.loading) return const Center(child: CircularProgressIndicator());
        if (c.error != null) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(c.error!),
                const SizedBox(height: 10),
                FilledButton(onPressed: c.load, child: const Text('Retry')),
              ],
            ),
          );
        }

        return RefreshIndicator(
          onRefresh: c.load,
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              Wrap(
                spacing: 6,
                children: ['ALL', 'PAID', 'DUE']
                    .map(
                      (f) => ChoiceChip(
                        label: Text(
                          f == 'ALL' ? 'All Bills (${c.bills.length})' : f,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        selected: c.statusFilter == f,
                        onSelected: (_) => c.setStatusFilter(f),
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
                              selected: c.storeFilter == sn,
                              onSelected: (_) => c.setStoreFilter(sn),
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
                                    hasDue
                                        ? 'DUE ${formatInr(inv.dueAmount)}'
                                        : inv.paymentMode,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: hasDue
                                          ? PosTheme.amber
                                          : PosTheme.emerald,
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
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      if (hasDue &&
                                          b.storeUpiId != null &&
                                          b.storeUpiId!.isNotEmpty)
                                        TextButton.icon(
                                          onPressed: () =>
                                              c.showUpiPayDialog(context, b),
                                          icon: const AppIcon(
                                            HugeIcons.strokeRoundedQrCode,
                                            size: 17,
                                          ),
                                          label: const Text('Pay UPI'),
                                        ),
                                      FilledButton.tonalIcon(
                                        onPressed: () => ReceiptSheet.show(
                                          context,
                                          invoice: inv,
                                          fallbackStore:
                                              b.toStoreProfileFallback(),
                                        ),
                                        icon: const AppIcon(
                                          HugeIcons.strokeRoundedReceiptDollar,
                                          size: 16,
                                        ),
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
      },
    );
  }
}
