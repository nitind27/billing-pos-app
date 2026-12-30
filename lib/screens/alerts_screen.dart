import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/app_icon.dart';

class AlertsController extends GetxController {
  AlertsController({required this.posApi, required this.session});

  final PosApi posApi;
  final UserSession session;

  StoreAlertsModel? alerts;
  bool loading = true;
  String? error;
  int tab = 0; // 0=Expiry, 1=Reorder, 2=Dead Stock

  @override
  void onInit() {
    super.onInit();
    load();
  }

  void setTab(int idx) {
    if (tab == idx) return;
    tab = idx;
    update();
  }

  Future<void> load() async {
    loading = true;
    error = null;
    update();
    try {
      alerts = await posApi.fetchAlerts(session);
    } on PosApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Failed to load smart alerts.';
    } finally {
      loading = false;
      if (!isClosed) update();
    }
  }
}

class AlertsScreen extends StatelessWidget {
  const AlertsScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<AlertsController>(
      global: false,
      init: AlertsController(posApi: posApi, session: session),
      builder: (c) {
        final a = c.alerts;
        return Scaffold(
          backgroundColor: PosTheme.bg,
          appBar: AppBar(
            backgroundColor: PosTheme.ink,
            foregroundColor: Colors.white,
            title: const Text('Smart Inventory Alerts'),
            actions: [
              IconButton(
                icon: const AppIcon(HugeIcons.strokeRoundedRefresh, size: 22),
                onPressed: c.load,
              ),
            ],
          ),
          body: c.loading
              ? const Center(
                  child: CircularProgressIndicator(color: PosTheme.primary),
                )
              : c.error != null || a == null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            c.error ?? 'No alert data',
                            style: const TextStyle(color: PosTheme.danger),
                          ),
                          const SizedBox(height: 10),
                          FilledButton(
                            onPressed: c.load,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    )
                  : Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              _statBox(
                                c,
                                'Expiry',
                                '${a.expiredCount + a.expiringSoonCount}',
                                PosTheme.danger,
                                0,
                              ),
                              const SizedBox(width: 8),
                              _statBox(
                                c,
                                'Reorder',
                                '${a.lowStockCount}',
                                PosTheme.amber,
                                1,
                              ),
                              const SizedBox(width: 8),
                              _statBox(
                                c,
                                'Dead Stock',
                                '${a.deadStockCount}',
                                PosTheme.indigo,
                                2,
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: RefreshIndicator(
                            onRefresh: c.load,
                            child: _buildBody(c, a),
                          ),
                        ),
                      ],
                    ),
        );
      },
    );
  }

  Widget _statBox(
    AlertsController c,
    String label,
    String val,
    Color color,
    int idx,
  ) {
    final selected = c.tab == idx;
    return Expanded(
      child: InkWell(
        onTap: () => c.setTab(idx),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
          decoration: BoxDecoration(
            color: selected ? color : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? color : PosTheme.border),
          ),
          child: Column(
            children: [
              Text(
                val,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: selected ? Colors.white : color,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : PosTheme.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(AlertsController c, StoreAlertsModel a) {
    if (c.tab == 0) {
      final list = [...a.expired, ...a.expiringSoon];
      if (list.isEmpty) {
        return const Center(child: Text('No expired or near-expiry products!'));
      }
      return ListView.separated(
        padding: const EdgeInsets.all(12),
        itemCount: list.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, i) {
          final item = list[i];
          final isExp = item.daysUntilExpiry < 0;
          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isExp
                    ? PosTheme.danger
                    : PosTheme.amber.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                AppIcon(
                  HugeIcons.strokeRoundedCalendarBlock01,
                  size: 20,
                  color: isExp ? PosTheme.danger : PosTheme.amber,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        '${item.category} • Stock: ${formatQtyClean(item.stockQty)} ${item.unit}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: PosTheme.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: isExp ? PosTheme.dangerSoft : PosTheme.amberSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    isExp
                        ? 'EXPIRED ${-item.daysUntilExpiry}d'
                        : '${item.daysUntilExpiry}d left',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: isExp ? PosTheme.danger : PosTheme.amber,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    }

    if (c.tab == 1) {
      if (a.lowStockAndReorder.isEmpty) {
        return const Center(
          child: Text('All products are adequately stocked!'),
        );
      }
      return ListView.separated(
        padding: const EdgeInsets.all(12),
        itemCount: a.lowStockAndReorder.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, i) {
          if (i == 0) {
            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: PosTheme.amberSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Suggested Reorder Budget: ${formatInr(a.totalReorderBudget)}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: PosTheme.amber,
                ),
              ),
            );
          }
          final r = a.lowStockAndReorder[i - 1];
          return Container(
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
                        r.name,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        'In Stock: ${formatQtyClean(r.stockQty)} ${r.unit} • Avg/day: ${r.avgDailySales.toStringAsFixed(1)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: PosTheme.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Order +${formatQtyClean(r.suggestedReorderQty)} ${r.unit}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: PosTheme.primary,
                      ),
                    ),
                    Text(
                      'Est. ${formatInr(r.estimatedReorderCost)}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: PosTheme.muted,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
    }

    if (a.deadStock.isEmpty) {
      return const Center(
        child: Text('No dead/unsold stock in the last 60 days!'),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: a.deadStock.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        if (i == 0) {
          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2FF),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'Blocked Capital (0 sales in 60d): ${formatInr(a.totalDeadStockValue)}',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: PosTheme.indigo,
              ),
            ),
          );
        }
        final d = a.deadStock[i - 1];
        return Container(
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
                      d.name,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      '${formatQtyClean(d.stockQty)} ${d.unit} unsold${d.daysSinceLastSale != null ? " (${d.daysSinceLastSale}d ago)" : " (Never sold)"}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: PosTheme.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                formatInr(d.blockedCapital),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: PosTheme.indigo,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
