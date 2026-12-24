import 'package:flutter/material.dart';

import '../models/customer_models.dart';
import '../services/customer_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/brand_logo.dart';
import 'customer_bills_screen.dart';
import 'customer_orders_screen.dart';
import 'customer_stores_screen.dart';
import 'customer_wallet_profile_screen.dart';

class CustomerHomeShell extends StatefulWidget {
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
  State<CustomerHomeShell> createState() => _CustomerHomeShellState();
}

class _CustomerHomeShellState extends State<CustomerHomeShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final tabs = [
      CustomerStoresScreen(
        customerApi: widget.customerApi,
        session: widget.session,
        onSessionUpdated: widget.onSessionUpdated,
        onOrderPlaced: () => setState(() => _tabIndex = 1),
        onGoToTab: (idx) => setState(() => _tabIndex = idx),
      ),
      CustomerOrdersScreen(
        customerApi: widget.customerApi,
        session: widget.session,
        onViewBills: () => setState(() => _tabIndex = 2),
      ),
      CustomerBillsScreen(
        customerApi: widget.customerApi,
        session: widget.session,
        onSessionUpdated: widget.onSessionUpdated,
      ),
      CustomerWalletScreen(
        customerApi: widget.customerApi,
        session: widget.session,
        onSessionUpdated: widget.onSessionUpdated,
      ),
      CustomerProfileScreen(
        customerApi: widget.customerApi,
        session: widget.session,
        onSessionUpdated: widget.onSessionUpdated,
        onLogout: widget.onLogout,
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
                    titles[_tabIndex],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '${widget.session.customer.name} • ${widget.session.customer.phone}',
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
      body: tabs[_tabIndex],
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
          selectedIndex: _tabIndex,
          backgroundColor: Colors.white,
          indicatorColor: PosTheme.primarySoft,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.storefront_rounded, color: PosTheme.muted, size: 21),
              selectedIcon: Icon(Icons.storefront_rounded, color: PosTheme.primary, size: 21),
              label: 'Stores',
            ),
            NavigationDestination(
              icon: Icon(Icons.local_mall_rounded, color: PosTheme.muted, size: 21),
              selectedIcon: Icon(Icons.local_mall_rounded, color: PosTheme.primary, size: 21),
              label: 'Orders',
            ),
            NavigationDestination(
              icon: Icon(Icons.receipt_long_rounded, color: PosTheme.muted, size: 21),
              selectedIcon: Icon(Icons.receipt_long_rounded, color: PosTheme.primary, size: 21),
              label: 'Bills',
            ),
            NavigationDestination(
              icon: Icon(Icons.account_balance_wallet_rounded, color: PosTheme.muted, size: 21),
              selectedIcon: Icon(Icons.account_balance_wallet_rounded, color: PosTheme.primary, size: 21),
              label: 'Khata',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_rounded, color: PosTheme.muted, size: 21),
              selectedIcon: Icon(Icons.person_rounded, color: PosTheme.primary, size: 21),
              label: 'Account',
            ),
          ],
        ),
      ),
    );
  }
}
