import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/customer_models.dart';
import '../models/pos_models.dart';
import 'pos_api.dart';
import 'scanner_api.dart';

class CustomerApi {
  static const _sessionKey = 'customer_panel_session_v1';

  final ScannerApi scannerApi = ScannerApi();

  Map<String, String> _headers(CustomerSession session) => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${session.token}',
      };

  Map<String, dynamic> _decodeJson(String body) {
    try {
      final d = jsonDecode(body);
      return d is Map<String, dynamic> ? d : {};
    } catch (_) {
      return {};
    }
  }

  Never _throwError(http.Response res, String fallback) {
    final data = _decodeJson(res.body);
    final msg = data['error']?.toString().trim();
    throw PosApiException(
      msg != null && msg.isNotEmpty ? msg : fallback,
      statusCode: res.statusCode,
    );
  }

  Future<CustomerSession?> loadSavedSession() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_sessionKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final session = CustomerSession.fromJson(_decodeJson(raw));
      if (session.token.isEmpty || session.customer.id.isEmpty) return null;
      return session;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSession(CustomerSession session) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sessionKey, jsonEncode(session.toJson()));
  }

  Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionKey);
  }

  Future<CustomerSession> register({
    required String serverUrl,
    required String name,
    required String phone,
    required String password,
    String? email,
    String? city,
    String? address,
    String? photoUrl,
  }) async {
    final cleanUrl = scannerApi.normalizeUrl(serverUrl);
    if (cleanUrl.isEmpty) {
      throw PosApiException('Server URL is required.');
    }
    final res = await http
        .post(
          Uri.parse('$cleanUrl/api/customer/register'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'name': name.trim(),
            'phone': phone.trim(),
            'password': password,
            if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
            if (city != null && city.trim().isNotEmpty) 'city': city.trim(),
            if (address != null && address.trim().isNotEmpty)
              'address': address.trim(),
            if (photoUrl != null && photoUrl.trim().isNotEmpty)
              'photoUrl': photoUrl.trim(),
          }),
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Registration failed');
    }

    final data = _decodeJson(res.body);
    final session = CustomerSession(
      token: (data['token'] ?? '').toString(),
      serverUrl: cleanUrl,
      customer: CustomerAccountModel.fromJson(
        (data['customer'] as Map<String, dynamic>?) ?? const {},
      ),
      summary: data['summary'] is Map<String, dynamic>
          ? CustomerCrossStoreSummary.fromJson(
              data['summary'] as Map<String, dynamic>,
            )
          : const CustomerCrossStoreSummary(),
    );
    await saveSession(session);
    return session;
  }

  Future<CustomerSession> login({
    required String serverUrl,
    required String phoneOrEmail,
    required String password,
  }) async {
    final cleanUrl = scannerApi.normalizeUrl(serverUrl);
    if (cleanUrl.isEmpty) {
      throw PosApiException('Server URL is required.');
    }
    final res = await http
        .post(
          Uri.parse('$cleanUrl/api/customer/login'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'identifier': phoneOrEmail.trim(),
            'password': password,
          }),
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Invalid contact number or password');
    }

    final data = _decodeJson(res.body);
    final session = CustomerSession(
      token: (data['token'] ?? '').toString(),
      serverUrl: cleanUrl,
      customer: CustomerAccountModel.fromJson(
        (data['customer'] as Map<String, dynamic>?) ?? const {},
      ),
      summary: data['summary'] is Map<String, dynamic>
          ? CustomerCrossStoreSummary.fromJson(
              data['summary'] as Map<String, dynamic>,
            )
          : const CustomerCrossStoreSummary(),
    );
    await saveSession(session);
    return session;
  }

  Future<CustomerSession> refreshMe(CustomerSession session) async {
    final res = await http
        .get(
          Uri.parse('${session.serverUrl}/api/customer/me'),
          headers: _headers(session),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Session expired');
    }
    final data = _decodeJson(res.body);
    final updated = session.copyWith(
      customer: CustomerAccountModel.fromJson(
        (data['customer'] as Map<String, dynamic>?) ?? const {},
      ),
      summary: data['summary'] is Map<String, dynamic>
          ? CustomerCrossStoreSummary.fromJson(
              data['summary'] as Map<String, dynamic>,
            )
          : session.summary,
    );
    await saveSession(updated);
    return updated;
  }

  Future<CustomerSession> updateProfile(
    CustomerSession session, {
    String? name,
    String? email,
    String? city,
    String? address,
    String? photoUrl,
    String? currentPassword,
    String? newPassword,
  }) async {
    final res = await http
        .patch(
          Uri.parse('${session.serverUrl}/api/customer/me'),
          headers: _headers(session),
          body: jsonEncode({
            'name': ?name,
            'email': ?email,
            'city': ?city,
            'address': ?address,
            'photoUrl': ?photoUrl,
            'currentPassword': ?currentPassword,
            if (newPassword != null && newPassword.isNotEmpty)
              'newPassword': newPassword,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to update profile');
    }
    final data = _decodeJson(res.body);
    final updated = session.copyWith(
      token: (data['token'] ?? session.token).toString(),
      customer: CustomerAccountModel.fromJson(
        (data['customer'] as Map<String, dynamic>?) ?? const {},
      ),
      summary: data['summary'] is Map<String, dynamic>
          ? CustomerCrossStoreSummary.fromJson(
              data['summary'] as Map<String, dynamic>,
            )
          : session.summary,
    );
    await saveSession(updated);
    return updated;
  }

  Future<({List<PublicStoreCard> stores, List<Map<String, String>> categories})>
      fetchStores(
    CustomerSession session, {
    String q = '',
    String category = 'ALL',
  }) async {
    final params = <String, String>{};
    if (q.trim().isNotEmpty) params['q'] = q.trim();
    if (category != 'ALL') params['category'] = category;
    final uri = Uri.parse('${session.serverUrl}/api/customer/stores')
        .replace(queryParameters: params.isEmpty ? null : params);
    final res = await http
        .get(uri, headers: _headers(session))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to fetch stores');
    }
    final data = _decodeJson(res.body);
    final stores = (data['stores'] is List ? data['stores'] as List : const [])
        .whereType<Map<String, dynamic>>()
        .map(PublicStoreCard.fromJson)
        .toList();
    final cats =
        (data['categories'] is List ? data['categories'] as List : const [])
            .whereType<Map<String, dynamic>>()
            .map(
              (c) => {
                'code': (c['code'] ?? '').toString(),
                'shortLabel': (c['shortLabel'] ?? c['name'] ?? '').toString(),
              },
            )
            .toList();
    return (stores: stores, categories: cats);
  }

  Future<
      ({
        PublicStoreCard store,
        List<PosProduct> products,
        List<String> categories,
        List<String> tables,
      })> fetchStoreCatalog(
    CustomerSession session,
    String storeId, {
    String q = '',
    String category = 'ALL',
  }) async {
    final params = <String, String>{};
    if (q.trim().isNotEmpty) params['q'] = q.trim();
    if (category != 'ALL') params['category'] = category;
    final uri = Uri.parse(
      '${session.serverUrl}/api/customer/stores/$storeId/catalog',
    ).replace(queryParameters: params.isEmpty ? null : params);
    final res = await http
        .get(uri, headers: _headers(session))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to load store catalog');
    }
    final data = _decodeJson(res.body);
    final store = PublicStoreCard.fromJson(
      (data['store'] as Map<String, dynamic>?) ?? const {},
    );
    final products =
        (data['products'] is List ? data['products'] as List : const [])
            .whereType<Map<String, dynamic>>()
            .map(PosProduct.fromJson)
            .toList();
    final cats =
        (data['categories'] is List ? data['categories'] as List : const [])
            .whereType<Map<String, dynamic>>()
            .map((c) => (c['name'] ?? '').toString())
            .where((s) => s.isNotEmpty)
            .toList();
    final tables = (data['tables'] is List ? data['tables'] as List : const [])
        .whereType<Map<String, dynamic>>()
        .map((t) => (t['tableName'] ?? '').toString())
        .where((s) => s.isNotEmpty)
        .toList();
    return (store: store, products: products, categories: cats, tables: tables);
  }

  Future<List<CustomerOrderModel>> fetchOrders(CustomerSession session) async {
    final uri = Uri.parse('${session.serverUrl}/api/customer/orders');
    final res = await http
        .get(uri, headers: _headers(session))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to fetch orders');
    }
    final data = _decodeJson(res.body);
    return (data['orders'] is List ? data['orders'] as List : const [])
        .whereType<Map<String, dynamic>>()
        .map(CustomerOrderModel.fromJson)
        .toList();
  }

  Future<CustomerOrderModel> placeOrder(
    CustomerSession session, {
    required String storeId,
    required String orderType,
    required List<Map<String, dynamic>> items,
    String? deliveryAddress,
    String? notes,
    String? tableName,
  }) async {
    final res = await http
        .post(
          Uri.parse('${session.serverUrl}/api/customer/orders'),
          headers: _headers(session),
          body: jsonEncode({
            'storeId': storeId,
            'orderType': orderType,
            'items': items,
            if (deliveryAddress != null && deliveryAddress.trim().isNotEmpty)
              'deliveryAddress': deliveryAddress.trim(),
            if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
            if (tableName != null && tableName.trim().isNotEmpty)
              'tableName': tableName.trim(),
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to place order');
    }
    final data = _decodeJson(res.body);
    return CustomerOrderModel.fromJson(
      (data['order'] as Map<String, dynamic>?) ?? const {},
    );
  }

  Future<void> cancelOrder(CustomerSession session, String orderId) async {
    final res = await http
        .patch(
          Uri.parse('${session.serverUrl}/api/customer/orders'),
          headers: _headers(session),
          body: jsonEncode({'id': orderId, 'action': 'CANCEL'}),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Unable to cancel order');
    }
  }

  Future<
      ({
        CustomerCrossStoreSummary summary,
        List<CustomerBillModel> bills,
        List<CustomerKhataStoreCard> khataStores,
        List<StoreReminderModel> reminders,
      })> fetchBillsAndKhata(
    CustomerSession session, {
    String storeId = 'ALL',
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/customer/bills').replace(
      queryParameters: storeId != 'ALL' ? {'storeId': storeId} : null,
    );
    final res = await http
        .get(uri, headers: _headers(session))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to load bills & ledger');
    }
    final data = _decodeJson(res.body);
    final summary = data['summary'] is Map<String, dynamic>
        ? CustomerCrossStoreSummary.fromJson(
            data['summary'] as Map<String, dynamic>,
          )
        : session.summary;
    final bills = (data['bills'] is List ? data['bills'] as List : const [])
        .whereType<Map<String, dynamic>>()
        .map(CustomerBillModel.fromJson)
        .toList();
    final khata =
        (data['khataStores'] is List ? data['khataStores'] as List : const [])
            .whereType<Map<String, dynamic>>()
            .map(CustomerKhataStoreCard.fromJson)
            .toList();
    final rems =
        (data['reminders'] is List ? data['reminders'] as List : const [])
            .whereType<Map<String, dynamic>>()
            .map(StoreReminderModel.fromJson)
            .toList();
    return (
      summary: summary,
      bills: bills,
      khataStores: khata,
      reminders: rems,
    );
  }
}
