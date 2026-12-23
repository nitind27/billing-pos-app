import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';

class AlertsScreen extends StatefulWidget {
  const AlertsScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  StoreAlertsModel? _alerts;
  bool _loading = true;
  String? _error;
  int _tab = 0; // 0=Expiry, 1=Reorder, 2=Dead Stock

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
      final res = await widget.posApi.fetchAlerts(widget.session);
      if (mounted) setState(() => _alerts = res);
    } on PosApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to load smart alerts.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = _alerts;
    return Scaffold(
      backgroundColor: PosTheme.bg,
      appBar: AppBar(
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        title: const Text('Smart Inventory Alerts'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _load),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: PosTheme.primary))
          : _error != null || a == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error ?? 'No alert data', style: const TextStyle(color: PosTheme.danger)),
                      const SizedBox(height: 10),
                      FilledButton(onPressed: _load, child: const Text('Retry')),
                    ],
                  ),
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          _statBox('Expiry', '${a.expiredCount + a.expiringSoonCount}', PosTheme.danger, 0),
                          const SizedBox(width: 8),
                          _statBox('Reorder', '${a.lowStockCount}', PosTheme.amber, 1),
                          const SizedBox(width: 8),
                          _statBox('Dead Stock', '${a.deadStockCount}', PosTheme.indigo, 2),
                        ],
                      ),
                    ),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: _load,
                        child: _buildBody(a),
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _statBox(String label, String val, Color color, int idx) {
    final selected = _tab == idx;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _tab = idx),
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

  Widget _buildBody(StoreAlertsModel a) {
    if (_tab == 0) {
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
                color: isExp ? PosTheme.danger : PosTheme.amber.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.event_busy_rounded,
                  color: isExp ? PosTheme.danger : PosTheme.amber,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text(
                        '${item.category} • Stock: ${formatQtyClean(item.stockQty)} ${item.unit}',
                        style: const TextStyle(fontSize: 12, color: PosTheme.muted),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: isExp ? PosTheme.dangerSoft : PosTheme.amberSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    isExp ? 'EXPIRED ${-item.daysUntilExpiry}d' : '${item.daysUntilExpiry}d left',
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

    if (_tab == 1) {
      if (a.lowStockAndReorder.isEmpty) {
        return const Center(child: Text('All products are adequately stocked!'));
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
                style: const TextStyle(fontWeight: FontWeight.bold, color: PosTheme.amber),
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
                      Text(r.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text(
                        'In Stock: ${formatQtyClean(r.stockQty)} ${r.unit} • Avg/day: ${r.avgDailySales.toStringAsFixed(1)}',
                        style: const TextStyle(fontSize: 12, color: PosTheme.muted),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Order +${formatQtyClean(r.suggestedReorderQty)} ${r.unit}',
                      style: const TextStyle(fontWeight: FontWeight.w800, color: PosTheme.primary),
                    ),
                    Text(
                      'Est. ${formatInr(r.estimatedReorderCost)}',
                      style: const TextStyle(fontSize: 11, color: PosTheme.muted),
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
      return const Center(child: Text('No dead/unsold stock in the last 60 days!'));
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
              style: const TextStyle(fontWeight: FontWeight.bold, color: PosTheme.indigo),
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
                    Text(d.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(
                      '${formatQtyClean(d.stockQty)} ${d.unit} unsold${d.daysSinceLastSale != null ? " (${d.daysSinceLastSale}d ago)" : " (Never sold)"}',
                      style: const TextStyle(fontSize: 12, color: PosTheme.muted),
                    ),
                  ],
                ),
              ),
              Text(
                formatInr(d.blockedCapital),
                style: const TextStyle(fontWeight: FontWeight.w800, color: PosTheme.indigo),
              ),
            ],
          ),
        );
      },
    );
  }
}
