import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';

class ReportsController extends GetxController {
  ReportsController({
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  GstReportModel? report;
  String preset = 'today';
  DateTime? customFrom;
  DateTime? customTo;
  bool loading = true;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  String fmtDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  void setPreset(String newPreset) {
    preset = newPreset;
    update();
    load();
  }

  Future<void> load() async {
    loading = true;
    update();
    try {
      final days = preset == 'today' || preset == 'yesterday'
          ? 1
          : preset == '7d'
          ? 7
          : preset == 'month'
          ? 30
          : 365;
      final res = await posApi.fetchGstReport(
        session,
        days: days,
        preset: preset,
        from: preset == 'custom' && customFrom != null
            ? fmtDate(customFrom!)
            : null,
        to: preset == 'custom' && customTo != null ? fmtDate(customTo!) : null,
      );
      if (!isClosed) report = res;
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.error(e.message);
      }
    } finally {
      if (!isClosed) {
        loading = false;
        update();
      }
    }
  }

  Future<void> pickCustomRange(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
      initialDateRange: DateTimeRange(
        start: customFrom ?? now.subtract(const Duration(days: 6)),
        end: customTo ?? now,
      ),
    );
    if (picked == null || isClosed) return;
    preset = 'custom';
    customFrom = picked.start;
    customTo = picked.end;
    update();
    load();
  }
}

class ReportsScreen extends StatelessWidget {
  const ReportsScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<ReportsController>(
      global: false,
      init: ReportsController(posApi: posApi, session: session),
      builder: (c) {
        final r = c.report;
        return Scaffold(
          backgroundColor: PosTheme.bg,
          appBar: AppBar(
            backgroundColor: PosTheme.ink,
            foregroundColor: Colors.white,
            title: const Text('Sales, Profit & P&L Reports'),
            actions: [
              IconButton(
                icon: const AppIcon(HugeIcons.strokeRoundedCalendar02),
                tooltip: 'Custom Date Range',
                onPressed: () => c.pickCustomRange(context),
              ),
              IconButton(
                icon: const AppIcon(HugeIcons.strokeRoundedRefresh),
                onPressed: c.load,
              ),
            ],
          ),
          body: Column(
            children: [
              Container(
                width: double.infinity,
                color: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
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
                      final sel = c.preset == opt.$1;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          selected: sel,
                          selectedColor: PosTheme.primary,
                          checkmarkColor: Colors.white,
                          label: Text(
                            opt.$1 == 'custom' &&
                                    c.customFrom != null &&
                                    c.customTo != null
                                ? '${c.fmtDate(c.customFrom!)}..${c.fmtDate(c.customTo!)}'
                                : opt.$2,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: sel ? Colors.white : PosTheme.ink,
                            ),
                          ),
                          onSelected: (_) {
                            if (opt.$1 == 'custom') {
                              c.pickCustomRange(context);
                            } else {
                              c.setPreset(opt.$1);
                            }
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              Expanded(
                child: c.loading || r == null
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: PosTheme.primary,
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: c.load,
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
                                    style: const TextStyle(
                                      color: Colors.white60,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    formatInr(r.netProfit),
                                    style: TextStyle(
                                      color: r.netProfit >= 0
                                          ? PosTheme.primaryBright
                                          : PosTheme.danger,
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
                                        'Net Sales: ${formatInr(r.netSales)} (${r.invoiceCount} Bills)',
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12,
                                        ),
                                      ),
                                      Text(
                                        'Expenses: ${formatInr(r.totalExpenses)}',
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
                            if (r.productProfits.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              _card('Item / Dish-Wise Profit Breakdown', [
                                ...r.productProfits.take(15).map(
                                  (pp) => Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 4,
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${pp.productName} (${formatQtyClean(pp.qty)} sold)',
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          '+${formatInr(pp.profit)}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                            color: pp.profit >= 0
                                                ? PosTheme.emerald
                                                : PosTheme.danger,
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
                              _kv(
                                'Output GST Collected',
                                formatInr(r.totalTax),
                              ),
                              _kv(
                                'Input Tax Credit (Purchases)',
                                formatInr(r.purchaseInputTax),
                              ),
                              _kv(
                                'Net GST Payable',
                                formatInr(r.netGstPayable),
                                bold: true,
                              ),
                              _kv(
                                'B2B Invoices (${r.b2bCount})',
                                formatInr(r.b2bTotal),
                              ),
                              _kv(
                                'B2C Invoices (${r.b2cCount})',
                                formatInr(r.b2cTotal),
                              ),
                            ]),
                            const SizedBox(height: 12),
                            _card('Tax Slab Breakdown', [
                              if (r.slabs.isEmpty)
                                const Text(
                                  'No taxable sales in this period.',
                                  style: TextStyle(color: PosTheme.muted),
                                )
                              else
                                ...r.slabs.map(
                                  (s) => Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 4,
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text(
                                          '${s.rate.toStringAsFixed(0)}% GST',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        Text(
                                          'CGST ${formatInr(s.cgst)} + SGST ${formatInr(s.sgst)}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: PosTheme.muted,
                                          ),
                                        ),
                                        Text(
                                          formatInr(s.grossValue),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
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
      },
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
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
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
          Text(
            k,
            style: TextStyle(
              fontSize: 13,
              color: bold ? PosTheme.ink : PosTheme.slate,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          Text(
            v,
            style: TextStyle(
              fontSize: 13,
              fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}