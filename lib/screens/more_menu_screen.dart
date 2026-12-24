import 'package:flutter/material.dart';

import '../config/brand_config.dart';
import '../models/pos_models.dart';
import '../services/offline_sync_service.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import 'alerts_screen.dart';
import 'crm_shift_screen.dart';
import 'expenses_screen.dart';
import 'kitchen_orders_screen.dart';
import 'ledger_screen.dart';
import 'profile_branding_screen.dart';
import 'purchases_screen.dart';
import 'reminders_screen.dart';
import 'reports_screen.dart';
import 'return_exchange_screen.dart';
import 'staff_management_screen.dart';
import 'store_settings_screen.dart';
import 'sync_center_screen.dart';
import 'tables_kot_screen.dart';

class MoreMenuScreen extends StatelessWidget {
  const MoreMenuScreen({
    super.key,
    required this.posApi,
    required this.session,
    required this.onStoreUpdated,
    required this.onOpenPcScanner,
    required this.onLogout,
  });

  final PosApi posApi;
  final UserSession session;
  final ValueChanged<StoreProfile> onStoreUpdated;
  final VoidCallback onOpenPcScanner;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final feat =
        session.store?.features ?? const CategoryFeaturesModel();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // User Profile Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: PosTheme.ink,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: PosTheme.primary,
                child: Text(
                  session.name.isNotEmpty ? session.name[0].toUpperCase() : 'U',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      session.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${session.roleLabel} • ${session.store?.name ?? ""}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      session.email,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        if (session.isManagerOrOwner) ...[
          _MenuTile(
            icon: Icons.account_circle_rounded,
            color: PosTheme.indigo,
            title: 'My Profile & Bill Branding',
            subtitle: 'Upload Store Logo, tagline, signature, invoice prefix & password',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ProfileBrandingScreen(
                  posApi: posApi,
                  session: session,
                  onStoreUpdated: onStoreUpdated,
                ),
              ),
            ),
          ),
          if (feat.hasExpiryBatch ||
              (!feat.isServiceIndustry &&
                  session.store?.businessCategoryCode != 'RESTAURANT_CAFE'))
            _MenuTile(
              icon: Icons.notifications_active_rounded,
              color: PosTheme.danger,
              title: 'Smart Inventory Alerts',
              subtitle: 'Expiring products, Reorder planner & Dead stock capital',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AlertsScreen(posApi: posApi, session: session),
                ),
              ),
            ),
          _MenuTile(
            icon: Icons.alarm_on_rounded,
            color: const Color(0xFF0284C7),
            title: 'Reminders & Admin Notices',
            subtitle: 'Super Admin broadcasts, plan expiry & Udhaar follow-ups',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => RemindersScreen(posApi: posApi, session: session),
              ),
            ),
          ),
          if (feat.enableExpenses)
            _MenuTile(
              icon: Icons.account_balance_wallet_rounded,
              color: PosTheme.primary,
              title: 'Cashbook & Shop Expenses',
              subtitle: 'Daily cash-in-drawer register, tea/rent/salary expenses',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ExpensesScreen(posApi: posApi, session: session),
                ),
              ),
            ),
          if (feat.enablePurchases)
            _MenuTile(
              icon: Icons.local_shipping_rounded,
              color: const Color(0xFF0284C7),
              title: 'Purchases & Supplier Bills',
              subtitle: 'Stock inward invoices & supplier payables',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PurchasesScreen(posApi: posApi, session: session),
                ),
              ),
            ),
          _MenuTile(
            icon: Icons.analytics_rounded,
            color: const Color(0xFF7C3AED),
            title: 'GST & P&L Reports (GSTR-1)',
            subtitle: 'Tax slabs (0/5/12/18/28%), B2B/B2C & Net Profit',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ReportsScreen(posApi: posApi, session: session),
              ),
            ),
          ),
          _MenuTile(
            icon: Icons.groups_rounded,
            color: PosTheme.emerald,
            title: 'Staff & Mobile Scanners',
            subtitle: 'Add Managers, Cashiers, Scanner Staff & Pair QR codes',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => StaffManagementScreen(
                  posApi: posApi,
                  session: session,
                ),
              ),
            ),
          ),
          _MenuTile(
            icon: Icons.storefront_rounded,
            color: PosTheme.primary,
            title: 'Store Settings & Personal UPI ID',
            subtitle: 'Update Store name, GSTIN, UPI QR ID & tax rules',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => StoreSettingsScreen(
                  posApi: posApi,
                  session: session,
                  onStoreUpdated: onStoreUpdated,
                ),
              ),
            ),
          ),
        ],

        if (session.canBill || session.canViewBills) ...[
          if (feat.enableTablesKot)
            _MenuTile(
              icon: Icons.table_restaurant_rounded,
              color: const Color(0xFFEA580C),
              title: 'Tables / Bays & KOT',
              subtitle: 'Dine-in tables / service bays & 1-tap bill settle',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => TablesKotScreen(posApi: posApi, session: session),
                ),
              ),
            ),
          if (feat.enableKdsKitchen || feat.enableOnlineOrders)
            _MenuTile(
              icon: Icons.soup_kitchen_rounded,
              color: const Color(0xFFE11D48),
              title: 'KDS Kitchen & Online Orders',
              subtitle: 'Swiggy, Zomato, WhatsApp & kitchen / job queue',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => KitchenOrdersScreen(posApi: posApi, session: session),
                ),
              ),
            ),
          if (feat.enableCrmLoyalty || feat.enableShiftClose)
            _MenuTile(
              icon: Icons.loyalty_rounded,
              color: const Color(0xFFC026D3),
              title: 'CRM Loyalty, Coupons & Shift Close',
              subtitle: 'Customer loyalty points, promo codes & Z-Report register',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CrmShiftScreen(posApi: posApi, session: session),
                ),
              ),
            ),
        ],

        if ((session.canBill || session.canViewBills) && feat.enableReturnExchange)
          _MenuTile(
            icon: Icons.assignment_return_rounded,
            color: PosTheme.amber,
            title: 'Return & Exchange Desk (With Scan)',
            subtitle: 'Scan bill QR / barcode, restore stock, exchange & refund',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ReturnExchangeScreen(
                  posApi: posApi,
                  session: session,
                ),
              ),
            ),
          ),

        if (session.canViewLedger && feat.enableCreditLedger)
          _MenuTile(
            icon: Icons.menu_book_rounded,
            color: PosTheme.amber,
            title: 'Customer Udhaar Ledger',
            subtitle: 'View credit dues & collect customer payments',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => Scaffold(
                  appBar: AppBar(
                    title: const Text('Customer Udhaar Ledger'),
                    backgroundColor: PosTheme.ink,
                    foregroundColor: Colors.white,
                  ),
                  body: LedgerScreen(posApi: posApi, session: session),
                ),
              ),
            ),
          ),

        _MenuTile(
          icon: Icons.qr_code_scanner_rounded,
          color: const Color(0xFF2563EB),
          title: 'Wireless PC Barcode Scanner',
          subtitle: session.linkedStation != null
              ? 'Linked: ${session.linkedStation!.stationLabel} (${session.linkedStation!.stationCode})'
              : 'Pair phone camera to PC Billing & Receive UPI QRs',
          onTap: onOpenPcScanner,
        ),

        AnimatedBuilder(
          animation: posApi.offlineSync,
          builder: (context, _) {
            final pending = posApi.offlineSync.queue.length;
            final cfg = posApi.offlineSync.schedule;
            final schedText = cfg.mode == OfflineSyncScheduleMode.dailyTime
                ? 'Daily cron at ${cfg.dailyTime}'
                : cfg.mode == OfflineSyncScheduleMode.manual
                ? 'Manual sync'
                : 'Auto cron every ${cfg.intervalMinutes}m';
            return _MenuTile(
              icon: Icons.cloud_sync_rounded,
              color: pending > 0 ? PosTheme.amber : PosTheme.primary,
              title: 'Offline Mode & Cron Sync',
              subtitle: pending > 0
                  ? '$pending pending items • $schedText'
                  : 'Work 100% offline • $schedText',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SyncCenterScreen(
                    posApi: posApi,
                    session: session,
                  ),
                ),
              ),
            );
          },
        ),

        const SizedBox(height: 8),
        const SupportContactCard(),
        const SizedBox(height: 12),

        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: PosTheme.danger,
            side: const BorderSide(color: Color(0xFFFECDD3)),
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: onLogout,
          icon: const Icon(Icons.logout_rounded),
          label: const Text(
            'Sign Out of POS App',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: PosTheme.border),
      ),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: color, size: 22),
        ),
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(fontSize: 11.5, color: PosTheme.muted),
        ),
        trailing: const Icon(Icons.chevron_right_rounded, color: PosTheme.muted),
      ),
    );
  }
}
