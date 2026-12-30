import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/customer_models.dart';
import '../models/pos_models.dart';
import '../services/customer_api.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';

class CustomerOrdersController extends GetxController {
  CustomerOrdersController({required this.customerApi, required this.session});

  final CustomerApi customerApi;
  final CustomerSession session;

  List<CustomerOrderModel> orders = [];
  bool loading = true;
  String? error;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  Future<void> load() async {
    loading = orders.isEmpty;
    error = null;
    update();
    try {
      orders = await customerApi.fetchOrders(session);
    } on PosApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Failed to load orders.';
    } finally {
      loading = false;
      if (!isClosed) update();
    }
  }

  Future<void> cancelOrder(CustomerOrderModel order) async {
    try {
      await customerApi.cancelOrder(session, order.id);
      load();
    } on PosApiException catch (e) {
      AppToast.error(e.message);
    }
  }

  Color statusColor(String status) {
    switch (status) {
      case 'READY':
        return PosTheme.emerald;
      case 'SERVED':
        return PosTheme.indigo;
      case 'CANCELLED':
        return PosTheme.danger;
      default:
        return PosTheme.amber;
    }
  }
}

class CustomerOrdersScreen extends StatelessWidget {
  const CustomerOrdersScreen({
    super.key,
    required this.customerApi,
    required this.session,
    required this.onViewBills,
  });

  final CustomerApi customerApi;
  final CustomerSession session;
  final VoidCallback onViewBills;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<CustomerOrdersController>(
      global: false,
      init: CustomerOrdersController(customerApi: customerApi, session: session),
      builder: (c) {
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
          child: c.orders.isEmpty
              ? ListView(
                  padding: const EdgeInsets.all(28),
                  children: const [
                    Center(
                      child: Column(
                        children: [
                          AppIcon(
                            HugeIcons.strokeRoundedInvoice02,
                            size: 40,
                            color: PosTheme.muted,
                          ),
                          SizedBox(height: 10),
                          Text(
                            'No active or past orders yet.\nPick any store from Explore Stores to order!',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: PosTheme.slate),
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(14),
                  itemCount: c.orders.length,
                  itemBuilder: (_, idx) {
                    final o = c.orders[idx];
                    final color = c.statusColor(o.status);
                    final isBilled =
                        o.invoiceId != null && o.invoiceId!.isNotEmpty;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${o.storeName ?? "Store"} • ${o.kotNo}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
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
                                    color: color.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    isBilled ? 'BILLED' : o.status,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: color,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${o.orderType}${o.tableName != null ? " (${o.tableName})" : ""} • ${o.items.length} item(s)',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: PosTheme.slate,
                              ),
                            ),
                            const SizedBox(height: 6),
                            ...o.items.take(4).map(
                                  (it) => Text(
                                    '• ${it.qty} ${it.unit} x ${it.productName} (${formatInr(it.unitPrice * it.qty)})',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                            const Divider(height: 16),
                            SizedBox(
                              width: double.infinity,
                              child: Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  Text(
                                    'Total: ${formatInr(o.totalAmount)}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Wrap(
                                    spacing: 4,
                                    runSpacing: 4,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      if (o.status == 'PREPARING' && !isBilled)
                                        TextButton(
                                          onPressed: () => c.cancelOrder(o),
                                          child: const Text(
                                            'Cancel',
                                            style: TextStyle(
                                              color: PosTheme.danger,
                                            ),
                                          ),
                                        ),
                                      if (isBilled)
                                        FilledButton.tonal(
                                          onPressed: onViewBills,
                                          child: const Text('View Bill'),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}
