import 'dart:async';

import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import 'receipt_sheet.dart';
import 'return_exchange_screen.dart';

class BillsScreen extends StatefulWidget {
  const BillsScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;

  List<PosInvoice> _invoices = [];
  String _paymentMode = 'ALL';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final cached = widget.posApi.offlineSync.snapshot?.invoices;
    if (cached != null && cached.isNotEmpty) {
      _invoices = cached;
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
      if (_invoices.isEmpty) _loading = true;
      _error = null;
    });
    try {
      final list = await widget.posApi.fetchInvoices(
        widget.session,
        q: _searchCtrl.text,
        paymentMode: _paymentMode,
      );
      if (mounted) setState(() => _invoices = list);
    } on PosApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to load bills.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _convertEstimate(PosInvoice inv) async {
    try {
      final taxInv = await widget.posApi.convertEstimateToBill(
        widget.session,
        inv.id,
        paymentMode: inv.paymentMode,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Converted ${inv.invoiceNo} -> Tax Invoice ${taxInv.invoiceNo}!'),
          backgroundColor: PosTheme.primary,
        ),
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

  Future<void> _voidBill(PosInvoice inv) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cancel Bill #${inv.invoiceNo}?'),
        content: const Text(
          'Cancelling reverses deducted stock and adjusts customer Udhaar balance.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PosTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel Bill'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await widget.posApi.cancelInvoice(widget.session, inv.id);
      _load();
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (_) {
                        _debounce?.cancel();
                        _debounce = Timer(const Duration(milliseconds: 300), _load);
                      },
                      decoration: InputDecoration(
                        hintText: 'Search Bill #, Customer or Phone...',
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
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ReturnExchangeScreen(
                          posApi: widget.posApi,
                          session: widget.session,
                        ),
                      ),
                    ).then((_) {
                      if (mounted) _load();
                    }),
                    style: FilledButton.styleFrom(
                      backgroundColor: PosTheme.amber,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 12,
                      ),
                    ),
                    icon: const Icon(Icons.assignment_return_rounded, size: 17),
                    label: const Text('Return', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 34,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: ['ALL', 'CASH', 'UPI', 'CARD', 'CREDIT', 'SPLIT']
                      .map((m) {
                        final active = _paymentMode == m;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(
                              m,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: active ? Colors.white : PosTheme.ink,
                              ),
                            ),
                            selected: active,
                            selectedColor: PosTheme.ink,
                            onSelected: (_) {
                              setState(() => _paymentMode = m);
                              _load();
                            },
                          ),
                        );
                      })
                      .toList(),
                ),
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
                : _invoices.isEmpty
                ? const Center(child: Text('No matching bills found.'))
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: _invoices.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final inv = _invoices[idx];
                      final cancelled = inv.status == 'CANCELLED';
                      return InkWell(
                        onTap: () => ReceiptSheet.show(
                          context,
                          invoice: inv,
                          fallbackStore: widget.session.store,
                        ),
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
                              Container(
                                padding: const EdgeInsets.all(9),
                                decoration: BoxDecoration(
                                  color: cancelled
                                      ? const Color(0xFFFEE2E2)
                                      : PosTheme.emeraldSoft,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  Icons.receipt_long_rounded,
                                  color: cancelled
                                      ? PosTheme.danger
                                      : PosTheme.emerald,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '#${inv.invoiceNo} • ${inv.customerName}${inv.docType == 'ESTIMATE' ? ' [ESTIMATE]' : ''}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13.5,
                                        decoration: cancelled
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                    Text(
                                      '${inv.paymentMode} • ${inv.items.length} items${cancelled ? " • CANCELLED" : ""}',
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
                                    formatInr(inv.grandTotal),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 14,
                                    ),
                                  ),
                                  if (!cancelled && inv.docType == 'ESTIMATE')
                                    InkWell(
                                      onTap: () => _convertEstimate(inv),
                                      child: const Padding(
                                        padding: EdgeInsets.only(top: 4),
                                        child: Text(
                                          'Convert Bill',
                                          style: TextStyle(
                                            color: PosTheme.indigo,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (!cancelled)
                                    InkWell(
                                      onTap: () => Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => ReturnExchangeScreen(
                                            posApi: widget.posApi,
                                            session: widget.session,
                                            initialInvoice: inv,
                                          ),
                                        ),
                                      ).then((_) {
                                        if (mounted) _load();
                                      }),
                                      child: const Padding(
                                        padding: EdgeInsets.only(top: 4),
                                        child: Text(
                                          'Return / Exch',
                                          style: TextStyle(
                                            color: PosTheme.amber,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (!cancelled && widget.session.isManagerOrOwner)
                                    InkWell(
                                      onTap: () => _voidBill(inv),
                                      child: const Padding(
                                        padding: EdgeInsets.only(top: 4),
                                        child: Text(
                                          'Void',
                                          style: TextStyle(
                                            color: PosTheme.danger,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                          ),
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
                  ),
          ),
        ),
      ],
    );
  }
}
