import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';
import '../widgets/pos_form_sheet.dart';

class ExpensesController extends GetxController {
  ExpensesController({required this.posApi, required this.session});

  final PosApi posApi;
  final UserSession session;

  List<ExpenseModel> expenses = [];
  CashbookSummary? cashbook;
  bool loading = true;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  Future<void> load() async {
    loading = true;
    update();
    try {
      final res = await posApi.fetchExpenses(session);
      expenses = res.expenses;
      cashbook = res.cashbook;
    } on PosApiException catch (e) {
      AppToast.error(e.message);
    } finally {
      loading = false;
      if (!isClosed) update();
    }
  }

  Future<void> openAddDialog(BuildContext context) async {
    final titleCtrl = TextEditingController();
    final amtCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final category = 'Tea & Snacks'.obs;
    final mode = 'CASH'.obs;

    final ok = await PosFormSheet.show<bool>(
      context,
      title: 'Add Shop Expense',
      subtitle: 'Deducts from cashbook drawer or UPI/Bank ledger',
      icon: HugeIcons.strokeRoundedWallet01,
      bodyBuilder: (ctx, _) => Obx(
        () => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: category.value,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Expense Category'),
              items: const [
                'Tea & Snacks',
                'Electricity & Rent',
                'Staff Salary',
                'Transport & Freight',
                'Packaging & Bags',
                'General Expense',
              ].map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
              onChanged: (v) => category.value = v ?? category.value,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(labelText: 'Title / Purpose *'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: amtCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Amount (₹) *'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: mode.value,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Payment Mode'),
                    items: const [
                      DropdownMenuItem(value: 'CASH', child: Text('Cash Drawer')),
                      DropdownMenuItem(value: 'UPI', child: Text('UPI')),
                      DropdownMenuItem(value: 'BANK', child: Text('Bank Transfer')),
                    ],
                    onChanged: (v) => mode.value = v ?? mode.value,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(labelText: 'Note (Optional)'),
            ),
          ],
        ),
      ),
      footerBuilder: (ctx, _) => Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: PosTheme.primary),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const AppIcon(HugeIcons.strokeRoundedTick02, size: 18),
              label: const Text('Save Expense'),
            ),
          ),
        ],
      ),
    );

    if (ok != true) return;
    final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
    if (titleCtrl.text.trim().isEmpty || amt <= 0) return;

    try {
      await posApi.createExpense(
        session,
        category: category.value,
        title: titleCtrl.text.trim(),
        amount: amt,
        paymentMode: mode.value,
        note: noteCtrl.text.trim(),
      );
      load();
    } on PosApiException catch (e) {
      AppToast.error(e.message);
    }
  }

  Future<void> deleteExpense(ExpenseModel exp) async {
    try {
      await posApi.deleteExpense(session, exp.id);
      load();
    } on PosApiException catch (e) {
      AppToast.error(e.message);
    }
  }
}

class ExpensesScreen extends StatelessWidget {
  const ExpensesScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<ExpensesController>(
      global: false,
      init: ExpensesController(posApi: posApi, session: session),
      builder: (c) {
        final cb = c.cashbook;
        return Scaffold(
          backgroundColor: PosTheme.bg,
          appBar: AppBar(
            backgroundColor: PosTheme.ink,
            foregroundColor: Colors.white,
            title: const Text('Cashbook & Expenses'),
            actions: [
              IconButton(
                icon: const AppIcon(HugeIcons.strokeRoundedRefresh, size: 22),
                onPressed: c.load,
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            backgroundColor: PosTheme.primary,
            foregroundColor: Colors.white,
            onPressed: () => c.openAddDialog(context),
            icon: const AppIcon(HugeIcons.strokeRoundedAdd01, size: 20),
            label: const Text('Add Expense'),
          ),
          body: c.loading
              ? const Center(
                  child: CircularProgressIndicator(color: PosTheme.primary),
                )
              : RefreshIndicator(
                  onRefresh: c.load,
                  child: ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      if (cb != null)
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: PosTheme.ink,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                "TODAY'S NET CASH IN DRAWER",
                                style: TextStyle(
                                  color: Colors.white60,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                formatInr(cb.netCashInDrawer),
                                style: const TextStyle(
                                  color: PosTheme.primaryBright,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Cash In: ${formatInr(cb.todayCashSales)}',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                                  Text(
                                    'Cash Out: ${formatInr(cb.todayCashExpenses)}',
                                    style: const TextStyle(
                                      color: Color(0xFFFDA4AF),
                                      fontSize: 12,
                                    ),
                                  ),
                                  Text(
                                    'UPI In: ${formatInr(cb.todayUpiSales)}',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 14),
                      if (c.expenses.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(30),
                          child: Center(
                            child: Text(
                              'No expenses recorded in the last 60 days.',
                            ),
                          ),
                        ),
                      ...c.expenses.map(
                        (e) => Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: PosTheme.border),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      e.title,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Text(
                                      '${e.category} • ${e.paymentMode} • ${e.spentAt.day}/${e.spentAt.month}/${e.spentAt.year}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: PosTheme.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                '-${formatInr(e.amount)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: PosTheme.danger,
                                ),
                              ),
                              IconButton(
                                icon: const AppIcon(
                                  HugeIcons.strokeRoundedDelete02,
                                  size: 20,
                                  color: PosTheme.muted,
                                ),
                                onPressed: () => c.deleteExpense(e),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 60),
                    ],
                  ),
                ),
        );
      },
    );
  }
}
