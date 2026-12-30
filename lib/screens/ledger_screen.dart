import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';
import '../widgets/pos_form_sheet.dart';

class LedgerController extends GetxController {
  LedgerController({
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  final searchCtrl = TextEditingController();
  Timer? _debounce;

  List<PosCustomer> customers = [];
  double totalReceivable = 0;
  int dueCount = 0;
  String filter = 'ALL';
  bool loading = true;
  String? error;

  @override
  void onInit() {
    super.onInit();
    final cached = posApi.offlineSync.snapshot?.customers;
    if (cached != null && cached.isNotEmpty) {
      customers = cached;
      totalReceivable = cached.fold(0.0, (s, c) => s + c.balanceDue);
      dueCount = cached.where((c) => c.balanceDue > 0).length;
      loading = false;
    }
    load();
  }

  @override
  void onClose() {
    _debounce?.cancel();
    searchCtrl.dispose();
    super.onClose();
  }

  void onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), load);
  }

  void setFilter(String value) {
    filter = value;
    update();
    load();
  }

  Future<void> load() async {
    if (customers.isEmpty) loading = true;
    error = null;
    update();
    try {
      final res = await posApi.fetchCustomers(
        session,
        q: searchCtrl.text,
        filter: filter,
      );
      if (!isClosed) {
        customers = res.customers;
        totalReceivable = res.totalReceivable;
        dueCount = res.dueCount;
        update();
      }
    } on PosApiException catch (e) {
      if (!isClosed) {
        error = e.message;
        update();
      }
    } catch (_) {
      if (!isClosed) {
        error = 'Failed to load Udhaar ledger.';
        update();
      }
    } finally {
      if (!isClosed) {
        loading = false;
        update();
      }
    }
  }

  void openAddCustomer(BuildContext context) {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final dueCtrl = TextEditingController();
    final saving = false.obs;

    PosFormSheet.show<void>(
      context,
      title: 'Add Party / Customer',
      subtitle: 'Track bills, credit limits & Udhaar payments',
      icon: HugeIcons.strokeRoundedUserAdd01,
      bodyBuilder: (ctx, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: nameCtrl,
            decoration: const InputDecoration(labelText: 'Customer / Party Name *'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: phoneCtrl,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Mobile Number *'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: dueCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Opening Balance Due (₹)'),
          ),
        ],
      ),
      footerBuilder: (ctx, _) => Obx(
        () => FilledButton(
          style: FilledButton.styleFrom(backgroundColor: PosTheme.primary),
          onPressed: saving.value
              ? null
              : () async {
                  if (nameCtrl.text.trim().isEmpty || phoneCtrl.text.trim().isEmpty) {
                    return;
                  }
                  saving.value = true;
                  try {
                    await posApi.createCustomer(
                      session,
                      name: nameCtrl.text,
                      phone: phoneCtrl.text,
                      openingDue: double.tryParse(dueCtrl.text.trim()) ?? 0,
                    );
                    if (ctx.mounted) Navigator.pop(ctx);
                    load();
                  } on PosApiException catch (e) {
                    if (!isClosed) {
                      AppToast.error(e.message);
                    }
                  } finally {
                    saving.value = false;
                  }
                },
          child: Text(saving.value ? 'Saving...' : 'Save Customer Account'),
        ),
      ),
    );
  }

  void openCustomerDetail(BuildContext context, PosCustomer customer) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CustomerLedgerSheet(
        posApi: posApi,
        session: session,
        customer: customer,
        onUpdated: load,
      ),
    );
  }
}

class LedgerScreen extends StatelessWidget {
  const LedgerScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<LedgerController>(
      global: false,
      init: LedgerController(posApi: posApi, session: session),
      builder: (c) => Scaffold(
        backgroundColor: PosTheme.bg,
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: PosTheme.primary,
          foregroundColor: Colors.white,
          onPressed: () => c.openAddCustomer(context),
          icon: const AppIcon(HugeIcons.strokeRoundedUserAdd01),
          label: const Text('Add Customer'),
        ),
        body: Column(
          children: [
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: PosTheme.ink,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'TOTAL UDHAAR RECEIVABLE',
                              style: TextStyle(
                                color: Colors.white60,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              formatInr(c.totalReceivable),
                              style: const TextStyle(
                                color: Color(0xFFFCA5A5),
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '${c.dueCount} Due Accounts',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: c.searchCtrl,
                    onChanged: c.onSearchChanged,
                    decoration: InputDecoration(
                      hintText: 'Search customer name or mobile...',
                      prefixIcon: const AppIcon(HugeIcons.strokeRoundedSearch01, size: 20),
                      isDense: true,
                      filled: true,
                      fillColor: PosTheme.bg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: PosTheme.border),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _Chip('All', c.filter == 'ALL', () => c.setFilter('ALL')),
                      const SizedBox(width: 6),
                      _Chip('Due Only', c.filter == 'DUE', () => c.setFilter('DUE')),
                      const SizedBox(width: 6),
                      _Chip('Settled', c.filter == 'SETTLED', () => c.setFilter('SETTLED')),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: c.load,
                child: c.loading
                    ? const Center(
                        child: CircularProgressIndicator(color: PosTheme.primary),
                      )
                    : c.error != null
                    ? Center(child: Text(c.error!))
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 84),
                        itemCount: c.customers.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final cust = c.customers[idx];
                          return InkWell(
                            onTap: () => c.openCustomerDetail(context, cust),
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: PosTheme.border),
                              ),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor: cust.balanceDue > 0
                                        ? const Color(0xFFFEE2E2)
                                        : PosTheme.emeraldSoft,
                                    child: Text(
                                      cust.name.isNotEmpty
                                          ? cust.name[0].toUpperCase()
                                          : 'C',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: cust.balanceDue > 0
                                            ? PosTheme.danger
                                            : PosTheme.emerald,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          cust.name,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14,
                                          ),
                                        ),
                                        Text(
                                          '${cust.phone}  •  ${cust.invoiceCount} bills',
                                          style: const TextStyle(
                                            color: PosTheme.muted,
                                            fontSize: 11.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        cust.balanceDue > 0
                                            ? formatInr(cust.balanceDue)
                                            : 'Settled ✓',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 13.5,
                                          color: cust.balanceDue > 0
                                              ? PosTheme.danger
                                              : PosTheme.emerald,
                                        ),
                                      ),
                                      const Text(
                                        'Tap to collect',
                                        style: TextStyle(
                                          color: PosTheme.muted,
                                          fontSize: 10,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, this.selected, this.onTap);
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? PosTheme.ink : Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? PosTheme.ink : PosTheme.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: selected ? Colors.white : PosTheme.ink,
          ),
        ),
      ),
    );
  }
}

