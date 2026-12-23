import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/pos_form_sheet.dart';

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  List<ExpenseModel> _expenses = [];
  CashbookSummary? _cashbook;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await widget.posApi.fetchExpenses(widget.session);
      if (!mounted) return;
      setState(() {
        _expenses = res.expenses;
        _cashbook = res.cashbook;
      });
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: PosTheme.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openAddDialog() async {
    final titleCtrl = TextEditingController();
    final amtCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    var category = 'Tea & Snacks';
    var mode = 'CASH';

    final ok = await PosFormSheet.show<bool>(
      context,
      title: 'Add Shop Expense',
      subtitle: 'Deducts from cashbook drawer or UPI/Bank ledger',
      icon: Icons.account_balance_wallet_rounded,
      bodyBuilder: (ctx, setS) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: category,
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
            onChanged: (v) => setS(() => category = v ?? category),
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
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Amount (₹) *'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: mode,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Payment Mode'),
                  items: const [
                    DropdownMenuItem(value: 'CASH', child: Text('Cash Drawer')),
                    DropdownMenuItem(value: 'UPI', child: Text('UPI')),
                    DropdownMenuItem(value: 'BANK', child: Text('Bank Transfer')),
                  ],
                  onChanged: (v) => setS(() => mode = v ?? mode),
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
              icon: const Icon(Icons.check_rounded, size: 18),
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
      await widget.posApi.createExpense(
        widget.session,
        category: category,
        title: titleCtrl.text.trim(),
        amount: amt,
        paymentMode: mode,
        note: noteCtrl.text.trim(),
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

  Future<void> _delete(ExpenseModel exp) async {
    try {
      await widget.posApi.deleteExpense(widget.session, exp.id);
      _load();
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: PosTheme.danger),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cb = _cashbook;
    return Scaffold(
      backgroundColor: PosTheme.bg,
      appBar: AppBar(
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        title: const Text('Cashbook & Expenses'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _load),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: PosTheme.primary,
        foregroundColor: Colors.white,
        onPressed: _openAddDialog,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add Expense'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: PosTheme.primary))
          : RefreshIndicator(
              onRefresh: _load,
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
                            style: TextStyle(color: Colors.white60, fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            formatInr(cb.netCashInDrawer),
                            style: const TextStyle(color: PosTheme.primaryBright, fontSize: 28, fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Cash In: ${formatInr(cb.todayCashSales)}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                              Text('Cash Out: ${formatInr(cb.todayCashExpenses)}', style: const TextStyle(color: Color(0xFFFDA4AF), fontSize: 12)),
                              Text('UPI In: ${formatInr(cb.todayUpiSales)}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),
                  if (_expenses.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(30),
                      child: Center(child: Text('No expenses recorded in the last 60 days.')),
                    ),
                  ..._expenses.map(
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
                                Text(e.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                                Text(
                                  '${e.category} • ${e.paymentMode} • ${e.spentAt.day}/${e.spentAt.month}/${e.spentAt.year}',
                                  style: const TextStyle(fontSize: 12, color: PosTheme.muted),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '-${formatInr(e.amount)}',
                            style: const TextStyle(fontWeight: FontWeight.w800, color: PosTheme.danger),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded, size: 20, color: PosTheme.muted),
                            onPressed: () => _delete(e),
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
  }
}
