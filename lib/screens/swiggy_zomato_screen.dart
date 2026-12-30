import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

class SwiggyZomatoController extends GetxController {
  SwiggyZomatoController({
    required this.posApi,
    required this.session,
    this.onStoreUpdated,
  });

  final PosApi posApi;
  final UserSession session;
  final ValueChanged<StoreProfile>? onStoreUpdated;

  List<KitchenOrderModel> orders = [];
  List<PosProduct> catalog = [];
  bool loading = true;
  String? error;
  String channelFilter = 'ALL';
  Timer? _liveTimer;
  StreamSubscription<StoreRealtimeEvent>? _realtimeSub;

  late final TextEditingController swiggyIdCtrl;
  late final TextEditingController zomatoIdCtrl;
  bool swiggyConnected = false;
  bool zomatoConnected = false;
  bool autoKot = true;
  String defaultPayMode = 'UPI';
  bool savingConnect = false;

  @override
  void onInit() {
    super.onInit();
    final overrides = session.store?.featureOverrides ?? const {};
    swiggyIdCtrl = TextEditingController(
      text: (overrides['swiggyOutletId'] ?? '').toString(),
    );
    zomatoIdCtrl = TextEditingController(
      text: (overrides['zomatoOutletId'] ?? '').toString(),
    );
    swiggyConnected = overrides['swiggyConnected'] == true;
    zomatoConnected = overrides['zomatoConnected'] == true;
    autoKot = overrides['aggregatorAutoKot'] != false;
    final pm = (overrides['aggregatorPayMode'] ?? 'UPI').toString().toUpperCase();
    defaultPayMode = (pm == 'CASH' || pm == 'UPI' || pm == 'CARD') ? pm : 'UPI';

    load();
    _liveTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) => load(silent: true),
    );
    _realtimeSub = posApi.realtime.events.listen((ev) {
      if (ev.type == 'order' || ev.type == 'bill' || ev.type == 'sync') {
        load(silent: true);
      }
    });
  }

  @override
  void onClose() {
    _realtimeSub?.cancel();
    _liveTimer?.cancel();
    swiggyIdCtrl.dispose();
    zomatoIdCtrl.dispose();
    super.onClose();
  }

  void setChannelFilter(String ch) {
    channelFilter = ch;
    update();
  }

  void setSwiggyConnected(bool v) {
    swiggyConnected = v;
    update();
  }

  void setZomatoConnected(bool v) {
    zomatoConnected = v;
    update();
  }

  void setAutoKot(bool v) {
    autoKot = v;
    update();
  }

  void setDefaultPayMode(String v) {
    defaultPayMode = v;
    update();
  }

  Future<void> load({bool silent = false}) async {
    if (!silent) {
      loading = orders.isEmpty;
      error = null;
      update();
    }
    try {
      orders = await posApi.fetchKots(session);
      if (!silent || catalog.isEmpty) {
        try {
          catalog = (await posApi.fetchProducts(session, limit: 250)).products;
        } catch (_) {
          // Orders can still show even if menu catalog fails to load.
        }
      }
      if (isClosed) return;
      update();
    } on PosApiException catch (e) {
      if (!isClosed && !silent) {
        error = e.message;
        update();
      }
    } catch (_) {
      if (!isClosed && !silent) {
        error = 'Failed to load Swiggy / Zomato orders.';
        update();
      }
    } finally {
      if (!isClosed && !silent) {
        loading = false;
        update();
      }
    }
  }

  Future<void> savePartnerSettings() async {
    savingConnect = true;
    update();
    try {
      final updated = await posApi.updateStoreSettings(session, {
        'aggregatorSettings': {
          'swiggyOutletId': swiggyIdCtrl.text.trim(),
          'zomatoOutletId': zomatoIdCtrl.text.trim(),
          'swiggyConnected': swiggyConnected,
          'zomatoConnected': zomatoConnected,
          'aggregatorAutoKot': autoKot,
          'aggregatorPayMode': defaultPayMode,
        },
      });
      onStoreUpdated?.call(updated);
      if (!isClosed) {
        AppToast.success('Swiggy & Zomato Partner settings saved & synced!');
      }
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.error(e.message);
      }
    } finally {
      if (!isClosed) {
        savingConnect = false;
        update();
      }
    }
  }

  Future<void> markFoodReady(String id) async {
    await posApi.updateKotStatus(session, id: id, status: 'READY');
    load();
  }

  Future<void> convertToBill(BuildContext context, KitchenOrderModel order) async {
    try {
      final payMode = (order.channel == 'SWIGGY' || order.channel == 'ZOMATO')
          ? defaultPayMode
          : 'CASH';
      final inv = await posApi.createInvoice(session, {
        'docType': 'TAX_INVOICE',
        'customerName': order.customerName.trim().isEmpty
            ? '${order.channel} Order'
            : order.customerName,
        if (order.customerPhone != null && order.customerPhone!.isNotEmpty)
          'customerPhone': order.customerPhone,
        'orderType': order.channel,
        'kotId': order.id,
        'kotNo': order.kotNo,
        'paymentMode': payMode,
        'items': order.items
            .map(
              (i) => {
                if (i.productId != null) 'productId': i.productId,
                'productName': i.productName,
                'unit': i.unit,
                'qty': i.qty,
                'unitPrice': i.unitPrice,
                'gstRate': 5,
              },
            )
            .toList(),
      });
      if (isClosed || !context.mounted) return;
      await ReceiptSheet.show(
        context,
        invoice: inv,
        fallbackStore: session.store,
      );
      load();
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.error(e.message);
      }
    }
  }

  Future<void> openCreateOrderSheet(BuildContext context) async {
    final channel = 'SWIGGY'.obs;
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final extOrderCtrl = TextEditingController();
    final searchQ = ''.obs;
    final selectedMap = <String, double>{}.obs;

    await PosFormSheet.show<void>(
      context,
      title: 'Receive Swiggy / Zomato / Online Order',
      bodyBuilder: (ctx, _) => Obx(() {
        final q = searchQ.value.trim().toLowerCase();
        final menu = catalog.where((p) {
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
                    (ch) => ChoiceChip(
                      label: Text(
                        ch,
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                      selected: channel.value == ch,
                      onSelected: (_) => channel.value = ch,
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: extOrderCtrl,
              decoration: InputDecoration(
                labelText: '${channel.value} Order ID (optional)',
                hintText: 'e.g. #SWG-849201',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Customer Name',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Phone',
                      isDense: true,
                    ),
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
              height: 210,
              child: ListView.builder(
                itemCount: menu.length,
                itemBuilder: (_, i) {
                  final p = menu[i];
                  final qty = selectedMap[p.id] ?? 0;
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: ProductThumbnail(
                      serverUrl: session.serverUrl,
                      imageUrl: p.imageUrl,
                      size: 40,
                      borderRadius: 8,
                    ),
                    title: Text(
                      p.name,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${formatInr(p.sellingPrice)} / ${p.unit}',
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
                            formatQtyClean(qty),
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
                        final payload = <String, dynamic>{
                          'channel': channel.value,
                          'orderType': channel.value,
                          'customerName': nameCtrl.text.trim().isEmpty
                              ? '${channel.value} Customer'
                              : nameCtrl.text.trim(),
                          if (phoneCtrl.text.trim().isNotEmpty)
                            'customerPhone': phoneCtrl.text.trim(),
                          'notes': [
                            '${channel.value} online order',
                            if (extOrderCtrl.text.trim().isNotEmpty)
                              'Ref: ${extOrderCtrl.text.trim()}',
                          ].join(' · '),
                          'items': selectedMap.entries.map((e) {
                            final p = prodById[e.key]!;
                            return {
                              'productId': p.id,
                              'productName': p.name,
                              'unit': p.unit,
                              'qty': e.value,
                              'unitPrice': p.sellingPrice,
                            };
                          }).toList(),
                        };
                        try {
                          await posApi.fireKot(session, {
                            ...payload,
                            'tableName': channel.value,
                          });
                        } on PosApiException {
                          await posApi.fireKot(session, payload);
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                        AppToast.success('${channel.value} order kitchen me bhej diya ✓');
                        load();
                      } on PosApiException catch (e) {
                        if (!isClosed) {
                          AppToast.error(e.message);
                        }
                      }
                    },
              child: Text(
                'Fire ${channel.value} Order to Kitchen (${selectedMap.length} items)',
              ),
            ),
          ],
        );
      }),
    );
  }

  void copyText(String value, String label) {
    Clipboard.setData(ClipboardData(text: value));
    AppToast.success('$label copied!');
  }
}

class SwiggyZomatoScreen extends StatelessWidget {
  const SwiggyZomatoScreen({
    super.key,
    required this.posApi,
    required this.session,
    this.onStoreUpdated,
    this.initialTab = 0,
  });

  final PosApi posApi;
  final UserSession session;
  final ValueChanged<StoreProfile>? onStoreUpdated;
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<SwiggyZomatoController>(
      global: false,
      init: SwiggyZomatoController(
        posApi: posApi,
        session: session,
        onStoreUpdated: onStoreUpdated,
      ),
      builder: (c) {
        final onlineOrders = c.orders.where((o) {
          final ch = o.channel.toUpperCase();
          if (ch == 'SWIGGY' ||
              ch == 'ZOMATO' ||
              ch == 'WHATSAPP' ||
              ch == 'DIRECT' ||
              ch == 'APP' ||
              ch == 'ONLINE' ||
              ch == 'DELIVERY') {
            return true;
          }
          final table = (o.tableName ?? '').toUpperCase();
          return table == 'SWIGGY' || table == 'ZOMATO' || table == 'WHATSAPP';
        }).where((o) => o.status != 'CANCELLED').toList();

        final shown = c.channelFilter == 'ALL'
            ? onlineOrders
            : onlineOrders.where((o) => o.channel == c.channelFilter).toList();

        final swiggyCount = onlineOrders.where((o) => o.channel == 'SWIGGY').length;
        final zomatoCount = onlineOrders.where((o) => o.channel == 'ZOMATO').length;
        final directCount = onlineOrders.length - swiggyCount - zomatoCount;

        final base = c.session.serverUrl.replaceAll(RegExp(r'/+$'), '');
        final webhookUrl = '$base/api/pos/kots';
        final storeId = c.session.store?.id ?? '';
        final publicMenuUrl = '$base/menu/$storeId';

        return DefaultTabController(
          length: 2,
          initialIndex: initialTab,
          child: Scaffold(
            backgroundColor: PosTheme.bg,
            appBar: AppBar(
              title: const Text('Swiggy, Zomato & Online Connect'),
              backgroundColor: PosTheme.ink,
              foregroundColor: Colors.white,
              actions: [
                IconButton(
                  icon: const AppIcon(HugeIcons.strokeRoundedRefresh),
                  onPressed: c.load,
                ),
              ],
              bottom: const TabBar(
                indicatorColor: Color(0xFFFB923C),
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white60,
                tabs: [
                  Tab(
                    icon: AppIcon(HugeIcons.strokeRoundedDeliveryTruck01, size: 18),
                    text: 'Live Online Orders',
                  ),
                  Tab(
                    icon: AppIcon(HugeIcons.strokeRoundedShare08, size: 18),
                    text: 'Swiggy / Zomato Connect',
                  ),
                ],
              ),
            ),
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () => c.openCreateOrderSheet(context),
              backgroundColor: const Color(0xFFEA580C),
              foregroundColor: Colors.white,
              icon: const AppIcon(HugeIcons.strokeRoundedAdd01),
              label: const Text('Swiggy / Zomato Order'),
            ),
            body: TabBarView(
              children: [
                // TAB 1: Live Online Queue
                c.loading
                    ? const Center(child: CircularProgressIndicator())
                    : c.error != null
                    ? Center(child: Text(c.error!))
                    : RefreshIndicator(
                        onRefresh: c.load,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: _ChannelStatTile(
                                    label: 'Swiggy',
                                    count: swiggyCount,
                                    color: const Color(0xFFEA580C),
                                    bg: const Color(0xFFFFF7ED),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _ChannelStatTile(
                                    label: 'Zomato',
                                    count: zomatoCount,
                                    color: const Color(0xFFE11D48),
                                    bg: const Color(0xFFFFF1F2),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _ChannelStatTile(
                                    label: 'WA / Direct',
                                    count: directCount,
                                    color: PosTheme.emerald,
                                    bg: PosTheme.emeraldSoft,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            PosFilterBar<String>(
                              height: 32,
                              activeColor: const Color(0xFFEA580C),
                              selected: c.channelFilter,
                              options: const [
                                PosFilterOption<String>(value: 'ALL', label: 'All Channels'),
                                PosFilterOption<String>(value: 'SWIGGY', label: 'Swiggy'),
                                PosFilterOption<String>(value: 'ZOMATO', label: 'Zomato'),
                                PosFilterOption<String>(value: 'WHATSAPP', label: 'WhatsApp'),
                                PosFilterOption<String>(value: 'DIRECT', label: 'Direct'),
                                PosFilterOption<String>(value: 'APP', label: 'Customer App'),
                              ],
                              onSelected: c.setChannelFilter,
                            ),
                            const SizedBox(height: 10),
                            if (shown.isEmpty)
                              Container(
                                padding: const EdgeInsets.all(24),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: PosTheme.border),
                                ),
                                child: const Text(
                                  'Abhi koi online / Swiggy / Zomato order pending nahi hai.\n"+ Swiggy / Zomato Order" tap karke direct punch karein!',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: PosTheme.muted),
                                ),
                              )
                            else
                              ...shown.map(
                                (o) => Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: o.channel == 'SWIGGY'
                                          ? const Color(0xFFFDBA74)
                                          : o.channel == 'ZOMATO'
                                          ? const Color(0xFFFDA4AF)
                                          : PosTheme.border,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: o.channel == 'SWIGGY'
                                                  ? const Color(0xFFFFEDD5)
                                                  : o.channel == 'ZOMATO'
                                                  ? const Color(0xFFFFE4E6)
                                                  : PosTheme.emeraldSoft,
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              o.channel,
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w900,
                                                color: o.channel == 'SWIGGY'
                                                    ? const Color(0xFF9A3412)
                                                    : o.channel == 'ZOMATO'
                                                    ? const Color(0xFF9F1239)
                                                    : PosTheme.emerald,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            o.kotNo,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 13,
                                            ),
                                          ),
                                          const Spacer(),
                                          Text(
                                            o.status,
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        '${o.customerName}${o.customerPhone != null && o.customerPhone!.isNotEmpty ? " · ${o.customerPhone}" : ""}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                        ),
                                      ),
                                      if (o.notes != null && o.notes!.trim().isNotEmpty)
                                        Text(
                                          o.notes!,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: PosTheme.muted,
                                          ),
                                        ),
                                      const Divider(height: 14),
                                      ...o.items.map(
                                        (it) => Padding(
                                          padding: const EdgeInsets.only(bottom: 2),
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              Text(
                                                '${it.productName} × ${formatQtyClean(it.qty)} ${it.unit}',
                                                style: const TextStyle(fontSize: 12),
                                              ),
                                              Text(
                                                formatInr(it.qty * it.unitPrice),
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Row(
                                        children: [
                                          if (o.status == 'PREPARING')
                                            Expanded(
                                              child: OutlinedButton(
                                                onPressed: () => c.markFoodReady(o.id),
                                                child: const Text('Food Ready'),
                                              ),
                                            ),
                                          if (o.status == 'PREPARING')
                                            const SizedBox(width: 8),
                                          if (o.invoiceId == null &&
                                              o.status != 'CANCELLED')
                                            Expanded(
                                              child: FilledButton(
                                                onPressed: () =>
                                                    c.convertToBill(context, o),
                                                child: Text(
                                                  'Bill (${formatInr(o.totalAmount)})',
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),

                // TAB 2: Swiggy & Zomato Partner Connect Setup
                ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFFDBA74)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFEDD5),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const AppIcon(
                                  HugeIcons.strokeRoundedDeliveryTruck01,
                                  color: Color(0xFFEA580C),
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Swiggy Partner Connect',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      'Auto-route Swiggy orders directly to Kitchen KDS',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: PosTheme.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: c.swiggyConnected,
                                activeThumbColor: const Color(0xFFEA580C),
                                onChanged: c.setSwiggyConnected,
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: c.swiggyIdCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Swiggy Restaurant / Outlet ID',
                              hintText: 'e.g. 582910',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFFDA4AF)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFE4E6),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const AppIcon(
                                  HugeIcons.strokeRoundedHamburger01,
                                  color: Color(0xFFE11D48),
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Zomato Partner Connect',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      'Link Zomato Outlet ID & live KOT queue',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: PosTheme.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: c.zomatoConnected,
                                activeThumbColor: const Color(0xFFE11D48),
                                onChanged: c.setZomatoConnected,
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: c.zomatoIdCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Zomato Outlet / Restaurant ID',
                              hintText: 'e.g. 19482751',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: PosTheme.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Webhook, Auto-KOT & Settlement Rules',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 8),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Auto-Fire KOT to Kitchen Display',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: const Text(
                              'Swiggy / Zomato order aate hi Chef KDS par bheje',
                              style: TextStyle(fontSize: 11),
                            ),
                            value: c.autoKot,
                            onChanged: c.setAutoKot,
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Default Aggregator Settlement Mode',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            children: ['UPI', 'CARD', 'CASH']
                                .map(
                                  (m) => ChoiceChip(
                                    label: Text(m),
                                    selected: c.defaultPayMode == m,
                                    onSelected: (_) => c.setDefaultPayMode(m),
                                  ),
                                )
                                .toList(),
                          ),
                          const Divider(height: 22),
                          const Text(
                            'POS Order Webhook Endpoint URL',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          InkWell(
                            onTap: () => c.copyText(webhookUrl, 'Webhook URL'),
                            child: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: PosTheme.bg,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: PosTheme.border),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      webhookUrl,
                                      style: const TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                  const AppIcon(
                                    HugeIcons.strokeRoundedCopy01,
                                    size: 16,
                                    color: PosTheme.primary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Direct Online Store Menu Link',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          InkWell(
                            onTap: () => c.copyText(publicMenuUrl, 'Menu URL'),
                            child: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: PosTheme.bg,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: PosTheme.border),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      publicMenuUrl,
                                      style: const TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                  const AppIcon(
                                    HugeIcons.strokeRoundedCopy01,
                                    size: 16,
                                    color: PosTheme.emerald,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: PosTheme.primary,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: c.savingConnect ? null : c.savePartnerSettings,
                      icon: c.savingConnect
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const AppIcon(HugeIcons.strokeRoundedFloppyDisk),
                      label: Text(
                        c.savingConnect
                            ? 'Saving Partner Connect...'
                            : 'Save Swiggy & Zomato Settings',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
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

class _ChannelStatTile extends StatelessWidget {
  const _ChannelStatTile({
    required this.label,
    required this.count,
    required this.color,
    required this.bg,
  });

  final String label;
  final int count;
  final Color color;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Text(
            '$count',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: color),
          ),
          Text(
            label,
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }
}
