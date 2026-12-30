import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../services/realtime_socket_service.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';
import '../widgets/pos_filter_bar.dart';
import '../widgets/pos_form_sheet.dart';
import '../widgets/product_thumbnail.dart';
import 'receipt_sheet.dart';

class KitchenOrdersController extends GetxController {
  KitchenOrdersController({
    required this.posApi,
    required this.session,
    this.initialChannel = 'ALL',
  });

  final PosApi posApi;
  final UserSession session;
  final String initialChannel;

  List<KitchenOrderModel> orders = [];
  List<PosProduct> catalog = [];
  bool loading = true;
  String? error;
  late String channelFilter;
  String? newOrderAlert;
  final Set<String> _knownOrderIds = {};
  bool _initialFetched = false;
  Timer? _liveTimer;
  StreamSubscription<StoreRealtimeEvent>? _realtimeSub;

  @override
  void onInit() {
    super.onInit();
    channelFilter = initialChannel;
    load();
    _liveTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) => load(silent: true),
    );
    _realtimeSub = posApi.realtime.events.listen((ev) {
      if (ev.type == 'order' || ev.type == 'table' || ev.type == 'bill' || ev.type == 'sync') {
        load(silent: true);
      }
    });
  }

  @override
  void onClose() {
    _realtimeSub?.cancel();
    _liveTimer?.cancel();
    super.onClose();
  }

  void setChannelFilter(String ch) {
    channelFilter = ch;
    update();
  }

  void dismissAlert() {
    newOrderAlert = null;
    update();
  }

  Future<void> load({bool silent = false}) async {
    if (!silent) {
      loading = orders.isEmpty;
      error = null;
      newOrderAlert = null;
      update();
    }
    try {
      final results = await Future.wait([
        posApi.fetchKots(session),
        if (!silent || catalog.isEmpty)
          posApi.fetchProducts(session, limit: 150).then((r) => r.products)
        else
          Future.value(catalog),
      ]);
      if (isClosed) return;
      final fetchedOrders = results[0] as List<KitchenOrderModel>;
      final myNameLower = session.name.trim().toLowerCase();
      if (_initialFetched) {
        if (session.isWaiter) {
          final readyArrived = fetchedOrders
              .where((o) =>
                  o.status == 'READY' &&
                  _knownOrderIds.contains(o.id) &&
                  orders.any((prev) => prev.id == o.id && prev.status != 'READY'))
              .toList();
          if (readyArrived.isNotEmpty) {
            final first = readyArrived.first;
            newOrderAlert =
                'Order Ready: ${first.tableName ?? first.channel} · ${first.customerName} (${first.kotNo})';
          }
        } else if (session.isChef) {
          final arrived = fetchedOrders
              .where((o) =>
                  o.status == 'PREPARING' &&
                  !_knownOrderIds.contains(o.id) &&
                  o.createdBy?.trim().toLowerCase() != myNameLower)
              .toList();
          if (arrived.isNotEmpty) {
            final first = arrived.first;
            final menuList = first.items
                .take(4)
                .map((i) => '${formatQtyClean(i.qty)}× ${i.productName}')
                .join(', ');
            newOrderAlert =
                'Naya KOT (${first.kotNo}): ${first.tableName ?? first.channel} • $menuList';
          }
        }
      }
      _knownOrderIds
        ..clear()
        ..addAll(fetchedOrders.map((o) => o.id));
      _initialFetched = true;
      orders = fetchedOrders;
      catalog = results[1] as List<PosProduct>;
      if (!isClosed) update();
    } on PosApiException catch (e) {
      if (!isClosed && !silent) {
        error = e.message;
        update();
      }
    } catch (_) {
      if (!isClosed && !silent) {
        error = 'Failed to load kitchen queue.';
        update();
      }
    } finally {
      if (!isClosed && !silent) {
        loading = false;
        update();
      }
    }
  }

  Future<void> openCreateOnlineOrderSheet(BuildContext context) async {
    final channel = 'SWIGGY'.obs;
    final nameCtrl = TextEditingController(text: 'Online Customer');
    final phoneCtrl = TextEditingController();
    final searchQ = ''.obs;
    final selectedMap = <String, double>{}.obs;

    await PosFormSheet.show<void>(
      context,
      title: 'New Online / Delivery Order',
      bodyBuilder: (ctx, _) => Obx(() {
        final q = searchQ.value.trim().toLowerCase();
        final filteredMenu = catalog.where((p) {
          if (p.category.toUpperCase() == 'RAW_MATERIAL') return false;
          if (q.isEmpty) return true;
          return p.name.toLowerCase().contains(q) ||
              p.category.toLowerCase().contains(q);
        }).toList();
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 6,
              children: ['SWIGGY', 'ZOMATO', 'WHATSAPP', 'DIRECT', 'TAKEAWAY']
                  .map(
                    (c) => ChoiceChip(
                      label: Text(c, style: const TextStyle(fontSize: 11)),
                      selected: channel.value == c,
                      onSelected: (_) => channel.value = c,
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Customer Name'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Phone'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              onChanged: (v) => searchQ.value = v,
              decoration: const InputDecoration(
                hintText: 'Search menu dish...',
                prefixIcon: AppIcon(HugeIcons.strokeRoundedSearch01, size: 18),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 190,
              child: ListView.builder(
                itemCount: filteredMenu.length,
                itemBuilder: (_, i) {
                  final p = filteredMenu[i];
                  final qty = selectedMap[p.id] ?? 0;
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: ProductThumbnail(
                      serverUrl: session.serverUrl,
                      imageUrl: p.imageUrl,
                      size: 38,
                      borderRadius: 8,
                    ),
                    title: Text(
                      p.name,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      formatInr(p.sellingPrice),
                      style: const TextStyle(fontSize: 11),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (qty > 0)
                          IconButton(
                            icon: const AppIcon(HugeIcons.strokeRoundedRemoveCircle, size: 20),
                            onPressed: () {
                              if (qty <= 1) {
                                selectedMap.remove(p.id);
                              } else {
                                selectedMap[p.id] = qty - 1;
                              }
                            },
                          ),
                        if (qty > 0)
                          Text(
                            qty.toInt().toString(),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        IconButton(
                          icon: const AppIcon(
                            HugeIcons.strokeRoundedAddCircle,
                            size: 20,
                            color: PosTheme.primary,
                          ),
                          onPressed: () => selectedMap[p.id] = qty + 1,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: selectedMap.isEmpty
                  ? null
                  : () async {
                      final prodById = {for (final p in catalog) p.id: p};
                      try {
                        await posApi.fireKot(session, {
                          'channel': channel.value,
                          'customerName': nameCtrl.text.trim(),
                          'customerPhone': phoneCtrl.text.trim(),
                          'items': selectedMap.entries.map((e) {
                            final p = prodById[e.key]!;
                            return {
                              'productId': p.id,
                              'productName': p.name,
                              'unit': p.unit,
                              'qty': e.value,
                              'unitPrice': p.sellingPrice,
                              'gstRate': p.gstRate,
                              'station': 'MAIN_KITCHEN',
                            };
                          }).toList(),
                        });
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        load();
                      } on PosApiException catch (e) {
                        if (ctx.mounted) {
                          AppToast.show(e.message);
                        }
                      }
                    },
              child: Text('Accept & Send to Kitchen (${selectedMap.length} items)'),
            ),
          ],
        );
      }),
    );
  }

  Future<void> setStatus(KitchenOrderModel order, String status) async {
    try {
      await posApi.updateKotStatus(session, id: order.id, status: status);
      load();
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.show(e.message);
      }
    }
  }

  Future<void> convertToBill(BuildContext context, KitchenOrderModel order) async {
    try {
      final inv = await posApi.createInvoice(session, {
        'docType': 'TAX_INVOICE',
        'orderType': order.channel,
        'kotId': order.id,
        'kotNo': order.kotNo,
        'tableId': order.tableId,
        'tableName': order.tableName,
        'customerName': order.customerName,
        'customerPhone': order.customerPhone,
        'paymentMode': 'CASH',
        'items': order.items
            .map(
              (it) => {
                'productId': it.productId,
                'productName': it.productName,
                'unit': it.unit,
                'unitPrice': it.unitPrice,
                'gstRate': it.gstRate,
                'qty': it.qty,
                'discountPct': 0,
              },
            )
            .toList(),
      });
      load();
      if (!isClosed && context.mounted) {
        ReceiptSheet.show(
          context,
          invoice: inv,
          fallbackStore: session.store,
        );
      }
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.show(e.message);
      }
    }
  }

  Future<void> deleteKot(String id) async {
    await posApi.deleteKot(session, id);
    load();
  }
}

class KitchenOrdersScreen extends StatelessWidget {
  const KitchenOrdersScreen({
    super.key,
    required this.posApi,
    required this.session,
    this.initialChannel = 'ALL',
  });

  final PosApi posApi;
  final UserSession session;
  final String initialChannel;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<KitchenOrdersController>(
      global: false,
      init: KitchenOrdersController(
        posApi: posApi,
        session: session,
        initialChannel: initialChannel,
      ),
      builder: (c) {
        final feat = c.session.store?.features ?? const CategoryFeaturesModel();
        if (!feat.enableKdsKitchen && !feat.enableOnlineOrders && !feat.enableTablesKot) {
          return Scaffold(
            appBar: AppBar(
              title: const Text('KDS Kitchen & Online Orders'),
              backgroundColor: PosTheme.ink,
              foregroundColor: Colors.white,
            ),
            body: const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Kitchen & Online Orders module is disabled for this store by Super Admin.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          );
        }

        final visible = c.channelFilter == 'ALL'
            ? c.orders
            : c.orders.where((o) => o.channel == c.channelFilter).toList();

        return Scaffold(
          appBar: AppBar(
            title: Text(
              c.session.isChef
                  ? 'Kitchen Display (Chef Live)'
                  : c.session.isWaiter
                  ? 'Order Kitchen Status'
                  : 'KDS Kitchen & Online Orders',
            ),
            backgroundColor: PosTheme.ink,
            foregroundColor: Colors.white,
            actions: [
              if (c.session.canBill)
                IconButton(
                  icon: const AppIcon(HugeIcons.strokeRoundedAdd01),
                  onPressed: () => c.openCreateOnlineOrderSheet(context),
                ),
              IconButton(
                icon: const AppIcon(HugeIcons.strokeRoundedRefresh),
                onPressed: c.load,
              ),
            ],
          ),
          body: c.loading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: c.load,
                  child: ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      if (c.error != null)
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEE2E2),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: PosTheme.danger),
                          ),
                          child: Row(
                            children: [
                              const AppIcon(HugeIcons.strokeRoundedAlert02, color: PosTheme.danger, size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  c.error!,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: PosTheme.danger),
                                ),
                              ),
                              InkWell(
                                onTap: () { c.error = null; c.update(); },
                                child: const AppIcon(HugeIcons.strokeRoundedCancel01, color: PosTheme.danger, size: 18),
                              ),
                            ],
                          ),
                        ),
                      if (c.newOrderAlert != null)
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: PosTheme.ink,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              const AppIcon(
                                HugeIcons.strokeRoundedNotification02,
                                color: PosTheme.primaryBright,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  c.newOrderAlert!,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                              InkWell(
                                onTap: c.dismissAlert,
                                child: const AppIcon(
                                  HugeIcons.strokeRoundedCancel01,
                                  color: Colors.white70,
                                  size: 18,
                                ),
                              ),
                            ],
                          ),
                        ),
                      PosFilterBar<String>(
                        height: 32,
                        activeColor: PosTheme.ink,
                        selected: c.channelFilter,
                        options: const [
                          PosFilterOption<String>(value: 'ALL', label: 'All Orders'),
                          PosFilterOption<String>(value: 'DINE_IN', label: 'Dine-In'),
                          PosFilterOption<String>(value: 'SWIGGY', label: 'Swiggy'),
                          PosFilterOption<String>(value: 'ZOMATO', label: 'Zomato'),
                          PosFilterOption<String>(value: 'TAKEAWAY', label: 'Takeaway'),
                          PosFilterOption<String>(value: 'WHATSAPP', label: 'WhatsApp'),
                        ],
                        onSelected: c.setChannelFilter,
                      ),
                      const SizedBox(height: 10),
                      if (visible.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 48),
                          child: Center(
                            child: Text(
                              'No kitchen orders right now.',
                              style: TextStyle(color: PosTheme.muted),
                            ),
                          ),
                        )
                      else
                        ...visible.map((o) {
                          final isReady = o.status == 'READY';
                          final isDone = o.status == 'SERVED' || o.status == 'CANCELLED';
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isReady ? PosTheme.emerald : PosTheme.border,
                                width: isReady ? 1.5 : 1,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      '${o.kotNo} · ${o.channel}${o.tableName != null ? " (${o.tableName})" : ""}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 14,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isReady
                                            ? PosTheme.emeraldSoft
                                            : isDone
                                            ? PosTheme.bg
                                            : PosTheme.amberSoft,
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        o.status,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: isReady
                                              ? PosTheme.emerald
                                              : isDone
                                              ? PosTheme.muted
                                              : PosTheme.amber,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  [
                                    o.customerName,
                                    if (o.notes?.isNotEmpty == true) o.notes!,
                                    if (o.createdBy?.isNotEmpty == true) 'By ${o.createdBy!}',
                                    if (!c.session.isChef) formatInr(o.totalAmount),
                                  ].join(' · '),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: PosTheme.slate,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const Divider(height: 14),
                                ...o.items.map(
                                  (it) => Text(
                                    '• ${formatQtyClean(it.qty)} × ${it.productName} (${it.unit})',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                if (!isDone) ...[
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      if (o.status == 'PREPARING' && !c.session.isWaiter)
                                        Expanded(
                                          child: FilledButton.icon(
                                            style: FilledButton.styleFrom(
                                              backgroundColor: PosTheme.emerald,
                                            ),
                                            onPressed: () => c.setStatus(o, 'READY'),
                                            icon: const AppIcon(
                                              HugeIcons.strokeRoundedCheckmarkCircle02,
                                              size: 17,
                                            ),
                                            label: const Text('Mark READY'),
                                          ),
                                        ),
                                      if (o.status == 'READY')
                                        Expanded(
                                          child: OutlinedButton(
                                            onPressed: () => c.setStatus(o, 'SERVED'),
                                            child: const Text('Mark Served'),
                                          ),
                                        ),
                                      if (c.session.canBill) ...[
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: FilledButton(
                                            style: FilledButton.styleFrom(
                                              backgroundColor: PosTheme.ink,
                                            ),
                                            onPressed: () => c.convertToBill(context, o),
                                            child: const Text('Settle Bill'),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        IconButton(
                                          tooltip: 'Delete / Cancel Order',
                                          onPressed: () => c.deleteKot(o.id),
                                          icon: const AppIcon(
                                            HugeIcons.strokeRoundedDelete02,
                                            color: PosTheme.danger,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          );
                        }),
                    ],
                  ),
                ),
        );
      },
    );
  }
}
