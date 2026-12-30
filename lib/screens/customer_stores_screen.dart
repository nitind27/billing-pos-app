import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/customer_models.dart';
import '../models/pos_models.dart';
import '../services/customer_api.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/app_icon.dart';
import '../widgets/customer_avatar.dart';
import '../widgets/product_thumbnail.dart';
import 'customer_store_catalog_screen.dart';

class CustomerStoresController extends GetxController {
  CustomerStoresController({
    required this.customerApi,
    required this.session,
    required this.onSessionUpdated,
  });

  final CustomerApi customerApi;
  final CustomerSession session;
  final ValueChanged<CustomerSession> onSessionUpdated;

  List<PublicStoreCard> stores = [];
  List<Map<String, String>> categories = [];
  String selectedCat = 'ALL';
  String search = '';
  bool loading = true;
  String? error;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  void setCategory(String code) {
    selectedCat = code;
    update();
    load();
  }

  void setSearch(String value) {
    search = value;
  }

  void clearSearch() {
    search = '';
    update();
    load();
  }

  void submitSearch(String value) {
    search = value;
    load();
  }

  Future<void> load() async {
    loading = stores.isEmpty;
    error = null;
    update();
    try {
      final results = await Future.wait([
        customerApi.refreshMe(session),
        customerApi.fetchStores(
          session,
          q: search,
          category: selectedCat,
        ),
      ]);
      if (isClosed) return;
      final refreshed = results[0] as CustomerSession;
      final data = results[1]
          as ({
            List<PublicStoreCard> stores,
            List<Map<String, String>> categories,
          });
      onSessionUpdated(refreshed);
      stores = data.stores;
      categories = data.categories;
    } on PosApiException catch (e) {
      if (!isClosed) error = e.message;
    } catch (_) {
      if (!isClosed) error = 'Failed to load stores.';
    } finally {
      if (!isClosed) {
        loading = false;
        update();
      }
    }
  }
}

class CustomerStoresScreen extends StatelessWidget {
  const CustomerStoresScreen({
    super.key,
    required this.customerApi,
    required this.session,
    required this.onSessionUpdated,
    required this.onOrderPlaced,
    required this.onGoToTab,
  });

  final CustomerApi customerApi;
  final CustomerSession session;
  final ValueChanged<CustomerSession> onSessionUpdated;
  final VoidCallback onOrderPlaced;
  final ValueChanged<int> onGoToTab;

  @override
  Widget build(BuildContext context) {
    final cust = session.customer;
    final sum = session.summary;

    return GetBuilder<CustomerStoresController>(
      global: false,
      init: CustomerStoresController(
        customerApi: customerApi,
        session: session,
        onSessionUpdated: onSessionUpdated,
      ),
      builder: (c) => RefreshIndicator(
        onRefresh: c.load,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            // Customer Hero Summary Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [PosTheme.ink, PosTheme.emeraldDeep],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CustomerAvatar(
                        name: cust.name,
                        serverUrl: session.serverUrl,
                        photoUrl: cust.photoUrl,
                        radius: 22,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Hello, ${cust.name}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '📞 ${cust.phone}${cust.city != null && cust.city!.isNotEmpty ? " • ${cust.city}" : ""}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${sum.linkedStoresCount} Stores',
                          style: const TextStyle(
                            color: Color(0xFF6EE7B7),
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      _CustStatTap(
                        label: 'My Bills',
                        value: '${sum.totalBills}',
                        sub: formatInr(sum.totalSpent),
                        onTap: () => onGoToTab(2),
                      ),
                      const SizedBox(width: 8),
                      _CustStatTap(
                        label: 'Live Orders',
                        value: '${sum.activeOrdersCount}',
                        sub: 'Track status',
                        onTap: () => onGoToTab(1),
                      ),
                      const SizedBox(width: 8),
                      _CustStatTap(
                        label: 'Points / Due',
                        value: '${sum.totalLoyaltyPoints} pts',
                        sub: sum.totalBalanceDue > 0
                            ? 'Due ${formatInr(sum.totalBalanceDue)}'
                            : 'Zero due',
                        onTap: () => onGoToTab(3),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // Search Box
            TextField(
              decoration: InputDecoration(
                hintText: 'Search stores by name, city or service...',
                prefixIcon: const AppIcon(HugeIcons.strokeRoundedSearch01, size: 18),
                suffixIcon: c.search.isNotEmpty
                    ? IconButton(
                        icon: const AppIcon(HugeIcons.strokeRoundedCancel01),
                        onPressed: c.clearSearch,
                      )
                    : null,
              ),
              onSubmitted: c.submitSearch,
              onChanged: c.setSearch,
            ),

            if (c.categories.isNotEmpty) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 42,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: const Text(
                          'All Stores',
                          style: TextStyle(fontSize: 11.5),
                        ),
                        selected: c.selectedCat == 'ALL',
                        onSelected: (_) => c.setCategory('ALL'),
                      ),
                    ),
                    ...c.categories.map(
                      (cat) => Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(
                            cat['shortLabel'] ?? cat['code'] ?? '',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          selected: c.selectedCat == cat['code'],
                          onSelected: (_) =>
                              c.setCategory(cat['code'] ?? 'ALL'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 14),
            Text(
              'Explore Stores & Services (${c.stores.length})',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14.5,
              ),
            ),
            const SizedBox(height: 8),

            if (c.loading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (c.error != null)
              Center(
                child: Column(
                  children: [
                    Text(
                      c.error!,
                      style: const TextStyle(color: PosTheme.danger),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: c.load,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              )
            else if (c.stores.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No matching stores found right now. Pull down to refresh.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: PosTheme.muted),
                  ),
                ),
              )
            else
              ...c.stores.map(
                (st) => Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: PosTheme.border),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CustomerStoreCatalogScreen(
                          customerApi: customerApi,
                          session: session,
                          storeCard: st,
                          onOrderPlaced: () {
                            onOrderPlaced();
                            c.load();
                          },
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          ProductThumbnail(
                            serverUrl: session.serverUrl,
                            imageUrl: st.logoUrl,
                            size: 54,
                            borderRadius: 12,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        st.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 14.5,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 120,
                                      ),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: PosTheme.emeraldSoft,
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          st.categoryLabel,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: PosTheme.primaryDark,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${st.city ?? "Verified Store"} • ${st.productCount} items / services',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: PosTheme.slate,
                                  ),
                                ),
                                if (st.myBillsCount > 0 ||
                                    st.myLoyaltyPoints > 0 ||
                                    st.myBalanceDue > 0) ...[
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 6,
                                    children: [
                                      if (st.myBillsCount > 0)
                                        _BadgeChip(
                                          '${st.myBillsCount} Bills',
                                          PosTheme.indigo,
                                        ),
                                      if (st.myLoyaltyPoints > 0)
                                        _BadgeChip(
                                          '${st.myLoyaltyPoints} Pts',
                                          PosTheme.emerald,
                                        ),
                                      if (st.myBalanceDue > 0)
                                        _BadgeChip(
                                          'Due ${formatInr(st.myBalanceDue)}',
                                          PosTheme.danger,
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const AppIcon(
                            HugeIcons.strokeRoundedArrowRight01,
                            color: PosTheme.muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CustStatTap extends StatelessWidget {
  const _CustStatTap({
    required this.label,
    required this.value,
    required this.sub,
    required this.onTap,
  });

  final String label;
  final String value;
  final String sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(color: Colors.white70, fontSize: 10),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 13.5,
                ),
              ),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFF6EE7B7), fontSize: 10),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BadgeChip extends StatelessWidget {
  const _BadgeChip(this.text, this.color);
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
