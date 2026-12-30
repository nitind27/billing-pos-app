import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../services/realtime_socket_service.dart';
import '../theme/pos_theme.dart';
import '../widgets/pos_form_sheet.dart';
import '../widgets/product_thumbnail.dart';
import 'receipt_sheet.dart';

class SwiggyZomatoScreen extends StatefulWidget {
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
  State<SwiggyZomatoScreen> createState() => _SwiggyZomatoScreenState();
}

class _SwiggyZomatoScreenState extends State<SwiggyZomatoScreen> {
  List<KitchenOrderModel> _orders = [];
  List<PosProduct> _catalog = [];
  bool _loading = true;
  String? _error;
  String _channelFilter = 'ALL';
  Timer? _liveTimer;
  StreamSubscription<StoreRealtimeEvent>? _realtimeSub;

  late final TextEditingController _swiggyIdCtrl;
  late final TextEditingController _zomatoIdCtrl;
  bool _swiggyConnected = false;
  bool _zomatoConnected = false;
  bool _autoKot = true;
  String _defaultPayMode = 'UPI';
  bool _savingConnect = false;

  @override
  void initState() {
    super.initState();
    final overrides = widget.session.store?.featureOverrides ?? const {};
    _swiggyIdCtrl = TextEditingController(
      text: (overrides['swiggyOutletId'] ?? '').toString(),
    );
    _zomatoIdCtrl = TextEditingController(
      text: (overrides['zomatoOutletId'] ?? '').toString(),
    );
    _swiggyConnected = overrides['swiggyConnected'] == true;
    _zomatoConnected = overrides['zomatoConnected'] == true;
    _autoKot = overrides['aggregatorAutoKot'] != false;
    final pm = (overrides['aggregatorPayMode'] ?? 'UPI').toString().toUpperCase();
    _defaultPayMode = (pm == 'CASH' || pm == 'UPI' || pm == 'CARD') ? pm : 'UPI';

    _load();
    _liveTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) => _load(silent: true),
    );
    _realtimeSub = widget.posApi.realtime.events.listen((ev) {
      if (ev.type == 'order' || ev.type == 'bill' || ev.type == 'sync') {
        _load(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _realtimeSub?.cancel();
    _liveTimer?.cancel();
    _swiggyIdCtrl.dispose();
    _zomatoIdCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = _orders.isEmpty;
        _error = null;
      });
    }
    try {
      final results = await Future.wait([
        widget.posApi.fetchKots(widget.session),
        if (!silent || _catalog.isEmpty)
          widget.posApi.fetchProducts(widget.session, limit: 250).then((r) => r.products)
        else
          Future.value(_catalog),
      ]);
      if (!mounted) return;
      setState(() {
        _orders = results[0] as List<KitchenOrderModel>;
        _catalog = results[1] as List<PosProduct>;
      });
    } on PosApiException catch (e) {
      if (mounted && !silent) setState(() => _error = e.message);
    } catch (_) {
      if (mounted && !silent) {
        setState(() => _error = 'Failed to load Swiggy / Zomato orders.');
      }
    } finally {
      if (mounted && !silent) setState(() => _loading = false);
    }
  }

  Future<void> _savePartnerSettings() async {
    setState(() => _savingConnect = true);
    try {
      final updated = await widget.posApi.updateStoreSettings(widget.session, {
        'aggregatorSettings': {
          'swiggyOutletId': _swiggyIdCtrl.text.trim(),
          'zomatoOutletId': _zomatoIdCtrl.text.trim(),
          'swiggyConnected': _swiggyConnected,
          'zomatoConnected': _zomatoConnected,
          'aggregatorAutoKot': _autoKot,
          'aggregatorPayMode': _defaultPayMode,
        },
      });
      widget.onStoreUpdated?.call(updated);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Swiggy & Zomato Partner settings saved & synced!'),
            backgroundColor: PosTheme.emerald,
          ),
        );
      }
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: PosTheme.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _savingConnect = false);
    }
  }

  Future<void> _convertToBill(KitchenOrderModel order) async {
    try {
      final payMode = (order.channel == 'SWIGGY' || order.channel == 'ZOMATO')
          ? _defaultPayMode
          : 'CASH';
      final inv = await widget.posApi.createInvoice(widget.session, {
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
      if (!mounted) return;
      await ReceiptSheet.show(
        context,
        invoice: inv,
        fallbackStore: widget.session.store,
      );
      _load();
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: PosTheme.danger),
        );
      }
    }
  }

  Future<void> _openCreateOrderSheet() async {
    String channel = 'SWIGGY';
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final extOrderCtrl = TextEditingController();
    String searchQ = '';
    final selectedMap = <String, double>{};

    await PosFormSheet.show<void>(
      context,
      title: 'Receive Swiggy / Zomato / Online Order',
      bodyBuilder: (ctx, setSheetState) {
        final q = searchQ.trim().toLowerCase();
        final menu = _catalog.where((p) {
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
                      label: Text(c, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                      selected: channel == c,
                      onSelected: (_) => setSheetState(() => channel = c),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: extOrderCtrl,
              decoration: InputDecoration(
                labelText: '$channel Order ID (optional)',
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
                    decoration: const InputDecoration(labelText: 'Customer Name', isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Phone', isDense: true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              onChanged: (v) => setSheetState(() => searchQ = v),
              decoration: const InputDecoration(
                hintText: 'Search menu dish...',
                prefixIcon: Icon(Icons.search_rounded, size: 18),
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
                      serverUrl: widget.session.serverUrl,
                      imageUrl: p.imageUrl,
                      size: 40,
                      borderRadius: 8,
                    ),
                    title: Text(p.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    subtitle: Text('${formatInr(p.sellingPrice)} / ${p.unit}', style: const TextStyle(fontSize: 11)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (qty > 0)
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline, size: 20),
                            onPressed: () => setSheetState(() {
                              if (qty <= 1) {
                                selectedMap.remove(p.id);
                              } else {
                                selectedMap[p.id] = qty - 1;
                              }
                            }),
                          ),
                        if (qty > 0)
                          Text(formatQtyClean(qty), style: const TextStyle(fontWeight: FontWeight.bold)),
                        IconButton(
                          icon: const Icon(Icons.add_circle_outline, size: 20, color: PosTheme.primary),
                          onPressed: () => setSheetState(() => selectedMap[p.id] = qty + 1),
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
                      final prodById = {for (final p in _catalog) p.id: p};
                      try {
                        await widget.posApi.fireKot(widget.session, {
                          'channel': channel,
                          'orderType': channel == 'TAKEAWAY' ? 'TAKEAWAY' : 'DELIVERY',
                          'customerName': nameCtrl.text.trim().isEmpty
                              ? '$channel Customer'
                              : nameCtrl.text.trim(),
                          if (phoneCtrl.text.trim().isNotEmpty) 'customerPhone': phoneCtrl.text.trim(),
                          if (extOrderCtrl.text.trim().isNotEmpty)
                            'notes': '$channel Ref: ${extOrderCtrl.text.trim()}',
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
                        });
                        if (ctx.mounted) Navigator.pop(ctx);
                        _load();
                      } on PosApiException catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(e.message), backgroundColor: PosTheme.danger),
                          );
                        }
                      }
                    },
              child: Text('Fire $channel Order to Kitchen (${selectedMap.length} items)'),
            ),
          ],
        );
      },
    );
  }

  void _copyText(String value, String label) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied!'), backgroundColor: PosTheme.emerald),
    );
  }

  @override
  Widget build(BuildContext context) {
    final onlineOrders = _orders.where((o) =>
        o.channel == 'SWIGGY' ||
        o.channel == 'ZOMATO' ||
        o.channel == 'WHATSAPP' ||
        o.channel == 'DIRECT' ||
        o.channel == 'APP' ||
        (o.tableId == null && o.tableName == null)).toList();

    final shown = _channelFilter == 'ALL'
        ? onlineOrders
        : onlineOrders.where((o) => o.channel == _channelFilter).toList();

    final swiggyCount = onlineOrders.where((o) => o.channel == 'SWIGGY').length;
    final zomatoCount = onlineOrders.where((o) => o.channel == 'ZOMATO').length;
    final directCount = onlineOrders.length - swiggyCount - zomatoCount;

    final base = widget.session.serverUrl.replaceAll(RegExp(r'/+$'), '');
    final webhookUrl = '$base/api/pos/kots';
    final storeId = widget.session.store?.id ?? '';
    final publicMenuUrl = '$base/menu/$storeId';

    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTab,
      child: Scaffold(
        backgroundColor: PosTheme.bg,
        appBar: AppBar(
          title: const Text('Swiggy, Zomato & Online Connect'),
          backgroundColor: PosTheme.ink,
          foregroundColor: Colors.white,
          actions: [
            IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _load),
          ],
          bottom: const TabBar(
            indicatorColor: Color(0xFFFB923C),
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white60,
            tabs: [
              Tab(icon: Icon(Icons.delivery_dining_rounded, size: 18), text: 'Live Online Orders'),
              Tab(icon: Icon(Icons.hub_rounded, size: 18), text: 'Swiggy / Zomato Connect'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _openCreateOrderSheet,
          backgroundColor: const Color(0xFFEA580C),
          foregroundColor: Colors.white,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Swiggy / Zomato Order'),
        ),
        body: TabBarView(
          children: [
            // TAB 1: Live Online Queue
            _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text(_error!))
                : RefreshIndicator(
                    onRefresh: _load,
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
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: ['ALL', 'SWIGGY', 'ZOMATO', 'WHATSAPP', 'DIRECT', 'APP']
                                .map(
                                  (ch) => Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ChoiceChip(
                                      label: Text(ch, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                                      selected: _channelFilter == ch,
                                      onSelected: (_) => setState(() => _channelFilter = ch),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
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
                          ...shown.map((o) => Container(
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
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
                                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                                        ),
                                        const Spacer(),
                                        Text(
                                          o.status,
                                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      '${o.customerName}${o.customerPhone != null && o.customerPhone!.isNotEmpty ? " · ${o.customerPhone}" : ""}',
                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                    ),
                                    if (o.notes != null && o.notes!.trim().isNotEmpty)
                                      Text(
                                        o.notes!,
                                        style: const TextStyle(fontSize: 11, color: PosTheme.muted),
                                      ),
                                    const Divider(height: 14),
                                    ...o.items.map((it) => Padding(
                                          padding: const EdgeInsets.only(bottom: 2),
                                          child: Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Text('${it.productName} × ${formatQtyClean(it.qty)} ${it.unit}',
                                                  style: const TextStyle(fontSize: 12)),
                                              Text(formatInr(it.qty * it.unitPrice),
                                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                            ],
                                          ),
                                        )),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        if (o.status == 'PREPARING')
                                          Expanded(
                                            child: OutlinedButton(
                                              onPressed: () async {
                                                await widget.posApi.updateKotStatus(
                                                  widget.session,
                                                  id: o.id,
                                                  status: 'READY',
                                                );
                                                _load();
                                              },
                                              child: const Text('Food Ready'),
                                            ),
                                          ),
                                        if (o.status == 'PREPARING') const SizedBox(width: 8),
                                        if (o.invoiceId == null && o.status != 'CANCELLED')
                                          Expanded(
                                            child: FilledButton(
                                              onPressed: () => _convertToBill(o),
                                              child: Text('Bill (${formatInr(o.totalAmount)})'),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              )),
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
                            child: const Icon(Icons.delivery_dining_rounded, color: Color(0xFFEA580C)),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Swiggy Partner Connect', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                                Text('Auto-route Swiggy orders directly to Kitchen KDS', style: TextStyle(fontSize: 11, color: PosTheme.muted)),
                              ],
                            ),
                          ),
                          Switch(
                            value: _swiggyConnected,
                            activeThumbColor: const Color(0xFFEA580C),
                            onChanged: (v) => setState(() => _swiggyConnected = v),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _swiggyIdCtrl,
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
                            child: const Icon(Icons.fastfood_rounded, color: Color(0xFFE11D48)),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Zomato Partner Connect', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                                Text('Link Zomato Outlet ID & live KOT queue', style: TextStyle(fontSize: 11, color: PosTheme.muted)),
                              ],
                            ),
                          ),
                          Switch(
                            value: _zomatoConnected,
                            activeThumbColor: const Color(0xFFE11D48),
                            onChanged: (v) => setState(() => _zomatoConnected = v),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _zomatoIdCtrl,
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
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Auto-Fire KOT to Kitchen Display', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                        subtitle: const Text('Swiggy / Zomato order aate hi Chef KDS par bheje', style: TextStyle(fontSize: 11)),
                        value: _autoKot,
                        onChanged: (v) => setState(() => _autoKot = v),
                      ),
                      const SizedBox(height: 6),
                      const Text('Default Aggregator Settlement Mode', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: ['UPI', 'CARD', 'CASH']
                            .map((m) => ChoiceChip(
                                  label: Text(m),
                                  selected: _defaultPayMode == m,
                                  onSelected: (_) => setState(() => _defaultPayMode = m),
                                ))
                            .toList(),
                      ),
                      const Divider(height: 22),
                      const Text('POS Order Webhook Endpoint URL', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      InkWell(
                        onTap: () => _copyText(webhookUrl, 'Webhook URL'),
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
                                child: Text(webhookUrl, style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
                              ),
                              const Icon(Icons.copy_rounded, size: 16, color: PosTheme.primary),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text('Direct Online Store Menu Link', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      InkWell(
                        onTap: () => _copyText(publicMenuUrl, 'Menu URL'),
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
                                child: Text(publicMenuUrl, style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
                              ),
                              const Icon(Icons.copy_rounded, size: 16, color: PosTheme.emerald),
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
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _savingConnect ? null : _savePartnerSettings,
                  icon: _savingConnect
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.save_rounded),
                  label: Text(
                    _savingConnect ? 'Saving Partner Connect...' : 'Save Swiggy & Zomato Settings',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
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
