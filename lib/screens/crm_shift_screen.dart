import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';
import '../widgets/pos_form_sheet.dart';

class CrmShiftController extends GetxController {
  CrmShiftController({
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  List<Map<String, dynamic>> customers = [];
  List<CouponModel> coupons = [];
  ShiftRegisterModel? openShift;
  LiveShiftStats? liveStats;
  List<ShiftRegisterModel> shiftHistory = [];
  bool loading = true;
  String? error;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  Future<void> load() async {
    loading = true;
    error = null;
    update();
    try {
      final results = await Future.wait([
        posApi.fetchCrm(session),
        posApi.fetchShift(session),
      ]);
      if (isClosed) return;
      final crm = results[0]
          as ({
            List<Map<String, dynamic>> customers,
            List<CouponModel> coupons,
          });
      final sh = results[1]
          as ({
            ShiftRegisterModel? openShift,
            LiveShiftStats? liveStats,
            List<ShiftRegisterModel> history,
          });
      customers = crm.customers;
      coupons = crm.coupons;
      openShift = sh.openShift;
      liveStats = sh.liveStats;
      shiftHistory = sh.history;
    } on PosApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Failed to load CRM & Shift.';
    } finally {
      loading = false;
      if (!isClosed) update();
    }
  }

  Future<void> openCreateCouponSheet(BuildContext context) async {
    final codeCtrl = TextEditingController();
    final valCtrl = TextEditingController(text: '10');
    final minCtrl = TextEditingController(text: '200');
    final type = 'PERCENT'.obs;

    final ok = await PosFormSheet.show<bool>(
      context,
      title: 'Create Promo Coupon',
      bodyBuilder: (ctx, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: codeCtrl,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Coupon Code (e.g. SAVE10) *',
            ),
          ),
          const SizedBox(height: 10),
          Obx(
            () => Row(
              children: [
                ChoiceChip(
                  label: const Text('% Percent'),
                  selected: type.value == 'PERCENT',
                  onSelected: (_) => type.value = 'PERCENT',
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('₹ Flat'),
                  selected: type.value == 'FLAT',
                  onSelected: (_) => type.value = 'FLAT',
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: valCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Discount Value',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: minCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Min Order ₹'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save Coupon'),
            ),
          ),
        ],
      ),
    );
    if (ok != true || codeCtrl.text.trim().isEmpty) return;
    try {
      await posApi.createCoupon(
        session,
        code: codeCtrl.text.trim(),
        discountType: type.value,
        discountValue: double.tryParse(valCtrl.text.trim()) ?? 10,
        minOrderAmount: double.tryParse(minCtrl.text.trim()) ?? 0,
      );
      if (!isClosed) await load();
    } on PosApiException catch (e) {
      if (!isClosed) AppToast.show(e.message);
    }
  }

  Future<void> openShiftModal(
    BuildContext context, {
    required bool isClose,
  }) async {
    final cashCtrl = TextEditingController(
      text: isClose && liveStats != null
          ? liveStats!.expectedCash.toStringAsFixed(0)
          : '1000',
    );
    final ok = await PosFormSheet.show<bool>(
      context,
      title: isClose ? 'Close Shift & Z-Report' : 'Open Register Shift',
      bodyBuilder: (ctx, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isClose && liveStats != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'Expected Cash in Drawer: ${formatInr(liveStats!.expectedCash)}',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: PosTheme.primary,
                ),
              ),
            ),
          TextField(
            controller: cashCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: isClose
                  ? 'Actual Counted Cash ₹ *'
                  : 'Opening Float Cash ₹ *',
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(isClose ? 'Close Day Shift' : 'Start Shift'),
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final val = double.tryParse(cashCtrl.text.trim()) ?? 0;
    try {
      if (isClose) {
        await posApi.closeShift(session, actualCash: val);
      } else {
        await posApi.openShift(session, openingCash: val);
      }
      if (!isClosed) await load();
    } on PosApiException catch (e) {
      if (!isClosed) AppToast.show(e.message);
    }
  }
}

class CrmShiftScreen extends StatelessWidget {
  const CrmShiftScreen({
    super.key,
    required this.posApi,
    required this.session,
    this.initialTab = 0,
  });

