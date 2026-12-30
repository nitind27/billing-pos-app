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
  String _preset = 'today';
  DateTime? _customFrom;
  DateTime? _customTo;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _fmtDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final days = _preset == 'today' || _preset == 'yesterday'
          ? 1
          : _preset == '7d'
          ? 7
          : _preset == 'month'
          ? 30
          : 365;
      final res = await widget.posApi.fetchGstReport(
        widget.session,
        days: days,
        preset: _preset,
        from: _preset == 'custom' && _customFrom != null ? _fmtDate(_customFrom!) : null,
        to: _preset == 'custom' && _customTo != null ? _fmtDate(_customTo!) : null,
      );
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

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
      initialDateRange: DateTimeRange(
        start: _customFrom ?? now.subtract(const Duration(days: 6)),
        end: _customTo ?? now,
      ),
    );
    if (picked == null) return;
    setState(() {
      _preset = 'custom';
      _customFrom = picked.start;
      _customTo = picked.end;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final r = _report;
    return Scaffold(
      backgroundColor: PosTheme.bg,
      appBar: AppBar(
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        title: const Text('Sales, Profit & P&L Reports'),
        actions: [
          IconButton(
            icon: const Icon(Icons.date_range_rounded),
            tooltip: 'Custom Date Range',
            onPressed: _pickCustomRange,
          ),
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _load),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ('today', 'Daily (Today)'),
                  ('yesterday', 'Yesterday'),
                  ('7d', 'Weekly (7d)'),
                  ('month', 'Monthly'),
                  ('year', 'Yearly'),
                  ('custom', 'Date Range'),
                ].map((opt) {
                  final sel = _preset == opt.$1;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      selected: sel,
                      selectedColor: PosTheme.primary,
                      label: Text(
                        opt.$1 == 'custom' && _customFrom != null && _customTo != null
                            ? '${_fmtDate(_customFrom!)}..${_fmtDate(_customTo!)}'
                            : opt.$2,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: sel ? Colors.white : PosTheme.ink,
                        ),
                      ),
                      onSelected: (_) {
                        if (opt.$1 == 'custom') {
                          _pickCustomRange();
                        } else {
                          setState(() => _preset = opt.$1);
                          _load();
                        }
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          Expanded(
            child: _loading || r == null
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
                                'NET PROFIT (${r.fromDate.isNotEmpty ? "${r.fromDate} → ${r.toDate}" : "${r.periodDays} DAYS"})',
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
                                  Text('Net Sales: ${formatInr(r.netSales)} (${r.invoiceCount} Bills)', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                                  Text('Expenses: ${formatInr(r.totalExpenses)}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (r.productProfits.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          _card('Item / Dish-Wise Profit Breakdown', [
                            ...r.productProfits.take(15).map(
                              (pp) => Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${pp.productName} (${formatQtyClean(pp.qty)} sold)',
                                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    Text(
                                      '+${formatInr(pp.profit)}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        color: pp.profit >= 0 ? PosTheme.emerald : PosTheme.danger,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ]),
                        ],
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
          ),
        ],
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
