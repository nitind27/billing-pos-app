import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../services/realtime_socket_service.dart';
import '../theme/pos_theme.dart';
import '../widgets/pos_filter_bar.dart';
import '../widgets/hospitality_table_card.dart';
import '../widgets/pos_form_sheet.dart';
import '../widgets/product_thumbnail.dart';
import 'receipt_sheet.dart';
import '../utils/app_toast.dart';
import 'package:hugeicons/hugeicons.dart';
import '../widgets/app_icon.dart';

class TablesKotScreenController extends GetxController {
  TablesKotScreenController({
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  List<DiningTableModel> tables = [];
  List<TableBillModel> tableBills = [];
  List<PosProduct> catalog = [];
  bool loading = true;
  String? error;
  int viewTab = 0; // 0 = Floor Tables, 1 = Customers & Bills List
  String areaFilter = 'ALL';
  String tableFilter = 'ALL';
  String customerQuery = '';
  String? paidBanner;
  String? newOrderNotice;
  final Set<String> _seenKotIds = {};
  final Set<String> _seenReadyKotIds = {};
  bool _firstLoadDone = false;
  String? settlingKotId;
  Timer? _liveTimer;
  StreamSubscription<StoreRealtimeEvent>? _realtimeSub;

  @override
  void onInit() {
    super.onInit();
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

  Future<void> load({bool silent = false}) async {
    if (!silent) {
      loading = tables.isEmpty;
      error = null;
      paidBanner = null;
      newOrderNotice = null;
      if (!isClosed) update();
    }
    try {
      final results = await Future.wait([
        posApi.fetchTablesOverview(session),
        if (!silent || catalog.isEmpty)
          posApi.fetchProducts(session, limit: 250).then((r) => r.products)
        else
          Future.value(catalog),
      ]);
      if (isClosed) return;
      final overview = results[0] as ({List<DiningTableModel> tables, List<TableBillModel> tableBills});
      final loadedTables = overview.tables;
      final loadedBills = overview.tableBills;
      final latestOrders = <String, KitchenOrderModel>{
        for (final t in loadedTables)
          for (final k in t.runningOrders) k.id: k,
      };
      final myNameLower = session.name.trim().toLowerCase();
      if (_firstLoadDone) {
        if (session.isWaiter) {
          // Waiter ONLY gets notified when Kitchen marks an order READY
          final readyArrived = latestOrders.values
              .where((k) => k.status == 'READY' && !_seenReadyKotIds.contains(k.id))
              .toList();
          if (readyArrived.isNotEmpty) {
            final first = readyArrived.first;
            newOrderNotice =
                'Order Ready: ${first.tableName ?? ""} · ${first.customerName} (${first.kotNo})';
          }
        } else if (session.canBill && !session.isChef) {
          // Cashier/Admin gets notified when new order arrives from someone else (not self)
          final arrived = latestOrders.entries
              .where((e) =>
                  !_seenKotIds.contains(e.key) &&
                  e.value.createdBy?.trim().toLowerCase() != myNameLower)
              .map((e) => e.value)
              .toList();
          if (arrived.isNotEmpty) {
            final first = arrived.first;
            newOrderNotice =
                'New Order: ${first.tableName ?? ""} · ${first.customerName} (${first.kotNo})';
          }
        }
      }
      _seenKotIds
        ..clear()
        ..addAll(latestOrders.keys);
      _seenReadyKotIds
        ..clear()
        ..addAll(latestOrders.values.where((k) => k.status == 'READY').map((k) => k.id));
      _firstLoadDone = true;
      tables = loadedTables;
      tableBills = loadedBills;
      catalog = results[1] as List<PosProduct>;
      if (!isClosed) update();
    } on PosApiException catch (e) {
      if (!isClosed && !silent) {
        error = e.message;
        update();
      }
    } catch (_) {
      if (!isClosed && !silent) {
        error = 'Failed to load floor plan.';
        update();
      }
    } finally {
      if (!isClosed && !silent) {
        loading = false;
        update();
      }
    }
  }

  Future<void> openCreateTableSheet(
    BuildContext context, {
    DiningTableModel? editing,
  }) async {
    final areaCtrl = TextEditingController(text: editing?.areaName ?? 'Main Hall');
    final nameCtrl = TextEditingController(text: editing?.tableName ?? '');
    final capCtrl = TextEditingController(text: (editing?.capacity ?? 4).toString());
    final ok = await PosFormSheet.show<bool>(
      context,
      title: editing == null ? 'Add Dining Table' : 'Manage Table ${editing.tableName}',
      bodyBuilder: (ctx, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: areaCtrl,
            decoration: const InputDecoration(labelText: 'Area / Section (Main Hall, AC, Garden)'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: nameCtrl,
            decoration: const InputDecoration(labelText: 'Table Name / Number (e.g. T5) *'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: capCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Seating Capacity (Seats)'),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              if (editing != null)
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: PosTheme.danger),
                    onPressed: () async {
                      try {
                        await posApi.deleteTable(session, editing.id);
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx, false);
                        load();
                      } on PosApiException catch (e) {
                        AppToast.show(e.message);
                      }
                    },
                    icon: const AppIcon(HugeIcons.strokeRoundedDelete02, size: 18),
                    label: const Text('Delete'),
                  ),
                ),
              if (editing != null) const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(editing == null ? 'Save Table' : 'Update Table'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    if (ok != true || nameCtrl.text.trim().isEmpty) return;
    try {
      if (editing != null) {
        await posApi.updateTable(
          session,
          tableId: editing.id,
          areaName: areaCtrl.text.trim().isEmpty ? 'Main Hall' : areaCtrl.text.trim(),
          tableName: nameCtrl.text.trim(),
          capacity: int.tryParse(capCtrl.text.trim()) ?? 4,
        );
      } else {
        await posApi.createTable(
          session,
          areaName: areaCtrl.text.trim().isEmpty ? 'Main Hall' : areaCtrl.text.trim(),
          tableName: nameCtrl.text.trim(),
          capacity: int.tryParse(capCtrl.text.trim()) ?? 4,
        );
      }
      load();
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.show(e.message);
      }
    }
  }

  Future<void> openTableActionSheet(
    BuildContext context,
    DiningTableModel table, {
    String? initialKotId,
  }) async {
    final runningKots = table.runningOrders;
    final activeKotId = RxnString(
      initialKotId ?? (runningKots.isNotEmpty ? runningKots.first.id : null),
    );
    final bookingStep = (runningKots.isNotEmpty ? 2 : 1).obs;
    final seatLabelCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final guestCtrl = TextEditingController(text: '2');
    final noteCtrl = TextEditingController();
    final customSabjiCtrl = TextEditingController();
    final searchCtrl = TextEditingController();
    final seatLabelText = ''.obs;
    final phoneText = ''.obs;
    final guestText = '2'.obs;
    final searchText = ''.obs;
    final thaliPickedSabjis = <String>[].obs;
    final selectedCat = 'ALL'.obs;
    final station = 'MAIN_KITCHEN'.obs;
    final payMode = 'CASH'.obs;
    final busy = false.obs;
    final mergedTableIds = <String>[].obs;
    final selectedMap = <String, double>{}.obs;

    final prodById = {for (final p in catalog) p.id: p};
    final cats = [
      'ALL',
      ...{
        for (final p in catalog)
          if (p.category.trim().isNotEmpty) p.category.trim(),
      },
    ];

    await PosFormSheet.show<void>(
      context,
      title: '${table.areaName} · Table ${table.tableName}',
      subtitle: runningKots.isEmpty
          ? 'Vacant · Pick Menu / Fixed Thali to Fire KOT'
          : '${runningKots.length} Seat / Party Order(s) • Same table multi-guest',
      bodyBuilder: (ctx, _) => Obx(() {
        final curActiveKotId = activeKotId.value;
        final curBookingStep = bookingStep.value;
        final curSelectedCat = selectedCat.value;
        final curStation = station.value;
        final curPayMode = payMode.value;
        final isBusy = busy.value;
        final q = searchText.value.trim().toLowerCase();
        final curGuestTxt = guestText.value;
        final curSeatTxt = seatLabelText.value;
        final curPhoneTxt = phoneText.value;
        final liveTable = tables.firstWhere(
          (x) => x.id == table.id,
          orElse: () => table,
        );
        final sheetRunningKots = liveTable.runningOrders;
        KitchenOrderModel? selectedKot;
        if (curActiveKotId != null) {
          for (final k in sheetRunningKots) {
            if (k.id == curActiveKotId) {
              selectedKot = k;
              break;
            }
          }
        }

        final filteredMenu = catalog.where((p) {
          if (curSelectedCat != 'ALL' && p.category.trim() != curSelectedCat) {
            return false;
          }
          if (q.isEmpty) return true;
          return p.name.toLowerCase().contains(q) ||
              p.category.toLowerCase().contains(q) ||
              p.sku.toLowerCase().contains(q) ||
              (p.packSize ?? '').toLowerCase().contains(q);
        }).toList();
        final hasThaliSelected = selectedMap.keys.any((id) {
          final p = prodById[id];
          if (p == null) return false;
          return p.unit.toLowerCase() == 'thali' ||
              p.name.toLowerCase().contains('thali') ||
              p.category.toLowerCase().contains('thali');
        });
        final sabjiChoices = <String>{
          ...catalog
              .where((p) =>
                  p.unit.toLowerCase() != 'thali' &&
                  (p.category.toLowerCase().contains('sabzi') ||
                      p.category.toLowerCase().contains('sabji') ||
                      p.category.toLowerCase().contains('dal')))
              .map((p) => p.name),
          'Paneer Butter Masala',
          'Mix Veg',
          'Dal Fry',
          'Aloo Matar',
          'Chole',
          'No Onion / Jain',
          'Extra Butter',
        }.take(12).toList();

        double draftSubtotal = 0;
        double draftGst = 0;
        for (final entry in selectedMap.entries) {
          final p = prodById[entry.key];
          if (p != null) {
            final line = p.sellingPrice * entry.value;
            draftSubtotal += line;
            draftGst += line * (p.gstRate / 100);
          }
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Multi-Seat Switcher (Allows multiple groups on same table number)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                  ...sheetRunningKots.asMap().entries.map((e) {
                    final kot = e.value;
                    final isSel = curActiveKotId == kot.id;
                    return ChoiceChip(
                        selected: isSel,
                        selectedColor: PosTheme.amber,
                        checkmarkColor: Colors.white,
                        label: Text(
                          '${kot.customerName} (${formatInr(kot.totalAmount)})',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: isSel ? Colors.white : PosTheme.ink,
                          ),
                        ),
                        onSelected: (_) {
                          activeKotId.value = kot.id;
                          bookingStep.value = 2;
                          selectedMap.clear();
                        },
                    );
                  }),
                  ChoiceChip(
                    selected: curActiveKotId == null,
                    selectedColor: PosTheme.emerald,
                    checkmarkColor: Colors.white,
                    label: Text(
                      sheetRunningKots.isEmpty ? '+ Book Order' : '+ Share Same Table (New Guest)',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: curActiveKotId == null ? Colors.white : PosTheme.emerald,
                      ),
                    ),
                    onSelected: (_) {
                      activeKotId.value = null;
                      bookingStep.value = 1;
                      selectedMap.clear();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),

            // Running Seat Summary + Status + Cash/UPI/Card Settle
            if (selectedKot != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: PosTheme.amberSoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: PosTheme.amber.withValues(alpha: 0.4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${selectedKot.customerName} · ${selectedKot.kotNo}',
                                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                              ),
                              if (selectedKot.notes?.isNotEmpty == true || selectedKot.createdBy?.isNotEmpty == true)
                                Text(
                                  [
                                    if (selectedKot.notes?.isNotEmpty == true) selectedKot.notes!,
                                    if (selectedKot.createdBy?.isNotEmpty == true) 'By ${selectedKot.createdBy!}',
                                  ].join(' · '),
                                  style: const TextStyle(fontSize: 11, color: PosTheme.slate, fontWeight: FontWeight.w600),
                                ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            selectedKot.status,
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ...selectedKot.items.map(
                      (it) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 1.5),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '• ${formatQtyClean(it.qty)} × ${it.productName} (${it.unit})',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            Text(
                              formatInr(it.qty * it.unitPrice),
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Divider(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Seat Running Total', style: TextStyle(fontWeight: FontWeight.w800)),
                        Text(
                          formatInr(selectedKot.totalAmount),
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: PosTheme.emerald),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      children: [
                        if (selectedKot.status == 'PREPARING')
                          ActionChip(
                            label: const Text('Mark READY', style: TextStyle(fontSize: 11)),
                            onPressed: isBusy
                                ? null
                                : () async {
                                    busy.value = true;
                                    try {
                                      await posApi.updateKotStatus(
                                        session,
                                        id: selectedKot!.id,
                                        status: 'READY',
                                      );
                                      if (!ctx.mounted) return;
                                      Navigator.pop(ctx);
                                      load();
                                    } finally {
                                      busy.value = false;
                                    }
                                  },
                          ),
                        if (selectedKot.status != 'SERVED')
                          ActionChip(
                            label: const Text('Mark SERVED', style: TextStyle(fontSize: 11)),
                            onPressed: isBusy
                                ? null
                                : () async {
                                    busy.value = true;
                                    try {
                                      await posApi.updateKotStatus(
                                        session,
                                        id: selectedKot!.id,
                                        status: 'SERVED',
                                      );
                                      if (!ctx.mounted) return;
                                      Navigator.pop(ctx);
                                      load();
                                    } finally {
                                      busy.value = false;
                                    }
                                  },
                          ),
                        if (session.canBill)
                          ActionChip(
                            label: const Text(
                              'Cancel / Delete Order',
                              style: TextStyle(fontSize: 11, color: PosTheme.danger, fontWeight: FontWeight.w800),
                            ),
                            onPressed: isBusy
                                ? null
                                : () async {
                                    final confirm = await showDialog<bool>(
                                      context: ctx,
                                      builder: (dCtx) => AlertDialog(
                                        title: const Text('Delete / Cancel Order?'),
                                        content: Text(
                                          '${selectedKot!.customerName} (${selectedKot.kotNo}) order delete/cancel karein?',
                                        ),
                                        actions: [
                                          TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Nahi')),
                                          FilledButton(
                                            style: FilledButton.styleFrom(backgroundColor: PosTheme.danger),
                                            onPressed: () => Navigator.pop(dCtx, true),
                                            child: const Text('Delete Order'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (confirm != true) return;
                                    busy.value = true;
                                    try {
                                      await posApi.deleteKot(session, selectedKot!.id);
                                      if (!ctx.mounted) return;
                                      Navigator.pop(ctx);
                                      load();
                                    } finally {
                                      busy.value = false;
                                    }
                                  },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            if (session.canBill) ...[
              const SizedBox(height: 8),
              Row(
                children: ['CASH', 'UPI', 'CARD'].map((pm) {
                  final sel = curPayMode == pm;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: ChoiceChip(
                        label: Center(
                          child: Text(pm, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                        ),
                        selected: sel,
                        onSelected: (_) => payMode.value = pm,
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 6),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: PosTheme.emerald),
                onPressed: isBusy
                    ? null
                    : () async {
                        busy.value = true;
                        try {
                          final inv = await posApi.createInvoice(
                            session,
                            {
                              'docType': 'TAX_INVOICE',
                              'orderType': 'DINE_IN',
                              'tableId': table.id,
                              'tableName': table.tableName,
                              'kotId': selectedKot!.id,
                              'kotNo': selectedKot.kotNo,
                              'customerName': selectedKot.customerName,
                              'paymentMode': curPayMode,
                              'cashPaid': curPayMode == 'CASH' ? selectedKot.totalAmount : 0,
                              'upiPaid': curPayMode == 'UPI' ? selectedKot.totalAmount : 0,
                              'cardPaid': curPayMode == 'CARD' ? selectedKot.totalAmount : 0,
                              'items': selectedKot.items
                                  .map((it) => {
                                        'productId': it.productId,
                                        'productName': it.productName,
                                        'unit': it.unit,
                                        'unitPrice': it.unitPrice,
                                        'gstRate': it.gstRate,
                                        'qty': it.qty,
                                        'discountPct': 0,
                                      })
                                  .toList(),
                            },
                          );
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          if (!isClosed) {
                            paidBanner =
                                'Payment Done ($curPayMode) · ${selectedKot.customerName} -> Bill ${inv.invoiceNo}';
                            update();
                          }
                          load();
                          if (context.mounted) {
                            ReceiptSheet.show(
                              context,
                              invoice: inv,
                              fallbackStore: session.store,
                            );
                          }
                        } on PosApiException catch (e) {
                          if (ctx.mounted) {
                            AppToast.show(e.message);
                          }
                        } finally {
                          busy.value = false;
                        }
                      },
                icon: const AppIcon(HugeIcons.strokeRoundedCheckmarkCircle02, size: 18),
                label: Text('Payment Done ($curPayMode · ${formatInr(selectedKot.totalAmount)})'),
              ),
              const SizedBox(height: 12),
            ] else
              const SizedBox(height: 10),
            ] else if (curBookingStep == 1) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: PosTheme.emeraldSoft.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: PosTheme.emerald.withValues(alpha: 0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      sheetRunningKots.isEmpty
                          ? 'Step 1 of 2 · Guest & Seat Info'
                          : 'Step 1 of 2 · Same Table Par Naye Guests Add Karein',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: PosTheme.emerald),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: seatLabelCtrl,
                      onChanged: (v) => seatLabelText.value = v,
                      decoration: const InputDecoration(
                        labelText: 'Customer Name * (e.g. Rahul, Family A)',
                        prefixIcon: AppIcon(HugeIcons.strokeRoundedUser, size: 18),
                        filled: true,
                        fillColor: Colors.white,
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: phoneCtrl,
                            keyboardType: TextInputType.phone,
                            onChanged: (v) => phoneText.value = v,
                            decoration: const InputDecoration(
                              labelText: 'Contact No. (Optional)',
                              prefixIcon: AppIcon(HugeIcons.strokeRoundedCall, size: 18),
                              filled: true,
                              fillColor: Colors.white,
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: guestCtrl,
                            keyboardType: TextInputType.number,
                            onChanged: (v) => guestText.value = v,
                            decoration: const InputDecoration(
                              labelText: 'Kitne Log',
                              filled: true,
                              fillColor: Colors.white,
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                      Wrap(
                      spacing: 6,
                      children: [1, 2, 3, 4, 6, 8].map((g) {
                        final sel = (int.tryParse(curGuestTxt.trim()) ?? 2) == g;
                        return ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          label: Text('$g Log', style: const TextStyle(fontSize: 11)),
                          selected: sel,
                          onSelected: (_) {
                            guestCtrl.text = '$g';
                            guestText.value = '$g';
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),
                    ...() {
                      final alreadySeated = sheetRunningKots.fold<int>(
                        0,
                        (s, k) => s + (k.guestCount ?? 1),
                      );
                      final vacantOthers = tables
                          .where((t) =>
                              t.id != liveTable.id &&
                              t.status == 'VACANT' &&
                              t.runningOrders.isEmpty)
                          .toList();
                      final selectedMergedIds = mergedTableIds.toList();
                      final extraCap = selectedMergedIds.fold<int>(0, (sum, id) {
                        final match = tables.where((x) => x.id == id);
                        return sum + (match.isEmpty ? 0 : match.first.capacity);
                      });
                      final effectiveCap = liveTable.capacity + extraCap;
                      final remainingSeats =
                          (effectiveCap - alreadySeated).clamp(0, 999);
                      final reqGuests = int.tryParse(curGuestTxt.trim()) ?? 2;
                      final overLimit = reqGuests < 1 || reqGuests > remainingSeats;
                      final combinedName = [
                        liveTable.tableName,
                        ...selectedMergedIds.map((id) {
                          final m = tables.where((x) => x.id == id);
                          return m.isEmpty ? '' : m.first.tableName;
                        }).where((s) => s.isNotEmpty),
                      ].join(' + ');

                      return [
                        if (vacantOthers.isNotEmpty && alreadySeated == 0) ...[
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: PosTheme.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Merge Extra Table ($combinedName · $effectiveCap seats)',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: PosTheme.ink,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: vacantOthers.map((vt) {
                                    final picked = mergedTableIds.contains(vt.id);
                                    return FilterChip(
                                      visualDensity: VisualDensity.compact,
                                      selected: picked,
                                      label: Text(
                                        '${vt.tableName} (${vt.capacity})',
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      onSelected: (v) {
                                        if (v) {
                                          mergedTableIds.add(vt.id);
                                        } else {
                                          mergedTableIds.remove(vt.id);
                                        }
                                      },
                                    );
                                  }).toList(),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (overLimit) ...[
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEE2E2),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: PosTheme.danger),
                            ),
                            child: Text(
                              reqGuests < 1
                                  ? 'Kam se kam 1 guest select karein.'
                                  : 'Seat limit exceeded! $combinedName me sirf $remainingSeats seat available hai (Capacity: $effectiveCap, Seated: $alreadySeated). Extra table merge karein ya seats kam karein.',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: PosTheme.danger,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: PosTheme.ink),
                          onPressed: overLimit ? null : () => bookingStep.value = 2,
                          icon: const AppIcon(HugeIcons.strokeRoundedRestaurant01, size: 18),
                          label: const Text('Step 2: Pick Menu & Thali Items →'),
                        ),
                      ];
                    }(),
                  ],
                ),
              ),
            ],

            if (selectedKot != null || curBookingStep == 2) ...[
              if (selectedKot == null)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: PosTheme.bg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${curSeatTxt.trim().isEmpty ? "Guest" : curSeatTxt.trim()}${curPhoneTxt.trim().isNotEmpty ? " · 📞 ${curPhoneTxt.trim()}" : ""} · ${curGuestTxt.trim().isEmpty ? "2" : curGuestTxt.trim()} Log',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => bookingStep.value = 1,
                        child: const Text('Edit Guest Info', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                ),
              Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  selectedKot != null
                      ? 'Add More Items to ${selectedKot.customerName}'
                      : 'Select Menu / Fixed Thali Items',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
                DropdownButton<String>(
                  value: curStation,
                  underline: const SizedBox.shrink(),
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: PosTheme.ink),
                  items: const [
                    DropdownMenuItem(value: 'MAIN_KITCHEN', child: Text('Main Kitchen')),
                    DropdownMenuItem(value: 'TANDOOR', child: Text('Tandoor')),
                    DropdownMenuItem(value: 'BAR', child: Text('Beverage / Bar')),
                    DropdownMenuItem(value: 'BAKERY', child: Text('Bakery')),
                  ],
                  onChanged: (v) {
                    if (v != null) station.value = v;
                  },
                ),
              ],
            ),
            const SizedBox(height: 6),
            TextField(
              controller: searchCtrl,
              onChanged: (v) => searchText.value = v,
              decoration: const InputDecoration(
                hintText: 'Search dish, Thali, shortcode...',
                prefixIcon: AppIcon(HugeIcons.strokeRoundedSearch01, size: 18),
                isDense: true,
              ),
            ),
            const SizedBox(height: 6),
            PosFilterBar<String>(
              height: 32,
              activeColor: const Color(0xFFEA580C),
              selected: curSelectedCat,
              options: cats
                  .map((catName) => PosFilterOption<String>(
                        value: catName,
                        label: catName,
                      ))
                  .toList(),
              onSelected: (v) => selectedCat.value = v,
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 205,
              child: ListView.separated(
                itemCount: filteredMenu.length,
                separatorBuilder: (_, _) => const SizedBox(height: 6),
                itemBuilder: (_, i) {
                  final p = filteredMenu[i];
                  final qty = selectedMap[p.id] ?? 0;
                  final subTag = p.packSize?.isNotEmpty == true
                      ? '${p.category} · ${p.packSize}'
                      : p.category;
                  final foodCol = (p.color ?? '').toLowerCase().contains('non')
                      ? const Color(0xFFDC2626)
                      : (p.color ?? '').toLowerCase().contains('egg')
                      ? const Color(0xFFD97706)
                      : const Color(0xFF15803D);

                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                    decoration: BoxDecoration(
                      color: qty > 0 ? const Color(0xFFFFF7ED) : Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: qty > 0
                            ? const Color(0xFFF97316)
                            : const Color(0xFFE8EDF3),
                      ),
                    ),
                    child: Row(
                      children: [
                        ProductThumbnail(
                          serverUrl: session.serverUrl,
                          imageUrl: p.imageUrl,
                          width: 48,
                          height: 44,
                          borderRadius: 9,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                  color: PosTheme.ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: foodCol,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      subTag,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: PosTheme.muted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          formatInr(p.sellingPrice),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF15803D),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (qty > 0)
                          Container(
                            height: 28,
                            decoration: BoxDecoration(
                              color: const Color(0xFFF97316),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                InkWell(
                                  borderRadius: BorderRadius.circular(99),
                                  onTap: () {
                                    if (qty <= 1) {
                                      selectedMap.remove(p.id);
                                    } else {
                                      selectedMap[p.id] = qty - 1;
                                    }
                                  },
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                                    child: AppIcon(
                                      HugeIcons.strokeRoundedRemove01,
                                      size: 13,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                Text(
                                  formatQtyClean(qty),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                InkWell(
                                  borderRadius: BorderRadius.circular(99),
                                  onTap: () => selectedMap[p.id] = qty + 1,
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                                    child: AppIcon(
                                      HugeIcons.strokeRoundedAdd01,
                                      size: 13,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          InkWell(
                            borderRadius: BorderRadius.circular(99),
                            onTap: () => selectedMap[p.id] = 1,
                            child: Container(
                              height: 28,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF97316),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AppIcon(
                                    HugeIcons.strokeRoundedAddCircle,
                                    size: 13,
                                    color: Colors.white,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'Add',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            if (selectedKot == null) ...[
              if (hasThaliSelected) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: PosTheme.amberSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Thali me kaunsi Sabji / Choice deni hai (Jitni chahiye tap karein):',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: sabjiChoices.map((s) {
                          final picked = thaliPickedSabjis.contains(s);
                          return FilterChip(
                            visualDensity: VisualDensity.compact,
                            selected: picked,
                            label: Text(s, style: const TextStyle(fontSize: 10.5)),
                            onSelected: (v) {
                              if (v) {
                                thaliPickedSabjis.add(s);
                              } else {
                                thaliPickedSabjis.remove(s);
                              }
                              noteCtrl.text = 'Thali: ${thaliPickedSabjis.join(" + ")}';
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: customSabjiCtrl,
                              decoration: const InputDecoration(
                                hintText: 'Aur sabji likhein (e.g. Bhindi Masala)',
                                isDense: true,
                                fillColor: Colors.white,
                                filled: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          FilledButton.tonal(
                            onPressed: () {
                              final t = customSabjiCtrl.text.trim();
                              if (t.isEmpty) return;
                              thaliPickedSabjis.add(t);
                              noteCtrl.text = 'Thali: ${thaliPickedSabjis.join(" + ")}';
                              customSabjiCtrl.clear();
                            },
                            child: const Text('+ Add'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 6),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Kitchen Note / Thali Sabji Details',
                  isDense: true,
                ),
              ),
            ],
            if (selectedMap.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: PosTheme.emeraldSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Auto Calc (${selectedMap.length} item${selectedMap.length > 1 ? "s" : ""} + GST ~${formatInr(draftGst)})',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: PosTheme.emerald),
                    ),
                    Text(
                      formatInr(draftSubtotal),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: PosTheme.emerald),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: selectedMap.isEmpty ||
                      isBusy ||
                      (selectedKot == null &&
                          ((int.tryParse(curGuestTxt.trim()) ?? 2) < 1 ||
                              (int.tryParse(curGuestTxt.trim()) ?? 2) >
                                  (liveTable.capacity +
                                      mergedTableIds.fold<int>(0, (sum, id) {
                                        final match = tables.where((x) => x.id == id);
                                        return sum + (match.isEmpty ? 0 : match.first.capacity);
                                      }) -
                                      sheetRunningKots.fold<int>(
                                          0, (s, k) => s + (k.guestCount ?? 1)))))
                  ? null
                  : () async {
                      busy.value = true;
                      final items = selectedMap.entries.map((e) {
                        final p = prodById[e.key]!;
                        return {
                          'productId': p.id,
                          'productName': p.name,
                          'unit': p.unit,
                          'qty': e.value,
                          'unitPrice': p.sellingPrice,
                          'gstRate': p.gstRate,
                          'station': curStation,
                        };
                      }).toList();
                      try {
                        posApi.realtime.markLocalOrderFired();
                        if (selectedKot != null) {
                          await posApi.appendKotItems(
                            session,
                            kotId: selectedKot.id,
                            appendItems: items,
                          );
                        } else {
                          final seatTxt = seatLabelCtrl.text.trim();
                          final cust = seatTxt.isNotEmpty
                              ? seatTxt
                              : '${table.tableName} · Seat ${String.fromCharCode(65 + sheetRunningKots.length.clamp(0, 25))}';
                          final created = await posApi.fireKot(session, {
                            'orderType': 'DINE_IN',
                            'channel': 'COUNTER',
                            'station': curStation,
                            'tableId': table.id,
                            'tableName': table.tableName,
                            if (mergedTableIds.isNotEmpty)
                              'mergedTableIds': mergedTableIds.toList(),
                            'customerName': cust,
                            if (phoneCtrl.text.trim().isNotEmpty)
                              'customerPhone': phoneCtrl.text.trim(),
                            'guestCount': int.tryParse(guestCtrl.text.trim()) ?? 2,
                            if (noteCtrl.text.trim().isNotEmpty) 'notes': noteCtrl.text.trim(),
                            'items': items,
                          });
                          _seenKotIds.add(created.id);
                        }
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        load();
                      } on PosApiException catch (e) {
                        if (ctx.mounted) {
                          AppToast.show(e.message);
                        }
                      } finally {
                        busy.value = false;
                      }
                    },
              icon: const AppIcon(HugeIcons.strokeRoundedFire, size: 18),
              label: Text(
                selectedKot != null
                    ? 'Add to ${selectedKot.customerName} KOT (${formatInr(draftSubtotal)})'
                    : 'Fire Order to Kitchen (${formatInr(draftSubtotal)})',
              ),
            ),
            ],
          ],
        );
      }),
    );
  }
}

class TablesKotScreen extends StatelessWidget {
  const TablesKotScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<TablesKotScreenController>(
      global: false,
      init: TablesKotScreenController(posApi: posApi, session: session),
      builder: (c) => _buildContent(context, c),
    );
  }

  Widget _buildContent(BuildContext context, TablesKotScreenController c) {
    final feat = session.store?.features ?? const CategoryFeaturesModel();
    if (!feat.enableTablesKot) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Tables & Floor Plan'),
          backgroundColor: PosTheme.ink,
          foregroundColor: Colors.white,
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Tables & KOT module is disabled for this store by Super Admin.',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      );
    }

    final areas = {'ALL', ...c.tables.map((t) => t.areaName)}.toList();
    int naturalTableCmp(String a, String b) {
      final na = int.tryParse(a.replaceAll(RegExp(r'[^0-9]'), ''));
      final nb = int.tryParse(b.replaceAll(RegExp(r'[^0-9]'), ''));
      final pa = a.replaceAll(RegExp(r'[0-9]'), '').toLowerCase();
      final pb = b.replaceAll(RegExp(r'[0-9]'), '').toLowerCase();
      if (pa == pb && na != null && nb != null) return na.compareTo(nb);
      return a.toLowerCase().compareTo(b.toLowerCase());
    }
    final filtered = (c.areaFilter == 'ALL'
        ? List<DiningTableModel>.from(c.tables)
        : c.tables.where((t) => t.areaName == c.areaFilter).toList())
      ..sort((a, b) => naturalTableCmp(a.tableName, b.tableName));
    final runningCount = c.tables.where((t) => t.status != 'VACANT').length;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          session.isWaiter
              ? 'Waiter · Book Table Order'
              : 'Tables & Counter Payments',
        ),
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        actions: [
          if (session.canBill)
            IconButton(
              icon: const AppIcon(HugeIcons.strokeRoundedAdd01),
              onPressed: () => c.openCreateTableSheet(context),
            ),
          IconButton(icon: const AppIcon(HugeIcons.strokeRoundedRefresh), onPressed: c.load),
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
                  if (c.newOrderNotice != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: PosTheme.ink,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const AppIcon(HugeIcons.strokeRoundedNotification02, color: PosTheme.primaryBright, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              c.newOrderNotice!,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12),
                            ),
                          ),
                          InkWell(
                            onTap: () { c.newOrderNotice = null; c.update(); },
                            child: const AppIcon(HugeIcons.strokeRoundedCancel01, color: Colors.white70, size: 18),
                          ),
                        ],
                      ),
                    ),
                  if (c.paidBanner != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: PosTheme.emeraldSoft,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: PosTheme.emerald),
                      ),
                      child: Row(
                        children: [
                          const AppIcon(HugeIcons.strokeRoundedCheckmarkCircle02, color: PosTheme.emerald, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              c.paidBanner!,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                                color: PosTheme.emerald,
                              ),
                            ),
                          ),
                          InkWell(
                            onTap: () { c.paidBanner = null; c.update(); },
                            child: const AppIcon(HugeIcons.strokeRoundedCancel01, color: PosTheme.emerald, size: 18),
                          ),
                        ],
                      ),
                    ),
                  if (session.canBill && runningCount > 0) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: PosTheme.emerald.withValues(alpha: 0.4)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Counter Payment Done (Search Customer Name)',
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            onChanged: (v) { c.customerQuery = v; c.update(); },
                            decoration: const InputDecoration(
                              hintText: 'Customer naam ya table search karein (e.g. Rahul)...',
                              prefixIcon: AppIcon(HugeIcons.strokeRoundedSearch01, size: 18),
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...() {
                            final q = c.customerQuery.trim().toLowerCase();
                            final seenPendingIds = <String>{};
                            final pending = <({DiningTableModel table, KitchenOrderModel kot})>[
                              for (final t in c.tables)
                                for (final k in t.runningOrders)
                                  if (seenPendingIds.add(k.id) &&
                                      (q.isEmpty ||
                                          k.customerName.toLowerCase().contains(q) ||
                                          (k.customerPhone ?? '').toLowerCase().contains(q) ||
                                          (k.tableName ?? t.tableName).toLowerCase().contains(q) ||
                                          k.kotNo.toLowerCase().contains(q)))
                                    (table: t, kot: k),
                            ];
                            return pending.map((pair) {
                              final t = pair.table;
                              final k = pair.kot;
                              return Container(
                                margin: const EdgeInsets.only(top: 6),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: PosTheme.amberSoft,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${k.customerName} · ${k.tableName ?? t.tableName} (${k.kotNo})',
                                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5),
                                          ),
                                        ),
                                        Text(
                                          formatInr(k.totalAmount),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 13,
                                            color: PosTheme.emerald,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: ['CASH', 'UPI', 'CARD'].map((pm) {
                                        return Expanded(
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 2),
                                            child: FilledButton(
                                              style: FilledButton.styleFrom(
                                                backgroundColor: pm == 'UPI'
                                                    ? const Color(0xFF4F46E5)
                                                    : pm == 'CASH'
                                                    ? PosTheme.emerald
                                                    : PosTheme.ink,
                                                padding: const EdgeInsets.symmetric(vertical: 6),
                                                minimumSize: Size.zero,
                                              ),
                                              onPressed: c.settlingKotId == k.id
                                                  ? null
                                                  : () async {
                                                      { c.settlingKotId = k.id; c.update(); }
                                                      try {
                                                        final inv = await posApi.createInvoice(
                                                          session,
                                                          {
                                                            'docType': 'TAX_INVOICE',
                                                            'orderType': 'DINE_IN',
                                                            'tableId': t.id,
                                                            'tableName': k.tableName ?? t.tableName,
                                                            'kotId': k.id,
                                                            'kotNo': k.kotNo,
                                                            'customerName': k.customerName,
                                                            'paymentMode': pm,
                                                            'cashPaid': pm == 'CASH' ? k.totalAmount : 0,
                                                            'upiPaid': pm == 'UPI' ? k.totalAmount : 0,
                                                            'cardPaid': pm == 'CARD' ? k.totalAmount : 0,
                                                            'items': k.items
                                                                .map((it) => {
                                                                      'productId': it.productId,
                                                                      'productName': it.productName,
                                                                      'unit': it.unit,
                                                                      'unitPrice': it.unitPrice,
                                                                      'gstRate': it.gstRate,
                                                                      'qty': it.qty,
                                                                      'discountPct': 0,
                                                                    })
                                                                .toList(),
                                                          },
                                                        );
                                                        if (c.isClosed) return;
                                                        c.load();
                                                        if (!context.mounted) return;
                                                        ReceiptSheet.show(
                                                          context,
                                                          invoice: inv,
                                                          fallbackStore: session.store,
                                                        );
                                                      } on PosApiException catch (e) {
                                                        AppToast.show(e.message);
                                                      } finally {
                                                        if (!c.isClosed) { c.settlingKotId = null; c.update(); }
                                                      }
                                                    },
                                              child: Text(
                                                '$pm Done',
                                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                                              ),
                                            ),
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ],
                                ),
                              );
                            }).toList();
                          }(),
                        ],
                      ),
                    ),
                  ],
                  PosSegmentedTabs(
                    labels: [
                      'Floor Tables (${c.tables.length})',
                      'Bills (${c.tables.fold<int>(0, (s, t) => s + t.runningOrders.length) + c.tableBills.length})',
                    ],
                    selectedIndex: c.viewTab,
                    onSelected: (i) {
                      c.viewTab = i;
                      c.update();
                    },
                  ),
                  const SizedBox(height: 10),
                  if (c.viewTab == 1) ...[
                    TextField(
                      onChanged: (v) { c.customerQuery = v; c.update(); },
                      decoration: const InputDecoration(
                        hintText: 'Customer name, mobile, table no (T1) ya bill no search...',
                        prefixIcon: AppIcon(HugeIcons.strokeRoundedSearch01, size: 18),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    PosFilterBar<String>(
                      height: 32,
                      activeColor: PosTheme.ink,
                      selected: c.tableFilter,
                      options: [
                        const PosFilterOption<String>(value: 'ALL', label: 'All Tables'),
                        ...c.tables.map((t) => PosFilterOption<String>(
                              value: t.tableName,
                              label: t.tableName,
                              dotColor: t.runningOrders.isNotEmpty
                                  ? PosTheme.amber
                                  : PosTheme.emerald,
                            )),
                      ],
                      onSelected: (tn) {
                        c.tableFilter = tn;
                        c.update();
                      },
                    ),
                    const SizedBox(height: 10),
                    ...() {
                      final q = c.customerQuery.trim().toLowerCase();
                      final seenActiveIds = <String>{};
                      final activeRows = <({DiningTableModel table, KitchenOrderModel kot})>[
                        for (final t in c.tables)
                          if (c.tableFilter == 'ALL' || t.tableName == c.tableFilter)
                            for (final k in t.runningOrders)
                              if (seenActiveIds.add(k.id) &&
                                  (q.isEmpty ||
                                      k.customerName.toLowerCase().contains(q) ||
                                      (k.customerPhone ?? '').toLowerCase().contains(q) ||
                                      (k.tableName ?? t.tableName).toLowerCase().contains(q) ||
                                      k.kotNo.toLowerCase().contains(q)))
                                (table: t, kot: k),
                      ];
                      final paidRows = c.tableBills.where((b) {
                        if (c.tableFilter != 'ALL' &&
                            (b.tableName ?? '').trim().toLowerCase() != c.tableFilter.trim().toLowerCase()) {
                          return false;
                        }
                        if (q.isEmpty) return true;
                        return b.customerName.toLowerCase().contains(q) ||
                            (b.customerPhone ?? '').toLowerCase().contains(q) ||
                            (b.tableName ?? '').toLowerCase().contains(q) ||
                            b.invoiceNo.toLowerCase().contains(q);
                      }).toList();

                      return [
                        Text(
                          'UNPAID CUSTOMERS ON TABLES (${activeRows.length})',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: PosTheme.amber),
                        ),
                        const SizedBox(height: 6),
                        if (activeRows.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text('Koi unpaid table customer nahi mila.', style: TextStyle(fontSize: 12, color: PosTheme.muted)),
                          )
                        else
                          ...activeRows.map((pair) {
                            final t = pair.table;
                            final k = pair.kot;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: PosTheme.amber, width: 1.2),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: PosTheme.ink,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          t.tableName,
                                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${k.customerName}${k.customerPhone?.isNotEmpty == true ? " · 📞 ${k.customerPhone!}" : ""}',
                                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                                        ),
                                      ),
                                      Text(
                                        formatInr(k.totalAmount),
                                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: PosTheme.emerald),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${k.kotNo} · ${k.status} · ${k.items.map((it) => "${formatQtyClean(it.qty)}× ${it.productName}").join(", ")}',
                                    style: const TextStyle(fontSize: 11.5, color: PosTheme.slate),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      OutlinedButton(
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                          minimumSize: Size.zero,
                                        ),
                                        onPressed: () => c.openTableActionSheet(context, t, initialKotId: k.id),
                                        child: const Text('Add / Manage', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                                      ),
                                      if (session.canBill) ...[
                                        const SizedBox(width: 6),
                                        ...['CASH', 'UPI', 'CARD'].map((pm) => Expanded(
                                              child: Padding(
                                                padding: const EdgeInsets.symmetric(horizontal: 2),
                                                child: FilledButton(
                                                  style: FilledButton.styleFrom(
                                                    backgroundColor: pm == 'UPI'
                                                        ? const Color(0xFF4F46E5)
                                                        : pm == 'CASH'
                                                        ? PosTheme.emerald
                                                        : PosTheme.ink,
                                                    padding: const EdgeInsets.symmetric(vertical: 6),
                                                    minimumSize: Size.zero,
                                                  ),
                                                  onPressed: c.settlingKotId == k.id
                                                      ? null
                                                      : () async {
                                                          { c.settlingKotId = k.id; c.update(); }
                                                          try {
                                                            final inv = await posApi.createInvoice(
                                                              session,
                                                              {
                                                                'docType': 'TAX_INVOICE',
                                                                'orderType': 'DINE_IN',
                                                                'tableId': t.id,
                                                                'tableName': k.tableName ?? t.tableName,
                                                                'kotId': k.id,
                                                                'kotNo': k.kotNo,
                                                                'customerName': k.customerName,
                                                                if (k.customerPhone != null) 'customerPhone': k.customerPhone,
                                                                'paymentMode': pm,
                                                                'cashPaid': pm == 'CASH' ? k.totalAmount : 0,
                                                                'upiPaid': pm == 'UPI' ? k.totalAmount : 0,
                                                                'cardPaid': pm == 'CARD' ? k.totalAmount : 0,
                                                                'items': k.items
                                                                    .map((it) => {
                                                                          'productId': it.productId,
                                                                          'productName': it.productName,
                                                                          'unit': it.unit,
                                                                          'unitPrice': it.unitPrice,
                                                                          'gstRate': it.gstRate,
                                                                          'qty': it.qty,
                                                                          'discountPct': 0,
                                                                        })
                                                                    .toList(),
                                                              },
                                                            );
                                                            if (c.isClosed) return;
                                                            c.load();
                                                            if (!context.mounted) return;
                                                            ReceiptSheet.show(
                                                              context,
                                                              invoice: inv,
                                                              fallbackStore: session.store,
                                                            );
                                                          } on PosApiException catch (e) {
                                                            AppToast.show(e.message);
                                                          } finally {
                                                            if (!c.isClosed) { c.settlingKotId = null; c.update(); }
                                                          }
                                                        },
                                                  child: Text(pm, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800)),
                                                ),
                                              ),
                                            )),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            );
                          }),
                        const SizedBox(height: 12),
                        Text(
                          'PAID BILLS BY TABLE & CUSTOMER (${paidRows.length})',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: PosTheme.emerald),
                        ),
                        const SizedBox(height: 6),
                        if (paidRows.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text('Abhi koi paid table bill nahi hai.', style: TextStyle(fontSize: 12, color: PosTheme.muted)),
                          )
                        else
                          ...paidRows.map((b) => Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: PosTheme.emerald.withValues(alpha: 0.4)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        if (b.tableName?.isNotEmpty == true)
                                          Container(
                                            margin: const EdgeInsets.only(right: 6),
                                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: PosTheme.emeraldSoft,
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              b.tableName!,
                                              style: const TextStyle(color: PosTheme.emerald, fontWeight: FontWeight.w900, fontSize: 11),
                                            ),
                                          ),
                                        Expanded(
                                          child: Text(
                                            '${b.customerName}${b.customerPhone?.isNotEmpty == true ? " · ${b.customerPhone!}" : ""}',
                                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                                          ),
                                        ),
                                        Text(
                                          '${formatInr(b.grandTotal)} (${b.paymentMode})',
                                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5, color: PosTheme.emerald),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      'Bill #${b.invoiceNo}${b.kotNo?.isNotEmpty == true ? " · ${b.kotNo!}" : ""}${b.itemSummary.isNotEmpty ? " · ${b.itemSummary}" : ""}',
                                      style: const TextStyle(fontSize: 11, color: PosTheme.slate),
                                    ),
                                  ],
                                ),
                              )),
                      ];
                    }(),
                  ] else ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${c.tables.length} tables  ·  $runningCount running',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: PosTheme.ink),
                        ),
                      ),
                      _FloorLegend(color: const Color(0xFF0D9488), label: 'Free'),
                      const SizedBox(width: 8),
                      _FloorLegend(color: const Color(0xFFEA580C), label: 'Occupied'),
                      const SizedBox(width: 8),
                      _FloorLegend(color: PosTheme.emerald, label: 'Ready'),
                    ],
                  ),
                  const SizedBox(height: 8),
                  PosFilterBar<String>(
                    height: 34,
                    activeColor: PosTheme.ink,
                    selected: c.areaFilter,
                    options: areas
                        .map((a) => PosFilterOption<String>(
                              value: a,
                              label: a == 'ALL' ? 'All Areas' : a,
                              count: a == 'ALL'
                                  ? c.tables.length
                                  : c.tables.where((t) => t.areaName == a).length,
                            ))
                        .toList(),
                    onSelected: (a) {
                      c.areaFilter = a;
                      c.update();
                    },
                  ),
                  const SizedBox(height: 10),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = constraints.maxWidth >= 600 ? 3 : 2;
                      return GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          mainAxisExtent: 176,
                        ),
                        itemCount: filtered.length,
                        itemBuilder: (_, i) {
                          final t = filtered[i];
                          return HospitalityTableCard(
                            table: t,
                            onTap: () => c.openTableActionSheet(context, t),
                            onEdit: session.canBill
                                ? () => c.openCreateTableSheet(context, editing: t)
                                : null,
                          );
                        },
                      );
                    },
                  ),
                  ],
                ],
              ),
            ),
    );
  }
}

class _FloorLegend extends StatelessWidget {
  const _FloorLegend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: PosTheme.muted,
          ),
        ),
      ],
    );
  }
}