class _CustomerLedgerSheetController extends GetxController {
  _CustomerLedgerSheetController({
    required this.posApi,
    required this.session,
    required this.customer,
    required this.onUpdated,
  });

  final PosApi posApi;
  final UserSession session;
  final PosCustomer customer;
  final VoidCallback onUpdated;

  final amtCtrl = TextEditingController();
  final noteCtrl = TextEditingController();
  String mode = 'CASH';
  bool loading = true;
  bool saving = false;
  late PosCustomer cust;
  List<LedgerEntryModel> entries = [];

  @override
  void onInit() {
    super.onInit();
    cust = customer;
    amtCtrl.text = cust.balanceDue > 0 ? cust.balanceDue.toStringAsFixed(0) : '';
    load();
  }

  @override
  void onClose() {
    amtCtrl.dispose();
    noteCtrl.dispose();
    super.onClose();
  }

  void setMode(String value) {
    mode = value;
    update();
  }

  Future<void> load() async {
    loading = true;
    update();
    try {
      final res = await posApi.fetchCustomerLedger(session, cust.id);
      if (!isClosed) {
        cust = res.customer;
        entries = res.entries;
        update();
      }
    } finally {
      if (!isClosed) {
        loading = false;
        update();
      }
    }
  }

  Future<void> collectPayment() async {
    final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
    if (amt <= 0) return;
    saving = true;
    update();
    try {
      await posApi.recordCustomerPayment(
        session,
        customerId: cust.id,
        amount: amt,
        paymentMode: mode,
        type: 'CREDIT',
        note: noteCtrl.text.trim(),
      );
      onUpdated();
      await load();
      amtCtrl.clear();
      noteCtrl.clear();
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.show(e.message);
      }
    } finally {
      if (!isClosed) {
        saving = false;
        update();
      }
    }
  }
}

class _CustomerLedgerSheet extends StatelessWidget {
  const _CustomerLedgerSheet({
    required this.posApi,
    required this.session,
    required this.customer,
    required this.onUpdated,
  });

  final PosApi posApi;
  final UserSession session;
  final PosCustomer customer;
  final VoidCallback onUpdated;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<_CustomerLedgerSheetController>(
      global: false,
      init: _CustomerLedgerSheetController(
        posApi: posApi,
        session: session,
        customer: customer,
        onUpdated: onUpdated,
      ),
      builder: (c) => DraggableScrollableSheet(
        initialChildSize: 0.85,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (_, ctrl) {
          return Container(
            decoration: const BoxDecoration(
              color: PosTheme.bg,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
                  decoration: const BoxDecoration(
                    color: PosTheme.ink,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              c.cust.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              '${c.cust.phone}  •  Due: ${formatInr(c.cust.balanceDue)}',
                              style: const TextStyle(
                                color: Color(0xFFFCA5A5),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const AppIcon(
                          HugeIcons.strokeRoundedCancel01,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    controller: ctrl,
                    padding: const EdgeInsets.all(14),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: PosTheme.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Collect Payment',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: c.amtCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'Amount Received ₹',
                                      isDense: true,
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                DropdownButton<String>(
                                  value: c.mode,
                                  items: const ['CASH', 'UPI', 'CARD']
                                      .map(
                                        (m) => DropdownMenuItem(
                                          value: m,
                                          child: Text(m),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) c.setMode(v);
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: c.noteCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Note (optional)',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 10),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: PosTheme.emerald,
                              ),
                              onPressed: c.saving ? null : c.collectPayment,
                              child: Text(
                                c.saving ? 'Saving...' : 'Record Payment',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Ledger History',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (c.loading)
                        const Center(child: CircularProgressIndicator())
                      else
                        ...c.entries.map(
                          (e) => Card(
                            margin: const EdgeInsets.only(bottom: 6),
                            child: ListTile(
                              dense: true,
                              leading: AppIcon(
                                e.type == 'CREDIT'
                                    ? HugeIcons.strokeRoundedArrowDown01
                                    : HugeIcons.strokeRoundedArrowUp01,
                                color: e.type == 'CREDIT'
                                    ? PosTheme.emerald
                                    : PosTheme.danger,
                              ),
                              title: Text(
                                '${e.type == 'CREDIT' ? 'Payment' : 'Credit Bill'} • ${e.paymentMode}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              subtitle: Text(
                                e.invoiceNo != null
                                    ? 'Bill #${e.invoiceNo}'
                                    : (e.note ?? ''),
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    '${e.type == 'CREDIT' ? '-' : '+'}${formatInr(e.amount)}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: e.type == 'CREDIT'
                                          ? PosTheme.emerald
                                          : PosTheme.danger,
                                    ),
                                  ),
                                  Text(
                                    'Bal ${formatInr(e.balanceAfter)}',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: PosTheme.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}