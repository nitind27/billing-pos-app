import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/pos_form_sheet.dart';

class CrmShiftScreen extends StatefulWidget {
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
  State<CrmShiftScreen> createState() => _CrmShiftScreenState();
}

class _CrmShiftScreenState extends State<CrmShiftScreen> {
  List<Map<String, dynamic>> _customers = [];
  List<CouponModel> _coupons = [];
  ShiftRegisterModel? _openShift;
  LiveShiftStats? _liveStats;
  List<ShiftRegisterModel> _shiftHistory = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.posApi.fetchCrm(widget.session),
        widget.posApi.fetchShift(widget.session),
      ]);
      if (!mounted) return;
      final crm = results[0] as ({List<Map<String, dynamic>> customers, List<CouponModel> coupons});
      final sh = results[1]
          as ({
            ShiftRegisterModel? openShift,
            LiveShiftStats? liveStats,
            List<ShiftRegisterModel> history,
          });
      setState(() {
        _customers = crm.customers;
        _coupons = crm.coupons;
        _openShift = sh.openShift;
        _liveStats = sh.liveStats;
        _shiftHistory = sh.history;
      });
    } on PosApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to load CRM & Shift.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openCreateCouponSheet() async {
    final codeCtrl = TextEditingController();
    final valCtrl = TextEditingController(text: '10');
    final minCtrl = TextEditingController(text: '200');
    String type = 'PERCENT';

    final ok = await PosFormSheet.show<bool>(
      context,
      title: 'Create Promo Coupon',
      bodyBuilder: (ctx, setSheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: codeCtrl,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Coupon Code (e.g. SAVE10) *'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                ChoiceChip(
                  label: const Text('% Percent'),
                  selected: type == 'PERCENT',
                  onSelected: (_) => setSheet(() => type = 'PERCENT'),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('₹ Flat'),
                  selected: type == 'FLAT',
                  onSelected: (_) => setSheet(() => type = 'FLAT'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: valCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Discount Value'),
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
      await widget.posApi.createCoupon(
        widget.session,
        code: codeCtrl.text.trim(),
        discountType: type,
        discountValue: double.tryParse(valCtrl.text.trim()) ?? 10,
        minOrderAmount: double.tryParse(minCtrl.text.trim()) ?? 0,
      );
      _load();
    } on PosApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _openShiftModal({required bool isClose}) async {
    final cashCtrl = TextEditingController(
      text: isClose && _liveStats != null ? _liveStats!.expectedCash.toStringAsFixed(0) : '1000',
    );
    final ok = await PosFormSheet.show<bool>(
      context,
      title: isClose ? 'Close Shift & Z-Report' : 'Open Register Shift',
      bodyBuilder: (ctx, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isClose && _liveStats != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'Expected Cash in Drawer: ${formatInr(_liveStats!.expectedCash)}',
                style: const TextStyle(fontWeight: FontWeight.w800, color: PosTheme.primary),
              ),
            ),
          TextField(
            controller: cashCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: isClose ? 'Actual Counted Cash ₹ *' : 'Opening Float Cash ₹ *',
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
        await widget.posApi.closeShift(widget.session, actualCash: val);
      } else {
        await widget.posApi.openShift(widget.session, openingCash: val);
      }
      _load();
    } on PosApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final feat = widget.session.store?.features ?? const CategoryFeaturesModel();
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

    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('CRM Loyalty & Shift Close'),
          backgroundColor: PosTheme.ink,
          foregroundColor: Colors.white,
          actions: [
            IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _load),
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
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(child: Text(_error!))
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
                            'Active Coupons (${_coupons.length})',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                          ),
                          FilledButton.icon(
                            onPressed: _openCreateCouponSheet,
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Add Coupon'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ..._coupons.map(
                        (c) => Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            title: Text(
                              '${c.code} (${c.discountType == "PERCENT" ? "${c.discountValue.toInt()}%" : formatInr(c.discountValue)} OFF)',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                            subtitle: Text('Min Order: ${formatInr(c.minOrderAmount)} · Used ${c.usedCount}x'),
                            trailing: Icon(
                              c.isActive ? Icons.verified_rounded : Icons.pause_circle_outline,
                              color: c.isActive ? PosTheme.emerald : PosTheme.muted,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Top Loyalty Customers (${_customers.length})',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                      const SizedBox(height: 8),
                      ..._customers.take(25).map(
                        (cu) => Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            dense: true,
                            title: Text((cu['name'] ?? 'Customer').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text('${cu['phone'] ?? ''} · Visits: ${cu['visitCount'] ?? 1}'),
                            trailing: Text(
                              '${cu['loyaltyPoints'] ?? 0} pts',
                              style: const TextStyle(fontWeight: FontWeight.w900, color: PosTheme.primary),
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
                      if (_openShift == null)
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
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                              ),
                              const SizedBox(height: 8),
                              FilledButton(
                                onPressed: () => _openShiftModal(isClose: false),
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
                                style: TextStyle(color: Color(0xFF34D399), fontWeight: FontWeight.w800, fontSize: 11),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Opening Cash: ${formatInr(_openShift!.openingCash)}',
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                              ),
                              if (_liveStats != null) ...[
                                Text(
                                  'Sales: ${formatInr(_liveStats!.totalSales)} (${_liveStats!.invoiceCount} bills)',
                                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                                ),
                                Text(
                                  'Expected Drawer: ${formatInr(_liveStats!.expectedCash)}',
                                  style: const TextStyle(color: Colors.amberAccent, fontWeight: FontWeight.w900, fontSize: 15),
                                ),
                              ],
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton(
                                  style: FilledButton.styleFrom(backgroundColor: PosTheme.primary),
                                  onPressed: () => _openShiftModal(isClose: true),
                                  child: const Text('Close Shift & Save Z-Report'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 16),
                      const Text('Shift History', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                      const SizedBox(height: 8),
                      ..._shiftHistory.map(
                        (sh) => Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            title: Text(
                              '${sh.status} · Sales ${formatInr(sh.totalSales)}',
                              style: const TextStyle(fontWeight: FontWeight.bold),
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
    );
  }
}
