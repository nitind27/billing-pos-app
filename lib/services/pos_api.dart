import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/pos_models.dart';
import '../models/scanner_models.dart';
import 'offline_sync_service.dart';
import 'realtime_socket_service.dart';
import 'scanner_api.dart';
import 'staff_access_store.dart';

class PosApiException implements Exception {
  PosApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class PosApi {
  static const _sessionKey = 'billin_pos_user_session_v1';

  final ScannerApi scannerApi = ScannerApi();
  final OfflineSyncService offlineSync = OfflineSyncService();
  final RealtimeSocketService realtime = RealtimeSocketService();

  Future<UserSession?> loadSavedSession() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_sessionKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        var session = UserSession.fromJson(decoded);
        if (session.token.isEmpty || session.serverUrl.isEmpty) return null;
        session = await StaffAccessStore.applyToSession(session);
        await offlineSync.bindSession(session, () => _authHeaders(session));
        realtime.bindSession(session, () => _authHeaders(session));
        return session;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSession(UserSession session) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sessionKey, session.toRawJson());
    if (session.linkedStation != null) {
      await scannerApi.saveStation(session.linkedStation!);
    }
    await offlineSync.bindSession(session, () => _authHeaders(session));
    realtime.bindSession(session, () => _authHeaders(session));
  }

  Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionKey);
    offlineSync.unbindSession();
    realtime.unbindSession();
  }

  Map<String, String> _authHeaders(UserSession session) {
    final cookieParts = <String>[
      'vb_token=${session.token}',
      if (session.storeId != null && session.storeId!.isNotEmpty)
        'vb_active_store=${session.storeId}',
    ];
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer ${session.token}',
      'Cookie': cookieParts.join('; '),
      if (session.storeId != null && session.storeId!.isNotEmpty)
        'x-store-id': session.storeId!,
    };
  }

  String _extractCookieValue(String? setCookieHeader, String name) {
    if (setCookieHeader == null || setCookieHeader.isEmpty) return '';
    final match = RegExp('(?:^|,\\s*)$name=([^;\\s]+)').firstMatch(setCookieHeader);
    return match?.group(1)?.trim() ?? '';
  }

  Map<String, dynamic> _decodeJson(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
      return {};
    } catch (_) {
      return {};
    }
  }

  Never _throwError(http.Response res, String fallback) {
    final data = _decodeJson(res.body);
    throw PosApiException(
      (data['error'] ?? '$fallback (${res.statusCode})').toString(),
      statusCode: res.statusCode,
    );
  }

  PairedStation? _stationFromApi(
    dynamic raw,
    String baseUrl,
    StoreProfile? store,
  ) {
    if (raw is! Map<String, dynamic>) return null;
    final token = (raw['secretToken'] ?? '').toString();
    final code = (raw['code'] ?? '').toString();
    if (token.isEmpty || code.isEmpty) return null;
    return PairedStation(
      serverUrl: baseUrl,
      stationToken: token,
      stationCode: code,
      stationLabel: (raw['label'] ?? 'Counter').toString(),
      activeScreen: (raw['activeScreen'] ?? 'BILLING').toString(),
      storeName: store?.name ?? 'Store',
      storeCategory: store?.category ?? 'GENERAL',
    );
  }

  Future<UserSession> login({
    required String serverUrl,
    required String email,
    required String password,
  }) async {
    final baseUrl = scannerApi.normalizeUrl(serverUrl);
    if (baseUrl.isEmpty) {
      throw PosApiException('Please enter a valid POS Server URL.');
    }

    final uri = Uri.parse('$baseUrl/api/auth/login');
    http.Response res;
    try {
      res = await http
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': email.trim(),
              'password': password,
            }),
          )
          .timeout(const Duration(seconds: 12));
    } catch (_) {
      final offlineSession = await offlineSync.tryOfflineLogin(
        serverUrl: baseUrl,
        email: email,
        password: password,
      );
      if (offlineSession != null) {
        await saveSession(offlineSession);
        return offlineSession;
      }
      throw PosApiException(
        'Offline & no cached credentials for this account. Connect once online to enable offline mode.',
      );
    }

    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Sign in failed');
    }

    final data = _decodeJson(res.body);
    final setCookie = res.headers['set-cookie'];
    var token = (data['token'] ?? '').toString().trim();
    if (token.isEmpty) {
      token = _extractCookieValue(setCookie, 'vb_token');
    }

    final userMap = data['user'] is Map<String, dynamic>
        ? data['user'] as Map<String, dynamic>
        : <String, dynamic>{};

    if (token.isEmpty) {
      throw PosApiException('Server did not return mobile auth token.');
    }

    final role = (userMap['role'] ?? 'CASHIER').toString();
    if (role == 'SUPER_ADMIN') {
      throw PosApiException(
        'Super Admin portal is only available on Web. Please sign in with a Store Owner or Staff account.',
      );
    }

    var store = data['store'] is Map<String, dynamic>
        ? StoreProfile.fromJson(data['store'] as Map<String, dynamic>)
        : null;
    var effectiveStoreId = userMap['storeId']?.toString() ?? store?.id;
    if ((effectiveStoreId == null || effectiveStoreId.isEmpty)) {
      final cookieStore = _extractCookieValue(setCookie, 'vb_active_store');
      if (cookieStore.isNotEmpty) effectiveStoreId = cookieStore;
    }

    var session = UserSession(
      token: token,
      serverUrl: baseUrl,
      userId: (userMap['userId'] ?? '').toString(),
      name: (userMap['name'] ?? '').toString(),
      email: (userMap['email'] ?? email).toString(),
      role: role,
      storeId: effectiveStoreId,
      store: store,
      linkedStation: _stationFromApi(data['scannerStation'], baseUrl, store),
    );

    // Fallback when live server hasn't pulled latest login payload yet:
    // hydrate StoreProfile via cookie/Bearer
    if (session.store == null) {
      try {
        final storeRes = await http
            .get(
              Uri.parse('$baseUrl/api/pos/store'),
              headers: _authHeaders(session),
            )
            .timeout(const Duration(seconds: 8));
        if (storeRes.statusCode >= 200 && storeRes.statusCode < 300) {
          final storeData = _decodeJson(storeRes.body);
          if (storeData['store'] is Map<String, dynamic>) {
            store = StoreProfile.fromJson(
              storeData['store'] as Map<String, dynamic>,
            );
            session = session.copyWith(store: store);
          }
        }
      } catch (_) {
        // Ignore transient hydration error
      }
    }

    if (session.linkedStation == null &&
        session.storeId != null &&
        session.storeId!.isNotEmpty) {
      try {
        final stRes = await http
            .get(
              Uri.parse('$baseUrl/api/scanner/station'),
              headers: _authHeaders(session),
            )
            .timeout(const Duration(seconds: 6));
        if (stRes.statusCode >= 200 && stRes.statusCode < 300) {
          final stData = _decodeJson(stRes.body);
          final station = _stationFromApi(
            stData['station'],
            baseUrl,
            session.store,
          );
          if (station != null) {
            session = session.copyWith(linkedStation: station);
          }
        }
      } catch (_) {
        // Ignore transient station lookup failure
      }
    }

    session = await StaffAccessStore.applyToSession(session);
    await offlineSync.saveOfflineLogin(
      serverUrl: baseUrl,
      email: email,
      password: password,
      session: session,
    );
    await saveSession(session);
    return session;
  }

  Future<UserSession> refreshMe(UserSession current) async {
    final uri = Uri.parse('${current.serverUrl}/api/auth/me');
    final res = await http
        .get(uri, headers: _authHeaders(current))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to refresh profile');
    }
    final data = _decodeJson(res.body);
    final store = data['activeStore'] is Map<String, dynamic>
        ? StoreProfile.fromJson(data['activeStore'] as Map<String, dynamic>)
        : current.store;
    final station = _stationFromApi(
      data['scannerStation'],
      current.serverUrl,
      store,
    );
    var updated = current.copyWith(store: store, linkedStation: station);
    updated = await StaffAccessStore.applyToSession(updated);
    await saveSession(updated);
    return updated;
  }

  Future<({
    List<PosProduct> products,
    int totalCount,
    int totalUnits,
    int lowStockCount,
    int outOfStockCount,
    double stockValue,
    List<String> categories,
  })> fetchProducts(
    UserSession session, {
    String q = '',
    String category = 'ALL',
    String stockStatus = 'ALL',
    int page = 1,
    int limit = 80,
  }) async {
    ({
      List<PosProduct> products,
      int totalCount,
      int totalUnits,
      int lowStockCount,
      int outOfStockCount,
      double stockValue,
      List<String> categories,
    }) filterOffline() {
      final pool = offlineSync.snapshot?.products ?? const <PosProduct>[];
      final ql = q.trim().toLowerCase();
      final cats = <String>{};
      var totalUnits = 0;
      var lowCount = 0;
      var outCount = 0;
      var stockVal = 0.0;
      for (final p in pool) {
        if (p.category.isNotEmpty) cats.add(p.category);
        totalUnits += p.stockQty.round();
        if (p.isOutOfStock) outCount++;
        if (p.isLowStock) lowCount++;
        stockVal += p.stockQty * p.sellingPrice;
      }
      final filtered = pool.where((p) {
        if (category != 'ALL' && p.category != category) return false;
        if (stockStatus == 'OUT_OF_STOCK' && !p.isOutOfStock) return false;
        if (stockStatus == 'LOW_STOCK' && !p.isLowStock) return false;
        if (stockStatus == 'IN_STOCK' && p.isOutOfStock) return false;
        if (ql.isEmpty) return true;
        return p.name.toLowerCase().contains(ql) ||
            (p.brand ?? '').toLowerCase().contains(ql) ||
            p.barcode.toLowerCase().contains(ql) ||
            p.sku.toLowerCase().contains(ql);
      }).toList();
      return (
        products: filtered,
        totalCount: filtered.length,
        totalUnits: totalUnits,
        lowStockCount: lowCount,
        outOfStockCount: outCount,
        stockValue: stockVal,
        categories: cats.toList()..sort(),
      );
    }

    try {
      final params = <String, String>{
        'page': page.toString(),
        'limit': limit.toString(),
        if (q.trim().isNotEmpty) 'q': q.trim(),
        if (category != 'ALL') 'category': category,
        if (stockStatus != 'ALL') 'stockStatus': stockStatus,
      };
      final uri = Uri.parse('${session.serverUrl}/api/pos/products')
          .replace(queryParameters: params);
      final res = await http
          .get(uri, headers: _authHeaders(session))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _throwError(res, 'Failed to load products');
      }
      offlineSync.markNetworkState(true);
      final data = _decodeJson(res.body);
      final list = (data['products'] is List ? data['products'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map(PosProduct.fromJson)
          .toList();
      final stats = data['stats'] is Map<String, dynamic>
          ? data['stats'] as Map<String, dynamic>
          : <String, dynamic>{};
      final catGroups =
          data['categoryCounts'] is List ? data['categoryCounts'] as List : const [];
      final categories = catGroups
          .whereType<Map<String, dynamic>>()
          .map((c) => (c['category'] ?? '').toString())
          .where((c) => c.isNotEmpty)
          .toList();

      if (q.trim().isEmpty && category == 'ALL' && stockStatus == 'ALL') {
        offlineSync.cacheFetchedProducts(list, session.store);
      }

      return (
        products: list,
        totalCount: toInt(data['totalCount'], list.length),
        totalUnits: toInt(stats['totalUnits']),
        lowStockCount: toInt(stats['lowStockCount']),
        outOfStockCount: toInt(stats['outOfStockCount']),
        stockValue: toDouble(stats['stockValue']),
        categories: categories,
      );
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        offlineSync.markNetworkState(false);
        return filterOffline();
      }
      rethrow;
    }
  }

  Future<({PosProduct? inStoreProduct, Map<String, dynamic>? suggestion})>
  lookupBarcode(UserSession session, String code) async {
    final clean = code.trim().toLowerCase();
    PosProduct? findCached() {
      for (final p in offlineSync.snapshot?.products ?? const <PosProduct>[]) {
        if (p.barcode.toLowerCase() == clean || p.sku.toLowerCase() == clean) {
          return p;
        }
      }
      return null;
    }

    if (!offlineSync.isOnline) {
      final cached = findCached();
      if (cached != null) {
        return (inStoreProduct: cached, suggestion: null);
      }
    }

    try {
      final uri = Uri.parse(
        '${session.serverUrl}/api/pos/barcode-lookup?code=${Uri.encodeQueryComponent(code.trim())}',
      );
      final res = await http
          .get(uri, headers: _authHeaders(session))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _throwError(res, 'Barcode lookup failed');
      }
      offlineSync.markNetworkState(true);
      final data = _decodeJson(res.body);
      final product = data['inStore'] == true &&
              data['product'] is Map<String, dynamic>
          ? PosProduct.fromJson(data['product'] as Map<String, dynamic>)
          : null;
      if (product != null) {
        offlineSync.upsertCachedProduct(product);
      }
      final suggestion = data['suggestion'] is Map<String, dynamic>
          ? data['suggestion'] as Map<String, dynamic>
          : null;
      return (inStoreProduct: product, suggestion: suggestion);
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        offlineSync.markNetworkState(false);
        return (inStoreProduct: findCached(), suggestion: null);
      }
      rethrow;
    }
  }

  Future<PosProduct> createProduct(
    UserSession session,
    Map<String, dynamic> payload,
  ) async {
    try {
      final uri = Uri.parse('${session.serverUrl}/api/pos/products');
      final res = await http
          .post(
            uri,
            headers: _authHeaders(session),
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _throwError(res, 'Failed to create product');
      }
      offlineSync.markNetworkState(true);
      final data = _decodeJson(res.body);
      final created = PosProduct.fromJson(data['product'] as Map<String, dynamic>);
      offlineSync.upsertCachedProduct(created);
      return created;
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        offlineSync.markNetworkState(false);
        return offlineSync.queueOfflineProductCreate(session, payload);
      }
      rethrow;
    }
  }

  Future<({String? imageUrl, List<String> candidates})>
  searchProductImageWithCandidates(
    UserSession session, {
    String? barcode,
    String? query,
    String? productId,
  }) async {
    try {
      final uri = Uri.parse('${session.serverUrl}/api/pos/product-image');
      final res = await http
          .post(
            uri,
            headers: _authHeaders(session),
            body: jsonEncode({
              'action': 'search',
              if (barcode != null && barcode.trim().isNotEmpty)
                'barcode': barcode.trim(),
              if (query != null && query.trim().isNotEmpty) 'query': query.trim(),
              if (productId != null && productId.trim().isNotEmpty)
                'productId': productId.trim(),
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return (imageUrl: null, candidates: const <String>[]);
      }
      final data = _decodeJson(res.body);
      final rawImg = data['imageUrl']?.toString().trim();
      final img = (rawImg != null && rawImg.isNotEmpty) ? rawImg : null;
      final candidates =
          (data['candidates'] is List ? data['candidates'] as List : const [])
              .map((c) => c.toString().trim())
              .where((c) => c.isNotEmpty)
              .toList();
      return (imageUrl: img, candidates: candidates);
    } catch (_) {
      return (imageUrl: null, candidates: const <String>[]);
    }
  }

  Future<String?> searchProductImage(
    UserSession session, {
    String? barcode,
    String? query,
    String? productId,
  }) async {
    final res = await searchProductImageWithCandidates(
      session,
      barcode: barcode,
      query: query,
      productId: productId,
    );
    return res.imageUrl;
  }

  Future<String> uploadProductImageFile(
    UserSession session,
    String filePath, {
    String? barcode,
    String? name,
    String? productId,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/product-image');
    final req = http.MultipartRequest('POST', uri);
    final authHeader = _authHeaders(session)['Authorization'];
    if (authHeader != null) req.headers['Authorization'] = authHeader;
    if (barcode != null && barcode.trim().isNotEmpty) {
      req.fields['barcode'] = barcode.trim();
    }
    if (name != null && name.trim().isNotEmpty) {
      req.fields['name'] = name.trim();
    }
    if (productId != null && productId.trim().isNotEmpty) {
      req.fields['productId'] = productId.trim();
    }
    req.files.add(await http.MultipartFile.fromPath('file', filePath));

    final streamed = await req.send().timeout(const Duration(seconds: 25));
    final bodyText = await streamed.stream.bytesToString();
    final data = _decodeJson(bodyText);
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw PosApiException(
        (data['error'] ?? 'Image upload failed').toString(),
        statusCode: streamed.statusCode,
      );
    }
    return (data['imageUrl'] ?? '').toString();
  }

  Future<String> applyProductImageUrl(
    UserSession session,
    String url, {
    String? barcode,
    String? productId,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/product-image');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({
            'action': 'fromUrl',
            'url': url.trim(),
            if (barcode != null && barcode.trim().isNotEmpty)
              'barcode': barcode.trim(),
            if (productId != null && productId.trim().isNotEmpty)
              'productId': productId.trim(),
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to apply image URL');
    }
    final data = _decodeJson(res.body);
    return (data['imageUrl'] ?? url.trim()).toString();
  }

  Future<PosProduct> updateProduct(
    UserSession session,
    String productId,
    Map<String, dynamic> payload,
  ) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/products/$productId');
    final res = await http
        .patch(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to update product');
    }
    final data = _decodeJson(res.body);
    final updated = PosProduct.fromJson(data['product'] as Map<String, dynamic>);
    offlineSync.upsertCachedProduct(updated);
    return updated;
  }

  Future<void> deleteProduct(
    UserSession session,
    String productId,
  ) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/products/$productId');
    final res = await http
        .delete(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to delete product');
    }
    offlineSync.removeCachedProduct(productId);
  }

  Future<PosProduct> updateProductImage(
    UserSession session, {
    required String productId,
    required String? imageUrl,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/products/$productId');
    final res = await http
        .patch(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({'imageUrl': imageUrl}),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to update product image');
    }
    final data = _decodeJson(res.body);
    final updated = PosProduct.fromJson(data['product'] as Map<String, dynamic>);
    offlineSync.upsertCachedProduct(updated);
    return updated;
  }

  Future<PosProduct> adjustStock(
    UserSession session, {
    required String productId,
    required double qtyDelta,
    required String type,
    String? note,
  }) async {
    try {
      final uri =
          Uri.parse('${session.serverUrl}/api/pos/products/$productId/stock');
      final res = await http
          .post(
            uri,
            headers: _authHeaders(session),
            body: jsonEncode({
              'qtyDelta': qtyDelta,
              'type': type,
              'reference': 'Mobile App (${session.name})',
              if (note != null && note.isNotEmpty) 'note': note,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _throwError(res, 'Stock update failed');
      }
      offlineSync.markNetworkState(true);
      final data = _decodeJson(res.body);
      final updated = PosProduct.fromJson(data['product'] as Map<String, dynamic>);
      offlineSync.upsertCachedProduct(updated);
      return updated;
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        offlineSync.markNetworkState(false);
        return offlineSync.queueOfflineStockAdjust(
          productId: productId,
          qtyDelta: qtyDelta,
          type: type,
          note: note,
        );
      }
      rethrow;
    }
  }

  Future<PosInvoice> createInvoice(
    UserSession session,
    Map<String, dynamic> payload, {
    List<CartLine>? cartItems,
  }) async {
    Future<PosInvoice> saveOffline() async {
      offlineSync.markNetworkState(false);
      var resolved = cartItems;
      if (resolved == null) {
        final cached = offlineSync.snapshot?.products ?? const <PosProduct>[];
        final byId = {for (final p in cached) p.id: p};
        final rawItems = payload['items'] is List ? payload['items'] as List : const [];
        resolved = rawItems
            .whereType<Map<String, dynamic>>()
            .map((row) {
              final pid = (row['productId'] ?? '').toString();
              final prod = byId[pid] ??
                  PosProduct(
                    id: pid.isEmpty ? 'voice_${DateTime.now().millisecondsSinceEpoch}' : pid,
                    storeId: session.storeId ?? '',
                    name: (row['productName'] ?? 'Loose Item').toString(),
                    sku: 'LOOSE',
                    barcode: 'LOOSE',
                    category: 'Loose / Voice',
                    unit: (row['unit'] ?? 'pcs').toString(),
                    allowDecimalQty: true,
                    costPrice: 0,
                    mrp: toDouble(row['unitPrice']),
                    sellingPrice: toDouble(row['unitPrice']),
                    gstRate: toDouble(row['gstRate']),
                    stockQty: 9999,
                    lowStockAt: 0,
                    isActive: true,
                  );
              return CartLine(
                product: prod,
                qty: toDouble(row['qty'], 1),
                discountPct: toDouble(row['discountPct']),
              );
            })
            .toList();
      }
      return offlineSync.queueOfflineInvoice(
        session: session,
        requestPayload: payload,
        items: resolved,
      );
    }

    if (!offlineSync.isOnline) {
      return saveOffline();
    }

    try {
      final uri = Uri.parse('${session.serverUrl}/api/pos/invoices');
      final res = await http
          .post(
            uri,
            headers: _authHeaders(session),
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _throwError(res, 'Bill generation failed');
      }
      offlineSync.markNetworkState(true);
      final data = _decodeJson(res.body);
      final created = PosInvoice.fromJson(data['invoice'] as Map<String, dynamic>);
      if (data['updatedProducts'] is List) {
        final updatedProds = (data['updatedProducts'] as List)
            .whereType<Map<String, dynamic>>()
            .map(PosProduct.fromJson)
            .toList();
        offlineSync.upsertCachedProducts(updatedProds);
      }
      offlineSync.prependCachedInvoice(created);
      unawaited(offlineSync.refreshSnapshot());
      return created;
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        return saveOffline();
      }
      rethrow;
    }
  }

  Future<List<PosInvoice>> fetchInvoices(
    UserSession session, {
    String q = '',
    String paymentMode = 'ALL',
  }) async {
    List<PosInvoice> filterList(List<PosInvoice> source) {
      final ql = q.trim().toLowerCase();
      return source.where((inv) {
        if (paymentMode != 'ALL' && inv.paymentMode != paymentMode) return false;
        if (ql.isEmpty) return true;
        return inv.invoiceNo.toLowerCase().contains(ql) ||
            inv.customerName.toLowerCase().contains(ql) ||
            (inv.customerPhone ?? '').toLowerCase().contains(ql) ||
            (inv.tableName ?? '').toLowerCase().contains(ql) ||
            (inv.kotNo ?? '').toLowerCase().contains(ql);
      }).toList();
    }

    try {
      final params = <String, String>{
        if (q.trim().isNotEmpty) 'q': q.trim(),
        if (paymentMode != 'ALL') 'paymentMode': paymentMode,
      };
      final uri = Uri.parse('${session.serverUrl}/api/pos/invoices')
          .replace(queryParameters: params);
      final res = await http
          .get(uri, headers: _authHeaders(session))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _throwError(res, 'Failed to load bills');
      }
      offlineSync.markNetworkState(true);
      final data = _decodeJson(res.body);
      final remote =
          (data['invoices'] is List ? data['invoices'] as List : const [])
              .whereType<Map<String, dynamic>>()
              .map(PosInvoice.fromJson)
              .toList();
      if (q.trim().isEmpty && paymentMode == 'ALL') {
        offlineSync.cacheFetchedInvoices(remote, session.store);
      }
      final pendingOffline = (offlineSync.snapshot?.invoices ?? const <PosInvoice>[])
          .where((i) => i.id.startsWith('offline_inv_'))
          .toList();
      return filterList([...pendingOffline, ...remote]);
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        offlineSync.markNetworkState(false);
        return filterList(offlineSync.snapshot?.invoices ?? const <PosInvoice>[]);
      }
      rethrow;
    }
  }

  Future<PosInvoice> cancelInvoice(
    UserSession session,
    String invoiceId,
  ) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/invoices/$invoiceId');
    final res = await http
        .patch(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({'status': 'CANCELLED'}),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to cancel bill');
    }
    final data = _decodeJson(res.body);
    return PosInvoice.fromJson(data['invoice'] as Map<String, dynamic>);
  }

  Future<DashboardSummary> fetchSummary(UserSession session) async {
    try {
      final uri = Uri.parse('${session.serverUrl}/api/pos/summary');
      final res = await http
          .get(uri, headers: _authHeaders(session))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _throwError(res, 'Failed to load dashboard');
      }
      offlineSync.markNetworkState(true);
      final parsed = DashboardSummary.fromJson(_decodeJson(res.body));
      offlineSync.cacheServerSummary(
        session.storeId ?? session.store?.id ?? session.userId,
        parsed,
      );
      return parsed;
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        offlineSync.markNetworkState(false);
        return offlineSync.buildCachedSummary();
      }
      rethrow;
    }
  }

  Future<({
    List<PosCustomer> customers,
    double totalReceivable,
    int dueCount,
    int totalCustomers,
  })> fetchCustomers(
    UserSession session, {
    String q = '',
    String filter = 'ALL',
  }) async {
    ({
      List<PosCustomer> customers,
      double totalReceivable,
      int dueCount,
      int totalCustomers,
    }) filterOffline() {
      final pool = offlineSync.snapshot?.customers ?? const <PosCustomer>[];
      final ql = q.trim().toLowerCase();
      var totalRec = 0.0;
      var dueCnt = 0;
      for (final c in pool) {
        totalRec += c.balanceDue;
        if (c.balanceDue > 0) dueCnt++;
      }
      final filtered = pool.where((c) {
        if (filter == 'DUE' && c.balanceDue <= 0) return false;
        if (filter == 'SETTLED' && c.balanceDue > 0) return false;
        if (ql.isEmpty) return true;
        return c.name.toLowerCase().contains(ql) ||
            c.phone.toLowerCase().contains(ql);
      }).toList();
      return (
        customers: filtered,
        totalReceivable: totalRec,
        dueCount: dueCnt,
        totalCustomers: pool.length,
      );
    }

    try {
      final params = <String, String>{
        if (q.trim().isNotEmpty) 'q': q.trim(),
        if (filter != 'ALL') 'filter': filter,
      };
      final uri = Uri.parse('${session.serverUrl}/api/pos/ledger')
          .replace(queryParameters: params);
      final res = await http
          .get(uri, headers: _authHeaders(session))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _throwError(res, 'Failed to load customers');
      }
      offlineSync.markNetworkState(true);
      final data = _decodeJson(res.body);
      final list =
          (data['customers'] is List ? data['customers'] as List : const [])
              .whereType<Map<String, dynamic>>()
              .map(PosCustomer.fromJson)
              .toList();
      final sum = data['summary'] is Map<String, dynamic>
          ? data['summary'] as Map<String, dynamic>
          : <String, dynamic>{};
      if (q.trim().isEmpty && filter == 'ALL') {
        offlineSync.cacheFetchedCustomers(list, session.store);
      }
      return (
        customers: list,
        totalReceivable: toDouble(sum['totalReceivable']),
        dueCount: toInt(sum['customersWithDue']),
        totalCustomers: toInt(sum['totalCustomers'], list.length),
      );
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        offlineSync.markNetworkState(false);
        return filterOffline();
      }
      rethrow;
    }
  }

  Future<void> createCustomer(
    UserSession session, {
    required String name,
    required String phone,
    double openingDue = 0,
  }) async {
    try {
      final uri = Uri.parse('${session.serverUrl}/api/pos/ledger');
      final res = await http
          .post(
            uri,
            headers: _authHeaders(session),
            body: jsonEncode({
              'name': name.trim(),
              'phone': phone.trim(),
              'openingDue': openingDue,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _throwError(res, 'Failed to add customer');
      }
      offlineSync.markNetworkState(true);
      unawaited(offlineSync.refreshSnapshot());
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        offlineSync.markNetworkState(false);
        await offlineSync.queueOfflineCustomerCreate(
          session: session,
          name: name,
          phone: phone,
          openingDue: openingDue,
        );
        return;
      }
      rethrow;
    }
  }

  Future<({PosCustomer customer, List<LedgerEntryModel> entries})>
  fetchCustomerLedger(UserSession session, String customerId) async {
    try {
      final uri = Uri.parse('${session.serverUrl}/api/pos/ledger/$customerId');
      final res = await http
          .get(uri, headers: _authHeaders(session))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _throwError(res, 'Failed to load ledger');
      }
      offlineSync.markNetworkState(true);
      final data = _decodeJson(res.body);
      final cust = PosCustomer.fromJson(data['customer'] as Map<String, dynamic>);
      final entries =
          (data['entries'] is List ? data['entries'] as List : const [])
              .whereType<Map<String, dynamic>>()
              .map(LedgerEntryModel.fromJson)
              .toList();
      return (customer: cust, entries: entries);
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        offlineSync.markNetworkState(false);
        final cached = offlineSync.snapshot?.customers
            .where((c) => c.id == customerId)
            .toList();
        if (cached != null && cached.isNotEmpty) {
          return (customer: cached.first, entries: const <LedgerEntryModel>[]);
        }
      }
      rethrow;
    }
  }

  Future<void> recordCustomerPayment(
    UserSession session, {
    required String customerId,
    required double amount,
    required String paymentMode,
    String type = 'CREDIT',
    String? note,
  }) async {
    try {
      final uri = Uri.parse('${session.serverUrl}/api/pos/ledger/$customerId');
      final res = await http
          .post(
            uri,
            headers: _authHeaders(session),
            body: jsonEncode({
              'type': type,
              'amount': amount,
              'paymentMode': paymentMode,
              if (note != null && note.isNotEmpty) 'note': note,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _throwError(res, 'Payment recording failed');
      }
      offlineSync.markNetworkState(true);
      unawaited(offlineSync.refreshSnapshot());
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        offlineSync.markNetworkState(false);
        if (type != 'CREDIT') {
          throw PosApiException(
            'Manual debit charges require internet. Collecting customer payments works offline.',
          );
        }
        await offlineSync.queueOfflineLedgerPayment(
          customerId: customerId,
          amount: amount,
          paymentMode: paymentMode,
          note: note,
        );
        return;
      }
      rethrow;
    }
  }

  Future<List<StaffMemberModel>> fetchStaff(UserSession session) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/staff');
    final res = await http
        .get(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode == 404) {
      throw PosApiException(
        'Staff API is not deployed on this server yet. Push latest web code to VPS & rebuild.',
        statusCode: 404,
      );
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to load staff');
    }
    final data = _decodeJson(res.body);
    return (data['staff'] is List ? data['staff'] as List : const [])
        .whereType<Map<String, dynamic>>()
        .map(StaffMemberModel.fromJson)
        .toList();
  }

  Future<StaffMemberModel> createStaff(
    UserSession session,
    Map<String, dynamic> payload,
  ) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/staff');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to add staff');
    }
    final data = _decodeJson(res.body);
    return StaffMemberModel.fromJson(data['staff'] as Map<String, dynamic>);
  }

  Future<StaffMemberModel> updateStaff(
    UserSession session,
    String staffId,
    Map<String, dynamic> payload,
  ) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/staff/$staffId');
    final res = await http
        .patch(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to update staff');
    }
    final data = _decodeJson(res.body);
    return StaffMemberModel.fromJson(data['staff'] as Map<String, dynamic>);
  }

  Future<void> deleteStaff(UserSession session, String staffId) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/staff/$staffId');
    final res = await http
        .delete(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to delete staff');
    }
  }

  Future<StoreProfile> updateStoreSettings(
    UserSession session,
    Map<String, dynamic> payload,
  ) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/store');
    final res = await http
        .patch(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to update store settings');
    }
    final data = _decodeJson(res.body);
    return StoreProfile.fromJson(data['store'] as Map<String, dynamic>);
  }

  Future<({
    List<PosInvoice> matchedInvoices,
    List<ReturnExchangeModel> returns,
  })> lookupForReturn(
    UserSession session, {
    String? invoiceNo,
    String? barcode,
  }) async {
    ({
      List<PosInvoice> matchedInvoices,
      List<ReturnExchangeModel> returns,
    }) searchOffline() {
      final invPool = offlineSync.snapshot?.invoices ?? const <PosInvoice>[];
      final retPool =
          offlineSync.snapshot?.returns ?? const <ReturnExchangeModel>[];
      final q = (invoiceNo ?? '').replaceAll('#', '').trim().toLowerCase();
      final bc = (barcode ?? '').trim().toLowerCase();
      final matches = invPool.where((inv) {
        if (inv.status == 'CANCELLED') return false;
        if (q.isNotEmpty) {
          if (inv.invoiceNo.toLowerCase().contains(q) ||
              inv.customerName.toLowerCase().contains(q) ||
              (inv.customerPhone ?? '').toLowerCase().contains(q)) {
            return true;
          }
        }
        if (bc.isNotEmpty) {
          if (inv.items.any((it) => (it.barcode ?? '').toLowerCase() == bc)) {
            return true;
          }
        }
        return q.isEmpty && bc.isEmpty;
      }).take(15).toList();
      return (matchedInvoices: matches, returns: retPool);
    }

    try {
      final params = <String, String>{
        if (invoiceNo != null && invoiceNo.trim().isNotEmpty)
          'invoiceNo': invoiceNo.trim(),
        if (barcode != null && barcode.trim().isNotEmpty)
          'barcode': barcode.trim(),
      };
      final uri = Uri.parse('${session.serverUrl}/api/pos/returns')
          .replace(queryParameters: params);
      final res = await http
          .get(uri, headers: _authHeaders(session))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _throwError(res, 'Failed to search bills for return');
      }
      offlineSync.markNetworkState(true);
      final data = _decodeJson(res.body);
      final matched = (data['matchedInvoices'] is List
              ? data['matchedInvoices'] as List
              : const [])
          .whereType<Map<String, dynamic>>()
          .map(PosInvoice.fromJson)
          .toList();
      final rets =
          (data['returns'] is List ? data['returns'] as List : const [])
              .whereType<Map<String, dynamic>>()
              .map(ReturnExchangeModel.fromJson)
              .toList();
      if (matched.isEmpty && (invoiceNo != null || barcode != null)) {
        final offlineMatches = searchOffline().matchedInvoices;
        return (matchedInvoices: offlineMatches, returns: rets);
      }
      return (matchedInvoices: matched, returns: rets);
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        offlineSync.markNetworkState(false);
        return searchOffline();
      }
      rethrow;
    }
  }

  Future<ReturnExchangeModel> createReturnExchange(
    UserSession session, {
    required PosInvoice invoice,
    required List<ReturnLineItemModel> returnedItems,
    required List<ReturnLineItemModel> exchangedItems,
    required double returnTotal,
    required double exchangeTotal,
    required String settlementMode,
    String? reason,
  }) async {
    Future<ReturnExchangeModel> saveOffline() async {
      offlineSync.markNetworkState(false);
      return offlineSync.queueOfflineReturnExchange(
        session: session,
        invoice: invoice,
        returnedItems: returnedItems,
        exchangedItems: exchangedItems,
        returnTotal: returnTotal,
        exchangeTotal: exchangeTotal,
        settlementMode: settlementMode,
        reason: reason,
      );
    }

    if (!offlineSync.isOnline) {
      return saveOffline();
    }

    try {
      final uri = Uri.parse('${session.serverUrl}/api/pos/returns');
      final res = await http
          .post(
            uri,
            headers: _authHeaders(session),
            body: jsonEncode({
              'originalInvoiceId': invoice.id,
              'originalInvoiceNo': invoice.invoiceNo,
              'returnedItems': returnedItems
                  .map((r) => {
                        'productId': r.productId,
                        'productName': r.productName,
                        'barcode': r.barcode,
                        'qty': r.qty,
                      })
                  .toList(),
              'exchangedItems': exchangedItems
                  .map((e) => {
                        'productId': e.productId,
                        'qty': e.qty,
                      })
                  .toList(),
              'settlementMode':
                  (exchangeTotal - returnTotal) == 0 ? 'NONE' : settlementMode,
              if (reason != null && reason.isNotEmpty) 'reason': reason,
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        _throwError(res, 'Return/Exchange failed');
      }
      offlineSync.markNetworkState(true);
      final data = _decodeJson(res.body);
      final rec = ReturnExchangeModel.fromJson(
        data['returnRecord'] as Map<String, dynamic>,
      );
      if (data['updatedProducts'] is List) {
        for (final raw in (data['updatedProducts'] as List)) {
          if (raw is Map<String, dynamic>) {
            offlineSync.upsertCachedProduct(PosProduct.fromJson(raw));
          }
        }
      }
      offlineSync.prependCachedReturn(rec);
      unawaited(offlineSync.refreshSnapshot());
      return rec;
    } catch (e) {
      if (OfflineSyncService.isNetworkError(e)) {
        return saveOffline();
      }
      rethrow;
    }
  }

  Future<PosInvoice> convertEstimateToBill(
    UserSession session,
    String estimateId, {
    String paymentMode = 'CASH',
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/invoices/$estimateId');
    final res = await http
        .patch(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({
            'action': 'CONVERT_ESTIMATE',
            'paymentMode': paymentMode,
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to convert estimate');
    }
    final data = _decodeJson(res.body);
    final inv = PosInvoice.fromJson(data['invoice'] as Map<String, dynamic>);
    offlineSync.prependCachedInvoice(inv);
    return inv;
  }

  Future<Map<String, dynamic>> fetchProfile(UserSession session) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/profile');
    final res = await http
        .get(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to load profile');
    }
    final data = _decodeJson(res.body);
    return (data['profile'] is Map<String, dynamic>)
        ? data['profile'] as Map<String, dynamic>
        : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> updateProfile(
    UserSession session, {
    required String name,
    String? phone,
    String? currentPassword,
    String? newPassword,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/profile');
    final res = await http
        .patch(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({
            'name': name.trim(),
            'phone': phone?.trim(),
            if (newPassword != null && newPassword.trim().isNotEmpty) ...{
              'currentPassword': currentPassword ?? '',
              'newPassword': newPassword.trim(),
            },
          }),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to update profile');
    }
    final data = _decodeJson(res.body);
    return (data['profile'] is Map<String, dynamic>)
        ? data['profile'] as Map<String, dynamic>
        : <String, dynamic>{};
  }

  Future<({StoreProfile store, List<BusinessCategoryModel> categories})>
      fetchStoreBranding(UserSession session) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/store');
    final res = await http
        .get(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to load store settings');
    }
    final data = _decodeJson(res.body);
    final store = StoreProfile.fromJson(
      (data['store'] as Map<String, dynamic>?) ?? <String, dynamic>{},
    );
    final cats = (data['businessCategories'] is List
            ? data['businessCategories'] as List
            : const [])
        .whereType<Map<String, dynamic>>()
        .map(BusinessCategoryModel.fromJson)
        .toList();
    return (store: store, categories: cats);
  }

  Future<StoreProfile> updateStoreBranding(
    UserSession session,
    Map<String, dynamic> updates,
  ) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/store');
    final res = await http
        .patch(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode(updates),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to update store branding');
    }
    final data = _decodeJson(res.body);
    final store = StoreProfile.fromJson(
      (data['store'] as Map<String, dynamic>?) ?? <String, dynamic>{},
    );
    await saveSession(session.copyWith(store: store));
    return store;
  }

  Future<StoreAlertsModel> fetchAlerts(UserSession session) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/alerts');
    final res = await http
        .get(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to load inventory alerts');
    }
    return StoreAlertsModel.fromJson(_decodeJson(res.body));
  }

  Future<({List<ExpenseModel> expenses, CashbookSummary cashbook})>
      fetchExpenses(UserSession session) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/expenses');
    final res = await http
        .get(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to load cashbook');
    }
    final data = _decodeJson(res.body);
    final list =
        (data['expenses'] is List ? data['expenses'] as List : const [])
            .whereType<Map<String, dynamic>>()
            .map(ExpenseModel.fromJson)
            .toList();
    final cb = CashbookSummary.fromJson(
      (data['cashbook'] as Map<String, dynamic>?) ?? <String, dynamic>{},
    );
    return (expenses: list, cashbook: cb);
  }

  Future<ExpenseModel> createExpense(
    UserSession session, {
    required String category,
    required String title,
    required double amount,
    required String paymentMode,
    String? note,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/expenses');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({
            'category': category,
            'title': title.trim(),
            'amount': amount,
            'paymentMode': paymentMode,
            if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
          }),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to record expense');
    }
    final data = _decodeJson(res.body);
    return ExpenseModel.fromJson(data['expense'] as Map<String, dynamic>);
  }

  Future<void> deleteExpense(UserSession session, String id) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/expenses?id=$id');
    final res = await http
        .delete(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to delete expense');
    }
  }

  Future<List<PurchaseModel>> fetchPurchases(UserSession session) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/purchases');
    final res = await http
        .get(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to load purchases');
    }
    final data = _decodeJson(res.body);
    return (data['purchases'] is List ? data['purchases'] as List : const [])
        .whereType<Map<String, dynamic>>()
        .map(PurchaseModel.fromJson)
        .toList();
  }

  Future<PurchaseModel> createPurchase(
    UserSession session,
    Map<String, dynamic> payload,
  ) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/purchases');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to save purchase');
    }
    final data = _decodeJson(res.body);
    unawaited(offlineSync.refreshSnapshot());
    return PurchaseModel.fromJson(data['purchase'] as Map<String, dynamic>);
  }

  Future<GstReportModel> fetchGstReport(
    UserSession session, {
    int days = 30,
    String? preset,
    String? from,
    String? to,
  }) async {
    final params = <String, String>{
      'days': '$days',
      if (preset != null && preset.isNotEmpty) 'preset': preset,
      if (from != null && from.isNotEmpty) 'from': from,
      if (to != null && to.isNotEmpty) 'to': to,
    };
    final uri = Uri.parse('${session.serverUrl}/api/pos/reports')
        .replace(queryParameters: params);
    final res = await http
        .get(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to load GST & P&L report');
    }
    return GstReportModel.fromJson(_decodeJson(res.body));
  }

  Future<List<String>> addCustomCategory(
    UserSession session,
    String category,
  ) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/categories');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({'category': category}),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to add custom category');
    }
    final data = _decodeJson(res.body);
    return (data['customCategories'] is List
            ? data['customCategories'] as List
            : const [])
        .map((e) => e.toString())
        .toList();
  }

  Future<List<PosCustomer>> fetchParties(
    UserSession session, {
    String type = 'ALL',
    String q = '',
  }) async {
    final params = <String, String>{
      if (type != 'ALL') 'type': type,
      if (q.trim().isNotEmpty) 'q': q.trim(),
    };
    final uri = Uri.parse('${session.serverUrl}/api/pos/parties')
        .replace(queryParameters: params);
    final res = await http
        .get(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to load parties');
    }
    final data = _decodeJson(res.body);
    return (data['parties'] is List ? data['parties'] as List : const [])
        .whereType<Map<String, dynamic>>()
        .map(PosCustomer.fromJson)
        .toList();
  }

  Future<PosCustomer> saveParty(
    UserSession session,
    Map<String, dynamic> payload,
  ) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/parties');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to save party');
    }
    final data = _decodeJson(res.body);
    return PosCustomer.fromJson(data['party'] as Map<String, dynamic>);
  }

  // =========================================================================
  // Petpooja Operations APIs: Tables, KOT/KDS, CRM/Coupons & Shift Close
  // =========================================================================

  Future<({List<DiningTableModel> tables, List<TableBillModel> tableBills})>
      fetchTablesOverview(UserSession session) async {
    final tablesUri = Uri.parse('${session.serverUrl}/api/pos/tables');
    final kotsUri = Uri.parse('${session.serverUrl}/api/pos/kots');

    final responses = await Future.wait([
      http.get(tablesUri, headers: _authHeaders(session)).timeout(const Duration(seconds: 12)),
      http.get(kotsUri, headers: _authHeaders(session)).timeout(const Duration(seconds: 12)),
    ]);

    final tablesRes = responses[0];
    if (tablesRes.statusCode < 200 || tablesRes.statusCode >= 300) {
      _throwError(tablesRes, 'Failed to load tables');
    }
    final data = _decodeJson(tablesRes.body);
    final rawTables = (data['tables'] is List ? data['tables'] as List : const [])
        .whereType<Map<String, dynamic>>()
        .map(DiningTableModel.fromJson)
        .toList();

    List<TableBillModel> tableBills =
        (data['tableBills'] is List ? data['tableBills'] as List : const [])
            .whereType<Map<String, dynamic>>()
            .map(TableBillModel.fromJson)
            .toList();

    // Fallback for older servers that don't yet return tableBills on /api/pos/tables
    if (tableBills.isEmpty && data['tableBills'] == null) {
      try {
        final invs = await fetchInvoices(session);
        tableBills = invs
            .where((inv) =>
                inv.status != 'CANCELLED' &&
                ((inv.tableName ?? '').isNotEmpty || (inv.kotNo ?? '').isNotEmpty))
            .take(50)
            .map((inv) => TableBillModel(
                  id: inv.id,
                  invoiceNo: inv.invoiceNo,
                  customerName: inv.customerName,
                  customerPhone: inv.customerPhone,
                  tableName: inv.tableName,
                  kotNo: inv.kotNo,
                  grandTotal: inv.grandTotal,
                  paymentMode: inv.paymentMode,
                  createdAt: inv.createdAt,
                  itemSummary: inv.items
                      .map((it) => '${formatQtyClean(it.qty)}× ${it.productName}')
                      .join(', '),
                ))
            .toList();
      } catch (_) {
        // Keep empty if offline/unavailable
      }
    }

    final paidKotNos = <String>{
      for (final b in tableBills)
        if ((b.kotNo ?? '').trim().isNotEmpty) b.kotNo!.trim().toLowerCase(),
    };

    final kotsRes = responses[1];
    final openKotsFromEndpoint = <KitchenOrderModel>[];
    if (kotsRes.statusCode >= 200 && kotsRes.statusCode < 300) {
      final kd = _decodeJson(kotsRes.body);
      final rawOrders = (kd['orders'] is List ? kd['orders'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map(KitchenOrderModel.fromJson);
      for (final k in rawOrders) {
        final isUnbilled = k.invoiceId == null || k.invoiceId!.trim().isEmpty;
        final notPaidByNo = !paidKotNos.contains(k.kotNo.trim().toLowerCase());
        if (k.status != 'CANCELLED' && isUnbilled && notPaidByNo) {
          openKotsFromEndpoint.add(k);
        }
      }
    }

    // Merge all unbilled KOTs per table so multi-guest same-table orders never disappear
    final mergedTables = rawTables.map((t) {
      final byId = <String, KitchenOrderModel>{};
      for (final k in t.runningOrders) {
        final isUnbilled = k.invoiceId == null || k.invoiceId!.trim().isEmpty;
        if (k.status != 'CANCELLED' && isUnbilled && !paidKotNos.contains(k.kotNo.trim().toLowerCase())) {
          byId[k.id] = k;
        }
      }
      final tLower = t.tableName.trim().toLowerCase();
      for (final k in openKotsFromEndpoint) {
        final matchesTable =
            (k.tableId != null && k.tableId == t.id) ||
            (k.tableName != null && k.tableName!.trim().toLowerCase() == tLower) ||
            (t.currentKotId != null && t.currentKotId == k.id);
        if (matchesTable) {
          byId[k.id] = k;
        }
      }
      final mergedList = byId.values.toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

      return DiningTableModel(
        id: t.id,
        areaName: t.areaName,
        tableName: t.tableName,
        capacity: t.capacity,
        status: mergedList.isNotEmpty ? 'OCCUPIED' : 'VACANT',
        guestCount: t.guestCount,
        currentKotId: mergedList.isNotEmpty ? mergedList.first.id : null,
        activeKot: mergedList.isNotEmpty ? mergedList.first : null,
        activeKots: mergedList,
      );
    }).toList();

    return (tables: mergedTables, tableBills: tableBills);
  }

  Future<List<DiningTableModel>> fetchTables(UserSession session) async {
    final res = await fetchTablesOverview(session);
    return res.tables;
  }

  Future<void> createTable(
    UserSession session, {
    required String areaName,
    required String tableName,
    int capacity = 4,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/tables');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({
            'action': 'CREATE',
            'areaName': areaName,
            'tableName': tableName,
            'capacity': capacity,
          }),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to create table');
    }
  }

  Future<void> transferTable(
    UserSession session, {
    required String fromTableId,
    required String toTableId,
    String? kotId,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/tables');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({
            'action': 'TRANSFER_TABLE',
            'fromTableId': fromTableId,
            'toTableId': toTableId,
            if (kotId != null && kotId.isNotEmpty) 'kotId': kotId,
          }),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to transfer table');
    }
  }

  Future<KitchenOrderModel> appendKotItems(
    UserSession session, {
    required String kotId,
    required List<Map<String, dynamic>> appendItems,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/kots');
    final res = await http
        .patch(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({
            'id': kotId,
            'appendItems': appendItems,
          }),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to add items to seat KOT');
    }
    final data = _decodeJson(res.body);
    return KitchenOrderModel.fromJson(data['order'] as Map<String, dynamic>);
  }

  Future<List<KitchenOrderModel>> fetchKots(
    UserSession session, {
    String status = 'ALL',
    String channel = 'ALL',
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/kots').replace(
      queryParameters: {
        if (status != 'ALL') 'status': status,
        if (channel != 'ALL') 'channel': channel,
      },
    );
    final res = await http
        .get(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to load kitchen orders');
    }
    final data = _decodeJson(res.body);
    return (data['orders'] is List ? data['orders'] as List : const [])
        .whereType<Map<String, dynamic>>()
        .map(KitchenOrderModel.fromJson)
        .toList();
  }

  Future<KitchenOrderModel> fireKot(
    UserSession session,
    Map<String, dynamic> payload,
  ) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/kots');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to fire KOT');
    }
    final data = _decodeJson(res.body);
    final raw = data['order'] ?? data['kot'] ?? data;
    if (raw is! Map) {
      throw PosApiException('Kitchen order response was incomplete.');
    }
    return KitchenOrderModel.fromJson(Map<String, dynamic>.from(raw));
  }

  Future<
    ({
      String storeName,
      String fixedMenuUrl,
      List<String> todayMenuIds,
      String todayMenuMode,
      String todayMenuNote,
      List<PosProduct> products,
    })
  > fetchTodayMenu(UserSession session) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/today-menu');
    final res = await http
        .get(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, "Failed to load Today's Menu");
    }
    final data = _decodeJson(res.body);
    final storeMap = data['store'] is Map<String, dynamic>
        ? data['store'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return (
      storeName: (storeMap['name'] ?? session.store?.name ?? 'Restaurant').toString(),
      fixedMenuUrl: (data['fixedMenuUrl'] ?? '').toString(),
      todayMenuIds: (data['todayMenuIds'] is List
              ? data['todayMenuIds'] as List
              : const [])
          .map((e) => e.toString())
          .toList(),
      todayMenuMode: (data['todayMenuMode'] ?? 'SELECTED').toString(),
      todayMenuNote: (data['todayMenuNote'] ?? '').toString(),
      products: (data['products'] is List ? data['products'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map(PosProduct.fromJson)
          .toList(),
    );
  }

  Future<void> saveTodayMenu(
    UserSession session, {
    required List<String> todayMenuIds,
    required String todayMenuMode,
    required String todayMenuNote,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/today-menu');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({
            'todayMenuIds': todayMenuIds,
            'todayMenuMode': todayMenuMode,
            'todayMenuNote': todayMenuNote,
          }),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, "Failed to save Today's Menu");
    }
  }

  Future<void> updateTable(
    UserSession session, {
    required String tableId,
    required String tableName,
    required String areaName,
    required int capacity,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/tables');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({
            'action': 'UPDATE_TABLE',
            'tableId': tableId,
            'tableName': tableName,
            'areaName': areaName,
            'capacity': capacity,
          }),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to update table');
    }
  }

  Future<void> deleteTable(UserSession session, String tableId) async {
    final uri = Uri.parse(
      '${session.serverUrl}/api/pos/tables?id=${Uri.encodeQueryComponent(tableId)}',
    );
    final res = await http
        .delete(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to delete table');
    }
  }

  Future<void> deleteKot(UserSession session, String kotId) async {
    final uri = Uri.parse(
      '${session.serverUrl}/api/pos/kots?id=${Uri.encodeQueryComponent(kotId)}',
    );
    final res = await http
        .delete(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to delete order');
    }
  }

  Future<KitchenOrderModel> updateKotStatus(
    UserSession session, {
    required String id,
    required String status,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/kots');
    final res = await http
        .patch(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({'id': id, 'status': status}),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to update KOT status');
    }
    final data = _decodeJson(res.body);
    return KitchenOrderModel.fromJson(data['order'] as Map<String, dynamic>);
  }

  Future<({List<Map<String, dynamic>> customers, List<CouponModel> coupons})>
      fetchCrm(UserSession session) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/crm');
    final res = await http
        .get(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to load CRM & coupons');
    }
    final data = _decodeJson(res.body);
    final custs = (data['customers'] is List ? data['customers'] as List : const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final coupons = (data['coupons'] is List ? data['coupons'] as List : const [])
        .whereType<Map<String, dynamic>>()
        .map(CouponModel.fromJson)
        .toList();
    return (customers: custs, coupons: coupons);
  }

  Future<double> validateCoupon(
    UserSession session, {
    required String code,
    required double subtotal,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/crm');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({
            'action': 'VALIDATE_COUPON',
            'code': code.trim().toUpperCase(),
            'orderTotal': subtotal,
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Invalid coupon code');
    }
    final data = _decodeJson(res.body);
    return toDouble(data['discountAmount']);
  }

  Future<CouponModel> createCoupon(
    UserSession session, {
    required String code,
    required String discountType,
    required double discountValue,
    double minOrderAmount = 0,
    double maxDiscount = 0,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/crm');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({
            'action': 'CREATE_COUPON',
            'code': code.trim().toUpperCase(),
            'discountType': discountType,
            'discountValue': discountValue,
            'minOrderAmount': minOrderAmount,
            'maxDiscount': maxDiscount,
          }),
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to create coupon');
    }
    final data = _decodeJson(res.body);
    return CouponModel.fromJson(data['coupon'] as Map<String, dynamic>);
  }

  Future<
      ({
        ShiftRegisterModel? openShift,
        LiveShiftStats? liveStats,
        List<ShiftRegisterModel> history,
      })> fetchShift(UserSession session) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/shift');
    final res = await http
        .get(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to load shift register');
    }
    final data = _decodeJson(res.body);
    final openShift = data['openShift'] is Map<String, dynamic>
        ? ShiftRegisterModel.fromJson(data['openShift'] as Map<String, dynamic>)
        : null;
    final liveStats = data['liveStats'] is Map<String, dynamic>
        ? LiveShiftStats.fromJson(data['liveStats'] as Map<String, dynamic>)
        : null;
    final history = (data['history'] is List ? data['history'] as List : const [])
        .whereType<Map<String, dynamic>>()
        .map(ShiftRegisterModel.fromJson)
        .toList();
    return (openShift: openShift, liveStats: liveStats, history: history);
  }

  Future<ShiftRegisterModel> openShift(
    UserSession session, {
    required double openingCash,
    String? notes,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/shift');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({
            'action': 'OPEN',
            'openingCash': openingCash,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          }),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to open shift');
    }
    final data = _decodeJson(res.body);
    return ShiftRegisterModel.fromJson(data['shift'] as Map<String, dynamic>);
  }

  Future<ShiftRegisterModel> closeShift(
    UserSession session, {
    required double actualCash,
    String? notes,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/shift');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({
            'action': 'CLOSE',
            'actualCash': actualCash,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
          }),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to close shift');
    }
    final data = _decodeJson(res.body);
    return ShiftRegisterModel.fromJson(data['shift'] as Map<String, dynamic>);
  }

  Future<StoreRemindersPayload> fetchReminders(UserSession session) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/reminders');
    final res = await http
        .get(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to load reminders');
    }
    return StoreRemindersPayload.fromJson(_decodeJson(res.body));
  }

  Future<StoreReminderModel> createReminder(
    UserSession session, {
    required String title,
    required String message,
    String type = 'CUSTOM',
    String? targetName,
    String? targetPhone,
    String? dueAt,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/reminders');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({
            'title': title,
            'message': message,
            'type': type,
            if (targetName != null && targetName.isNotEmpty) 'targetName': targetName,
            if (targetPhone != null && targetPhone.isNotEmpty) 'targetPhone': targetPhone,
            if (dueAt != null && dueAt.isNotEmpty) 'dueAt': dueAt,
          }),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to save reminder');
    }
    final data = _decodeJson(res.body);
    return StoreReminderModel.fromJson(data['reminder'] as Map<String, dynamic>);
  }

  Future<StoreReminderModel> updateReminderStatus(
    UserSession session, {
    required String id,
    required String status,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/reminders');
    final res = await http
        .patch(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({'id': id, 'status': status}),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to update reminder');
    }
    final data = _decodeJson(res.body);
    return StoreReminderModel.fromJson(data['reminder'] as Map<String, dynamic>);
  }

  Future<void> deleteReminder(UserSession session, String id) async {
    final uri = Uri.parse(
      '${session.serverUrl}/api/pos/reminders?id=${Uri.encodeQueryComponent(id)}',
    );
    final res = await http
        .delete(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to delete reminder');
    }
  }

  Future<Map<String, dynamic>> fetchMessagingConfig(UserSession session) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/messaging-config');
    final res = await http
        .get(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to load messaging config');
    }
    final data = _decodeJson(res.body);
    return Map<String, dynamic>.from(
      (data['config'] is Map ? data['config'] as Map : {}),
    );
  }

  Future<Map<String, dynamic>> saveMessagingConfig(
    UserSession session,
    Map<String, dynamic> payload,
  ) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/messaging-config');
    final res = await http
        .patch(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to save messaging config');
    }
    final data = _decodeJson(res.body);
    return Map<String, dynamic>.from(
      (data['config'] is Map ? data['config'] as Map : {}),
    );
  }

  Future<Map<String, dynamic>> sendTestMessage(
    UserSession session, {
    required String channel,
    required String phone,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/messages/send');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({
            'channel': channel,
            'purpose': 'TEST',
            'phone': phone.trim(),
          }),
        )
        .timeout(const Duration(seconds: 15));
    final data = _decodeJson(res.body);
    if (res.statusCode < 200 || res.statusCode >= 300 || data['ok'] != true) {
      throw PosApiException(
        (data['error'] ?? 'Failed to send $channel test').toString(),
        statusCode: res.statusCode,
      );
    }
    return data;
  }

  Future<List<Map<String, dynamic>>> fetchMessageLogs(UserSession session) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/messages');
    final res = await http
        .get(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to load message logs');
    }
    final data = _decodeJson(res.body);
    final raw = data['logs'] as List? ?? [];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<({List<Map<String, dynamic>> recipes, List<Map<String, dynamic>> products})>
      fetchRecipes(UserSession session) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/recipes');
    final res = await http
        .get(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to load recipes');
    }
    final data = _decodeJson(res.body);
    return (
      recipes: (data['recipes'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
      products: (data['products'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
    );
  }

  Future<void> saveRecipe(
    UserSession session, {
    required String finishedProductId,
    required String rawProductId,
    required double rawQtyPerUnit,
    required String unit,
  }) async {
    final uri = Uri.parse('${session.serverUrl}/api/pos/recipes');
    final res = await http
        .post(
          uri,
          headers: _authHeaders(session),
          body: jsonEncode({
            'finishedProductId': finishedProductId,
            'rawProductId': rawProductId,
            'rawQtyPerUnit': rawQtyPerUnit,
            'unit': unit,
          }),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to save recipe');
    }
  }

  Future<void> deleteRecipe(UserSession session, String id) async {
    final uri = Uri.parse(
      '${session.serverUrl}/api/pos/recipes?id=${Uri.encodeQueryComponent(id)}',
    );
    final res = await http
        .delete(uri, headers: _authHeaders(session))
        .timeout(const Duration(seconds: 12));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      _throwError(res, 'Failed to delete recipe');
    }
  }
}