  final PosApi posApi;
  final UserSession session;
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    final feat = session.store?.features ?? const CategoryFeaturesModel();
    if (!feat.enableCrmLoyalty && !feat.enableShiftClose) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('CRM & Shift Close'),
          backgroundColor: PosTheme.ink,
          foregroundColor: Colors.white,
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'CRM & Shift Close module is disabled for this store by Super Admin.',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      );
    }

    return GetBuilder<CrmShiftController>(
      global: false,
      init: CrmShiftController(posApi: posApi, session: session),
      builder: (c) => DefaultTabController(
        length: 2,
        initialIndex: initialTab,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('CRM Loyalty & Shift Close'),
            backgroundColor: PosTheme.ink,
            foregroundColor: Colors.white,
            actions: [
              IconButton(
                icon: const AppIcon(HugeIcons.strokeRoundedRefresh),
                onPressed: c.load,
              ),
            ],
            bottom: const TabBar(
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white60,
              indicatorColor: PosTheme.primary,
              tabs: [
                Tab(text: 'CRM & Coupons'),
                Tab(text: 'Day Close (Z-Report)'),
              ],
            ),
          ),
          body: c.loading
              ? const Center(child: CircularProgressIndicator())
              : c.error != null
              ? Center(child: Text(c.error!))
              : TabBarView(
                  children: [
                    // Tab 1: CRM & Coupons
                    ListView(
                      padding: const EdgeInsets.all(14),
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Active Coupons (${c.coupons.length})',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                            FilledButton.icon(
                              onPressed: () => c.openCreateCouponSheet(context),
                              icon: const AppIcon(
                                HugeIcons.strokeRoundedAdd01,
                                size: 18,
                              ),
                              label: const Text('Add Coupon'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ...c.coupons.map(
                          (coupon) => Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              title: Text(
                                '${coupon.code} (${coupon.discountType == "PERCENT" ? "${coupon.discountValue.toInt()}%" : formatInr(coupon.discountValue)} OFF)',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              subtitle: Text(
                                'Min Order: ${formatInr(coupon.minOrderAmount)} · Used ${coupon.usedCount}x',
                              ),
                              trailing: AppIcon(
                                coupon.isActive
                                    ? HugeIcons.strokeRoundedCheckmarkBadge01
                                    : HugeIcons.strokeRoundedPauseCircle,
                                color: coupon.isActive
                                    ? PosTheme.emerald
                                    : PosTheme.muted,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Top Loyalty Customers (${c.customers.length})',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...c.customers.take(25).map(
                          (cu) => Card(
                            margin: const EdgeInsets.only(bottom: 6),
                            child: ListTile(
                              dense: true,
                              title: Text(
                                (cu['name'] ?? 'Customer').toString(),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                '${cu['phone'] ?? ''} · Visits: ${cu['visitCount'] ?? 1}',
                              ),
                              trailing: Text(
                                '${cu['loyaltyPoints'] ?? 0} pts',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  color: PosTheme.primary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    // Tab 2: Day Close Shift
                    ListView(
                      padding: const EdgeInsets.all(14),
                      children: [
                        if (c.openShift == null)
                          Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: PosTheme.border),
                            ),
                            child: Column(
                              children: [
                                const Text(
                                  'No Active Register Shift',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                FilledButton(
                                  onPressed: () =>
                                      c.openShiftModal(context, isClose: false),
                                  child: const Text('Open Cash Register Shift'),
                                ),
                              ],
                            ),
                          )
                        else
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: PosTheme.ink,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'LIVE OPEN SHIFT',
                                  style: TextStyle(
                                    color: Color(0xFF34D399),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 11,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Opening Cash: ${formatInr(c.openShift!.openingCash)}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                if (c.liveStats != null) ...[
                                  Text(
                                    'Sales: ${formatInr(c.liveStats!.totalSales)} (${c.liveStats!.invoiceCount} bills)',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 13,
                                    ),
                                  ),
                                  Text(
                                    'Expected Drawer: ${formatInr(c.liveStats!.expectedCash)}',
                                    style: const TextStyle(
                                      color: Colors.amberAccent,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 15,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 12),
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: PosTheme.primary,
                                    ),
                                    onPressed: () => c.openShiftModal(
                                      context,
                                      isClose: true,
                                    ),
                                    child: const Text(
                                      'Close Shift & Save Z-Report',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 16),
                        const Text(
                          'Shift History',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...c.shiftHistory.map(
                          (sh) => Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              title: Text(
                                '${sh.status} · Sales ${formatInr(sh.totalSales)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                'Open: ${formatInr(sh.openingCash)} · Variance: ${formatInr(sh.variance)}',
                              ),
                              trailing: Text('${sh.invoiceCount} bills'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
