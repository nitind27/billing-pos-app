import 'dart:async';

import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/pos_form_sheet.dart';

class LedgerScreen extends StatefulWidget {
  const LedgerScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;

  List<PosCustomer> _customers = [];
  double _totalReceivable = 0;
  int _dueCount = 0;
  String _filter = 'ALL';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final cached = widget.posApi.offlineSync.snapshot?.customers;
    if (cached != null && cached.isNotEmpty) {
      _customers = cached;
      _totalReceivable = cached.fold(0.0, (s, c) => s + c.balanceDue);
      _dueCount = cached.where((c) => c.balanceDue > 0).length;
      _loading = false;
    }
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      if (_customers.isEmpty) _loading = true;
      _error = null;
    });
    try {
      final res = await widget.posApi.fetchCustomers(
        widget.session,
        q: _searchCtrl.text,
        filter: _filter,
      );
      if (mounted) {
        setState(() {
          _customers = res.customers;
          _totalReceivable = res.totalReceivable;
          _dueCount = res.dueCount;
        });
      }
    } on PosApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to load Udhaar ledger.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openAddCustomer() {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final dueCtrl = TextEditingController();
    var saving = false;

    PosFormSheet.show<void>(
      context,
      title: 'Add Party / Customer',
      subtitle: 'Track bills, credit limits & Udhaar payments',
      icon: Icons.person_add_rounded,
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
      footerBuilder: (ctx, setSheetState) => FilledButton(
        style: FilledButton.styleFrom(backgroundColor: PosTheme.primary),
        onPressed: saving
            ? null
            : () async {
                if (nameCtrl.text.trim().isEmpty || phoneCtrl.text.trim().isEmpty) {
                  return;
                }
                setSheetState(() => saving = true);
                try {
                  await widget.posApi.createCustomer(
                    widget.session,
                    name: nameCtrl.text,
                    phone: phoneCtrl.text,
                    openingDue: double.tryParse(dueCtrl.text.trim()) ?? 0,
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                  _load();
                } on PosApiException catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(e.message), backgroundColor: PosTheme.danger),
                    );
                  }
                } finally {
                  if (ctx.mounted) setSheetState(() => saving = false);
                }
              },
        child: Text(saving ? 'Saving...' : 'Save Customer Account'),
      ),
    );
  }

  void _openCustomerDetail(PosCustomer customer) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CustomerLedgerSheet(
        posApi: widget.posApi,
        session: widget.session,
        customer: customer,
        onUpdated: _load,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PosTheme.bg,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: PosTheme.primary,
        foregroundColor: Colors.white,
        onPressed: _openAddCustomer,
        icon: const Icon(Icons.person_add_rounded),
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
                            formatInr(_totalReceivable),
                            style: const TextStyle(
                              color: Color(0xFFFCA5A5),
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        '$_dueCount Due Accounts',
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
                  controller: _searchCtrl,
                  onChanged: (_) {
                    _debounce?.cancel();
                    _debounce = Timer(const Duration(milliseconds: 300), _load);
                  },
                  decoration: InputDecoration(
                    hintText: 'Search customer name or mobile...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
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
                    _Chip('All', _filter == 'ALL', () {
                      setState(() => _filter = 'ALL');
                      _load();
                    }),
                    const SizedBox(width: 6),
                    _Chip('Due Only', _filter == 'DUE', () {
                      setState(() => _filter = 'DUE');
                      _load();
                    }),
                    const SizedBox(width: 6),
                    _Chip('Settled', _filter == 'SETTLED', () {
                      setState(() => _filter = 'SETTLED');
                      _load();
                    }),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(color: PosTheme.primary),
                    )
                  : _error != null
                  ? Center(child: Text(_error!))
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 84),
                      itemCount: _customers.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final c = _customers[idx];
                        return InkWell(
                          onTap: () => _openCustomerDetail(c),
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
                                  backgroundColor: c.balanceDue > 0
                                      ? const Color(0xFFFEE2E2)
                                      : PosTheme.emeraldSoft,
                                  child: Text(
                                    c.name.isNotEmpty
                                        ? c.name[0].toUpperCase()
                                        : 'C',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: c.balanceDue > 0
                                          ? PosTheme.danger
                                          : PosTheme.emerald,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        c.name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                        ),
                                      ),
                                      Text(
                                        '${c.phone}  •  ${c.invoiceCount} bills',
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
                                      c.balanceDue > 0
                                          ? formatInr(c.balanceDue)
                                          : 'Settled ✓',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 13.5,
                                        color: c.balanceDue > 0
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
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.bold,
          color: selected ? Colors.white : PosTheme.ink,
        ),
      ),
      selected: selected,
      selectedColor: PosTheme.ink,
      onSelected: (_) => onTap(),
    );
  }
}

class _CustomerLedgerSheet extends StatefulWidget {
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
  State<_CustomerLedgerSheet> createState() => _CustomerLedgerSheetState();
}

class _CustomerLedgerSheetState extends State<_CustomerLedgerSheet> {
  final _amtCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String _mode = 'CASH';
  bool _loading = true;
  bool _saving = false;
  late PosCustomer _cust;
  List<LedgerEntryModel> _entries = [];

  @override
  void initState() {
    super.initState();
    _cust = widget.customer;
    _amtCtrl.text =
        _cust.balanceDue > 0 ? _cust.balanceDue.toStringAsFixed(0) : '';
    _load();
  }

  @override
  void dispose() {
    _amtCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await widget.posApi.fetchCustomerLedger(
        widget.session,
        _cust.id,
      );
      if (mounted) {
        setState(() {
          _cust = res.customer;
          _entries = res.entries;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _collectPayment() async {
    final amt = double.tryParse(_amtCtrl.text.trim()) ?? 0;
    if (amt <= 0) return;
    setState(() => _saving = true);
    try {
      await widget.posApi.recordCustomerPayment(
        widget.session,
        customerId: _cust.id,
        amount: amt,
        paymentMode: _mode,
        type: 'CREDIT',
        note: _noteCtrl.text.trim(),
      );
      widget.onUpdated();
      await _load();
      _amtCtrl.clear();
      _noteCtrl.clear();
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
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
                            _cust.name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            '${_cust.phone}  •  Due: ${formatInr(_cust.balanceDue)}',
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
                      icon: const Icon(Icons.close, color: Colors.white70),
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
                                  controller: _amtCtrl,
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
                                value: _mode,
                                items: const ['CASH', 'UPI', 'CARD']
                                    .map(
                                      (m) => DropdownMenuItem(
                                        value: m,
                                        child: Text(m),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) setState(() => _mode = v);
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _noteCtrl,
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
                            onPressed: _saving ? null : _collectPayment,
                            child: Text(
                              _saving ? 'Saving...' : 'Record Payment',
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
                    if (_loading)
                      const Center(child: CircularProgressIndicator())
                    else
                      ..._entries.map(
                        (e) => Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            dense: true,
                            leading: Icon(
                              e.type == 'CREDIT'
                                  ? Icons.arrow_downward_rounded
                                  : Icons.arrow_upward_rounded,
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
    );
  }
}
