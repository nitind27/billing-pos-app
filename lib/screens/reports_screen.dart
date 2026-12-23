import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  GstReportModel? _report;
  int _days = 30;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await widget.posApi.fetchGstReport(widget.session, days: _days);
      if (mounted) setState(() => _report = res);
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

  @override
  Widget build(BuildContext context) {
    final r = _report;
    return Scaffold(
      backgroundColor: PosTheme.bg,
      appBar: AppBar(
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        title: const Text('GST & P&L Reports'),
        actions: [
          DropdownButton<int>(
            value: _days,
            dropdownColor: PosTheme.ink,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            underline: const SizedBox.shrink(),
            items: const [
              DropdownMenuItem(value: 7, child: Text('7 Days')),
              DropdownMenuItem(value: 30, child: Text('30 Days')),
              DropdownMenuItem(value: 90, child: Text('90 Days')),
            ],
            onChanged: (v) {
              if (v != null) {
                setState(() => _days = v);
                _load();
              }
            },
          ),
          const SizedBox(width: 10),
        ],
      ),
      body: _loading || r == null
          ? const Center(child: CircularProgressIndicator(color: PosTheme.primary))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: PosTheme.ink,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'NET PROFIT (${r.periodDays} DAYS)',
                          style: const TextStyle(color: Colors.white60, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          formatInr(r.netProfit),
                          style: TextStyle(
                            color: r.netProfit >= 0 ? PosTheme.primaryBright : PosTheme.danger,
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Net Sales: ${formatInr(r.netSales)}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                            Text('Expenses: ${formatInr(r.totalExpenses)}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _card('GST Summary (GSTR-1)', [
                    _kv('Output GST Collected', formatInr(r.totalTax)),
                    _kv('Input Tax Credit (Purchases)', formatInr(r.purchaseInputTax)),
                    _kv('Net GST Payable', formatInr(r.netGstPayable), bold: true),
                    _kv('B2B Invoices (${r.b2bCount})', formatInr(r.b2bTotal)),
                    _kv('B2C Invoices (${r.b2cCount})', formatInr(r.b2cTotal)),
                  ]),
                  const SizedBox(height: 12),
                  _card('Tax Slab Breakdown', [
                    if (r.slabs.isEmpty)
                      const Text('No taxable sales in this period.', style: TextStyle(color: PosTheme.muted))
                    else
                      ...r.slabs.map(
                        (s) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('${s.rate.toStringAsFixed(0)}% GST', style: const TextStyle(fontWeight: FontWeight.bold)),
                              Text('CGST ${formatInr(s.cgst)} + SGST ${formatInr(s.sgst)}', style: const TextStyle(fontSize: 12, color: PosTheme.muted)),
                              Text(formatInr(s.grossValue), style: const TextStyle(fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      ),
                  ]),
                  const SizedBox(height: 12),
                  _card('Collection Split', [
                    _kv('Cash', formatInr(r.cashSales)),
                    _kv('UPI QR', formatInr(r.upiSales)),
                    _kv('Card', formatInr(r.cardSales)),
                    _kv('Credit Due', formatInr(r.creditDue)),
                  ]),
                ],
              ),
            ),
    );
  }

  Widget _card(String title, List<Widget> children) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: PosTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          const Divider(height: 16),
          ...children,
        ],
      ),
    );
  }

  Widget _kv(String k, String v, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(k, style: TextStyle(fontSize: 13, color: bold ? PosTheme.ink : PosTheme.slate, fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
          Text(v, style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w900 : FontWeight.w600)),
        ],
      ),
    );
  }
}
