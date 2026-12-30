import 'package:flutter/material.dart';

import '../config/brand_config.dart';
import '../models/pos_models.dart';
import '../services/app_update_service.dart';
import '../services/offline_sync_service.dart';
import '../services/pos_api.dart';
import '../services/staff_access_store.dart';
import '../theme/pos_theme.dart';
import 'alerts_screen.dart';
import 'bills_screen.dart';
import 'crm_shift_screen.dart';
import 'expenses_screen.dart';
import 'kitchen_orders_screen.dart';
import 'ledger_screen.dart';
import 'live_orders_screen.dart';
import 'profile_branding_screen.dart';
import 'purchases_screen.dart';
import 'recipes_screen.dart';
import 'reminders_screen.dart';
import 'reports_screen.dart';
import 'return_exchange_screen.dart';
import 'staff_management_screen.dart';
import 'store_settings_screen.dart';
import 'swiggy_zomato_screen.dart';
import 'sync_center_screen.dart';
import 'tables_kot_screen.dart';
import 'today_menu_screen.dart';
import 'package:hugeicons/hugeicons.dart';
import '../widgets/app_icon.dart';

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
    final isHosp = VerticalCategoryPreset.forStore(session.store).isHospitality;
    bool allow(String key) => session.isManagerOrOwner || session.canOpenMenu(key);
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

        if (allow(StaffMenuKeys.bills))
        _MenuTile(
          icon: HugeIcons.strokeRoundedReceiptDollar,
          color: PosTheme.primary,
          title: 'Today All Bills & Sold Items',
          subtitle: 'Cash, UPI, Card, Thali & item-wise sold breakdown',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => BillsScreen(
                posApi: posApi,
                session: session,
                initialDateRange: 'TODAY',
                showAppBar: true,
              ),
            ),
          ),
        ),
        if (allow(StaffMenuKeys.liveOrders) &&
            (feat.enableTablesKot || feat.enableKdsKitchen || feat.enableOnlineOrders))
          _MenuTile(
            icon: HugeIcons.strokeRoundedListView,
            color: const Color(0xFFEA580C),
            title: 'Live Incoming Orders List',
            subtitle: 'Customer name, table number, channel & status filter',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => LiveOrdersScreen(
                  posApi: posApi,
                  session: session,
                ),
              ),
            ),
          ),

        if (session.isManagerOrOwner) ...[
          _MenuTile(
            icon: HugeIcons.strokeRoundedUserCircle,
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
          if (!isHosp &&
              (feat.hasExpiryBatch ||
                  (!feat.isServiceIndustry &&
                      session.store?.businessCategoryCode != 'RESTAURANT_CAFE')))
            _MenuTile(
              icon: HugeIcons.strokeRoundedNotification02,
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
            icon: HugeIcons.strokeRoundedAlarmClock,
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
              icon: HugeIcons.strokeRoundedWallet01,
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
              icon: HugeIcons.strokeRoundedDeliveryTruck01,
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
          if (allow(StaffMenuKeys.reports))
          _MenuTile(
            icon: HugeIcons.strokeRoundedAnalytics01,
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
            icon: HugeIcons.strokeRoundedUserGroup,
            color: PosTheme.emerald,
            title: isHosp ? 'Cafe Staff (Waiter / Chef / Cashier)' : 'Staff & Mobile Scanners',
            subtitle: isHosp
                ? 'Add Waiters (Order Takers), Chefs (Kitchen), Cashiers & Managers'
                : 'Add Managers, Cashiers, Scanner Staff & Pair QR codes',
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
            icon: HugeIcons.strokeRoundedStore02,
            color: PosTheme.primary,
            title: 'Store Settings, UPI & WhatsApp/SMS API',
            subtitle: 'GSTIN, UPI ID, Meta WhatsApp Cloud / SMS gateway & sent logs',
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

        if ((session.isManagerOrOwner || allow(StaffMenuKeys.swiggy)) &&
            (isHosp || feat.enableOnlineOrders))
          _MenuTile(
            icon: HugeIcons.strokeRoundedDeliveryTruck01,
            color: const Color(0xFFEA580C),
            title: 'Swiggy, Zomato & Online Connect',
            subtitle: 'Link Outlet IDs, Webhook URL, auto-KOT & live delivery orders',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => SwiggyZomatoScreen(
                  posApi: posApi,
                  session: session,
                  onStoreUpdated: onStoreUpdated,
                ),
              ),
            ),
          ),
        if (session.isManagerOrOwner && feat.enableRecipes)
          _MenuTile(
            icon: HugeIcons.strokeRoundedTestTube01,
            color: const Color(0xFF0D9488),
            title: 'Recipes & Raw Material Costing',
            subtitle: 'Dish BOM mapping, ingredient auto-deduction & food margin',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => RecipesScreen(posApi: posApi, session: session),
              ),
            ),
          ),
        if ((session.isManagerOrOwner || allow(StaffMenuKeys.kitchen)) &&
            (feat.enableKdsKitchen || feat.enableOnlineOrders))
          _MenuTile(
            icon: HugeIcons.strokeRoundedChefHat,
            color: const Color(0xFFE11D48),
            title: 'KDS Kitchen & Online Orders',
            subtitle: 'Live Chef KDS + Swiggy, Zomato & WhatsApp orders',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => KitchenOrdersScreen(posApi: posApi, session: session),
              ),
            ),
          ),
        if (isHosp && allow(StaffMenuKeys.todayMenu))
            _MenuTile(
              icon: HugeIcons.strokeRoundedQrCode,
              color: const Color(0xFF059669),
              title: "Today's Special Menu & Fixed QR",
              subtitle: 'Print fixed table QR once · Customer scan kare toh roz naya menu dikhe',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => TodayMenuScreen(posApi: posApi, session: session),
                ),
              ),
            ),
        if (session.isManagerOrOwner) ...[
          if (feat.enableTablesKot)
            _MenuTile(
              icon: HugeIcons.strokeRoundedDiningTable,
              color: const Color(0xFFEA580C),
              title: isHosp ? 'Tables, Guests & Book Order' : 'Tables / Bays & KOT',
              subtitle: isHosp
                  ? 'Select table, Kitne Log (Guests), Fixed Thali & fire KOT'
                  : 'Dine-in tables / service bays & 1-tap bill settle',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => TablesKotScreen(posApi: posApi, session: session),
                ),
              ),
            ),
          if (feat.enableCrmLoyalty || feat.enableShiftClose)
            _MenuTile(
              icon: HugeIcons.strokeRoundedLoyaltyCard,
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

        if (session.canBill && feat.enableReturnExchange)
          _MenuTile(
            icon: HugeIcons.strokeRoundedReturnRequest,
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

        if (session.isManagerOrOwner && session.canViewLedger && feat.enableCreditLedger)
          _MenuTile(
            icon: HugeIcons.strokeRoundedBookOpen01,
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

        if (!isHosp && !session.isChef && !session.isWaiter)
          _MenuTile(
            icon: HugeIcons.strokeRoundedQrCodeScan,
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
              icon: HugeIcons.strokeRoundedCloudSync,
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

        _MenuTile(
          icon: HugeIcons.strokeRoundedDownload01,
          color: PosTheme.primary,
          title: 'App Update (Play Store)',
          subtitle: 'Check for latest BillBadshah POS version on Google Play',
          onTap: () => AppUpdateService.checkPlayStoreUpdate(
            context,
            force: true,
            showUpToDateToast: true,
          ),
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
          icon: const AppIcon(HugeIcons.strokeRoundedLogout01),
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

  final AppIconData icon;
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
          child: AppIcon(icon, color: color, size: 22),
        ),
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(fontSize: 11.5, color: PosTheme.muted),
        ),
        trailing: const AppIcon(HugeIcons.strokeRoundedArrowRight01, color: PosTheme.muted),
      ),
    );
  }
}
