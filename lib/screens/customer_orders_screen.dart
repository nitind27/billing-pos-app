import 'package:flutter/material.dart';

import '../models/customer_models.dart';
import '../models/pos_models.dart';
import '../services/customer_api.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';

class CustomerOrdersScreen extends StatefulWidget {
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
  State<CustomerOrdersScreen> createState() => _CustomerOrdersScreenState();
}

class _CustomerOrdersScreenState extends State<CustomerOrdersScreen> {
  List<CustomerOrderModel> _orders = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _orders.isEmpty;
      _error = null;
    });
    try {
      final list = await widget.customerApi.fetchOrders(widget.session);
      if (mounted) setState(() => _orders = list);
    } on PosApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to load orders.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _cancelOrder(CustomerOrderModel order) async {
    try {
      await widget.customerApi.cancelOrder(widget.session, order.id);
      _load();
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: PosTheme.danger),
        );
      }
    }
  }

  Color _statusColor(String status) {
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

  @override
  Widget build(BuildContext context) {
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
      child: _orders.isEmpty
          ? ListView(
              padding: const EdgeInsets.all(28),
              children: const [
                Center(
                  child: Column(
                    children: [
                      Icon(
                        Icons.receipt_outlined,
                        size: 46,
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
              itemCount: _orders.length,
              itemBuilder: (_, idx) {
                final o = _orders[idx];
                final color = _statusColor(o.status);
                final isBilled = o.invoiceId != null && o.invoiceId!.isNotEmpty;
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
                                      onPressed: () => _cancelOrder(o),
                                      child: const Text(
                                        'Cancel',
                                        style: TextStyle(color: PosTheme.danger),
                                      ),
                                    ),
                                  if (isBilled)
                                    FilledButton.tonal(
                                      onPressed: widget.onViewBills,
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
  }
}
