import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/pos_models.dart';
import 'pos_api.dart';

class StaffMenuOption {
  const StaffMenuOption({
    required this.key,
    required this.label,
    required this.hint,
  });

  final String key;
  final String label;
  final String hint;
}

class StaffMenuKeys {
  static const home = 'home';
  static const pos = 'pos';
  static const tables = 'tables';
  static const stock = 'stock';
  static const bills = 'bills';
  static const liveOrders = 'live_orders';
  static const kitchen = 'kitchen';
  static const scanner = 'scanner';
  static const ledger = 'ledger';
  static const reports = 'reports';
  static const swiggy = 'swiggy';
  static const todayMenu = 'today_menu';

  static List<StaffMenuOption> optionsFor({required bool hospitality}) {
    return [
      const StaffMenuOption(key: pos, label: 'POS Bill', hint: 'Counter billing & cart'),
      if (hospitality)
        const StaffMenuOption(key: tables, label: 'Tables & KOT', hint: 'Floor booking and kitchen order'),
      const StaffMenuOption(key: bills, label: 'Bills', hint: 'Today and old invoices'),
      const StaffMenuOption(key: liveOrders, label: 'Live Incoming', hint: 'Running orders list'),
      if (hospitality)
        const StaffMenuOption(key: kitchen, label: 'Kitchen', hint: 'Chef KDS queue'),
      const StaffMenuOption(key: stock, label: 'Menu / Stock', hint: 'Items, dishes and stock'),
      const StaffMenuOption(key: scanner, label: 'PC Scanner', hint: 'Wireless barcode scanner'),
      const StaffMenuOption(key: ledger, label: 'Udhaar Ledger', hint: 'Customer credit'),
      if (hospitality)
        const StaffMenuOption(key: swiggy, label: 'Swiggy / Zomato', hint: 'Online delivery orders'),
      if (hospitality)
        const StaffMenuOption(key: todayMenu, label: 'QR Menu', hint: 'Today special menu QR'),
      const StaffMenuOption(key: reports, label: 'Reports', hint: 'GST and sales reports'),
    ];
  }

  static List<String> defaultsForRole(String role, {required bool hospitality}) {
    switch (role) {
      case 'WAITER':
        return [tables, liveOrders, kitchen];
      case 'CHEF':
        return [kitchen];
      case 'SCANNER_STAFF':
        return [stock, scanner];
      case 'CASHIER':
        return [
          if (hospitality) tables,
          pos,
          bills,
          liveOrders,
        ];
      case 'MANAGER':
      case 'STORE_OWNER':
      case 'SUPER_ADMIN':
        return optionsFor(hospitality: hospitality).map((o) => o.key).toList();
      default:
        return [pos, bills];
    }
  }
}

class StaffAccessStore {
  static String _prefsKey(String storeId, String staffId) =>
      'staff_menu_access_${storeId}_$staffId';

  static List<String>? fromStore(StoreProfile? store, String staffId) {
    final raw = store?.featureOverrides?['staffMenuAccess'];
    if (raw is! Map) return null;
    final mine = raw[staffId];
    if (mine is! List) return null;
    return mine.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
  }

  static Future<void> saveLocal({
    required String storeId,
    required String staffId,
    required List<String> menus,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey(storeId, staffId), jsonEncode(menus));
  }

  static Future<List<String>?> loadLocal({
    required String storeId,
    required String staffId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey(storeId, staffId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
      }
    } catch (_) {}
    return null;
  }

  static Future<List<String>> resolveForSession(UserSession session) async {
    if (session.isManagerOrOwner) {
      return StaffMenuKeys.defaultsForRole(
        session.role,
        hospitality: VerticalCategoryPreset.forStore(session.store).isHospitality,
      );
    }
    final storeId = session.storeId ?? session.store?.id ?? '';
    final fromServer = fromStore(session.store, session.userId);
    if (fromServer != null && fromServer.isNotEmpty) {
      if (storeId.isNotEmpty) {
        await saveLocal(storeId: storeId, staffId: session.userId, menus: fromServer);
      }
      return fromServer;
    }
    if (storeId.isNotEmpty) {
      final local = await loadLocal(storeId: storeId, staffId: session.userId);
      if (local != null && local.isNotEmpty) return local;
    }
    return StaffMenuKeys.defaultsForRole(
      session.role,
      hospitality: VerticalCategoryPreset.forStore(session.store).isHospitality,
    );
  }

  static Future<UserSession> applyToSession(UserSession session) async {
    final menus = await resolveForSession(session);
    return session.copyWith(menuAccess: menus);
  }

  static Future<StoreProfile?> persist({
    required PosApi posApi,
    required UserSession session,
    required String staffId,
    required List<String> menus,
  }) async {
    final storeId = session.storeId ?? session.store?.id ?? '';
    if (storeId.isNotEmpty) {
      await saveLocal(storeId: storeId, staffId: staffId, menus: menus);
    }

    try {
      await posApi.updateStaff(session, staffId, {
        'permissions': menus,
        'menuAccess': menus,
      });
    } catch (_) {
      // Staff API may ignore extra fields; store + local copy still keep access.
    }

    try {
      final current = Map<String, dynamic>.from(session.store?.featureOverrides ?? {});
      final access = <String, dynamic>{};
      final existing = current['staffMenuAccess'];
      if (existing is Map) {
        existing.forEach((key, value) {
          access[key.toString()] = value;
        });
      }
      access[staffId] = menus;
      current['staffMenuAccess'] = access;
      return await posApi.updateStoreSettings(session, {
        'featureOverrides': current,
      });
    } catch (_) {
      return null;
    }
  }
}
