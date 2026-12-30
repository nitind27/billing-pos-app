import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/customer_models.dart';
import '../services/customer_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/app_icon.dart';
import '../widgets/brand_logo.dart';
import 'customer_bills_screen.dart';
import 'customer_orders_screen.dart';
import 'customer_stores_screen.dart';
import 'customer_wallet_profile_screen.dart';

class CustomerHomeShellController extends GetxController {
  int tabIndex = 0;

  void setTab(int idx) {
    if (tabIndex == idx) return;
    tabIndex = idx;
    update();
  }
}

class CustomerHomeShell extends StatelessWidget {
  const CustomerHomeShell({
    super.key,
    required this.customerApi,
    required this.session,
    required this.onSessionUpdated,
    required this.onLogout,
  });

  final CustomerApi customerApi;
  final CustomerSession session;
  final ValueChanged<CustomerSession> onSessionUpdated;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<CustomerHomeShellController>(
      global: false,
      init: CustomerHomeShellController(),
      builder: (c) {
        final tabs = [
          CustomerStoresScreen(
            customerApi: customerApi,
            session: session,
            onSessionUpdated: onSessionUpdated,
            onOrderPlaced: () => c.setTab(1),
            onGoToTab: c.setTab,
          ),
          CustomerOrdersScreen(
            customerApi: customerApi,
            session: session,
            onViewBills: () => c.setTab(2),
          ),
          CustomerBillsScreen(
            customerApi: customerApi,
            session: session,
            onSessionUpdated: onSessionUpdated,
          ),
          CustomerWalletScreen(
            customerApi: customerApi,
            session: session,
            onSessionUpdated: onSessionUpdated,
          ),
          CustomerProfileScreen(
            customerApi: customerApi,
            session: session,
            onSessionUpdated: onSessionUpdated,
            onLogout: onLogout,
          ),
        ];

        const titles = [
          'Explore Stores',
          'My Orders',
          'My Bills & Receipts',
          'Khata & Points',
          'My Profile',
        ];

        return Scaffold(
          backgroundColor: PosTheme.bg,
          appBar: AppBar(
            backgroundColor: PosTheme.ink,
            foregroundColor: Colors.white,
            elevation: 0,
            title: Row(
              children: [
                const BillBadshahLogo(size: 32, borderRadius: 9),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titles[c.tabIndex],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '${session.customer.name} • ${session.customer.phone}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              Container(
                margin: const EdgeInsets.only(right: 12),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: PosTheme.primary.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Text(
                  'USER PANEL',
                  style: TextStyle(
                    color: Color(0xFF6EE7B7),
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          body: tabs[c.tabIndex],
          bottomNavigationBar: NavigationBarTheme(
            data: NavigationBarThemeData(
              height: 62,
              labelTextStyle: WidgetStateProperty.all(
                const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            child: NavigationBar(
              selectedIndex: c.tabIndex,
              backgroundColor: Colors.white,
              indicatorColor: PosTheme.primarySoft,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              onDestinationSelected: c.setTab,
              destinations: const [
                NavigationDestination(
                  icon: AppIcon(HugeIcons.strokeRoundedStore02, color: PosTheme.muted, size: 21),
                  selectedIcon: AppIcon(HugeIcons.strokeRoundedStore02, color: PosTheme.primary, size: 21),
                  label: 'Stores',
                ),
                NavigationDestination(
                  icon: AppIcon(HugeIcons.strokeRoundedShoppingBag01, color: PosTheme.muted, size: 21),
                  selectedIcon: AppIcon(HugeIcons.strokeRoundedShoppingBag01, color: PosTheme.primary, size: 21),
                  label: 'Orders',
                ),
                NavigationDestination(
                  icon: AppIcon(HugeIcons.strokeRoundedReceiptDollar, color: PosTheme.muted, size: 21),
                  selectedIcon: AppIcon(HugeIcons.strokeRoundedReceiptDollar, color: PosTheme.primary, size: 21),
                  label: 'Bills',
                ),
                NavigationDestination(
                  icon: AppIcon(HugeIcons.strokeRoundedWallet01, color: PosTheme.muted, size: 21),
                  selectedIcon: AppIcon(HugeIcons.strokeRoundedWallet01, color: PosTheme.primary, size: 21),
                  label: 'Khata',
                ),
                NavigationDestination(
                  icon: AppIcon(HugeIcons.strokeRoundedUser, color: PosTheme.muted, size: 21),
                  selectedIcon: AppIcon(HugeIcons.strokeRoundedUser, color: PosTheme.primary, size: 21),
                  label: 'Account',
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
