import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/pos_models.dart';
import 'local_sqlite_db.dart';

enum OfflineSyncScheduleMode { interval, dailyTime, manual }

class SyncScheduleConfig {
  const SyncScheduleConfig({
    required this.mode,
    required this.intervalMinutes,
    required this.dailyTime,
    required this.syncOnReconnect,
    this.lastSyncedAt,
    this.lastAutoRunDate,
    this.lastError,
  });

  final OfflineSyncScheduleMode mode;
  final int intervalMinutes;
  final String dailyTime; // HH:mm 24h
  final bool syncOnReconnect;
  final String? lastSyncedAt;
  final String? lastAutoRunDate; // YYYY-MM-DD
  final String? lastError;

  static const defaults = SyncScheduleConfig(
    mode: OfflineSyncScheduleMode.interval,
    intervalMinutes: 15,
    dailyTime: '22:00',
    syncOnReconnect: true,
  );

  SyncScheduleConfig copyWith({
    OfflineSyncScheduleMode? mode,
    int? intervalMinutes,
    String? dailyTime,
    bool? syncOnReconnect,
    String? lastSyncedAt,
    String? lastAutoRunDate,
    String? lastError,
    bool clearError = false,
  }) {
    return SyncScheduleConfig(
      mode: mode ?? this.mode,
      intervalMinutes: intervalMinutes ?? this.intervalMinutes,
      dailyTime: dailyTime ?? this.dailyTime,
      syncOnReconnect: syncOnReconnect ?? this.syncOnReconnect,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      lastAutoRunDate: lastAutoRunDate ?? this.lastAutoRunDate,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }

  Map<String, dynamic> toJson() => {
        'mode': mode == OfflineSyncScheduleMode.dailyTime
            ? 'DAILY_TIME'
            : mode == OfflineSyncScheduleMode.manual
                ? 'MANUAL'
                : 'INTERVAL',
        'intervalMinutes': intervalMinutes,
        'dailyTime': dailyTime,
        'syncOnReconnect': syncOnReconnect,
        'lastSyncedAt': lastSyncedAt,
        'lastAutoRunDate': lastAutoRunDate,
        'lastError': lastError,
      };

  factory SyncScheduleConfig.fromJson(Map<String, dynamic> json) {
    final modeRaw = (json['mode'] ?? 'INTERVAL').toString().toUpperCase();
    final mode = modeRaw == 'DAILY_TIME'
        ? OfflineSyncScheduleMode.dailyTime
        : modeRaw == 'MANUAL'
            ? OfflineSyncScheduleMode.manual
            : OfflineSyncScheduleMode.interval;
    final rawMins = toInt(json['intervalMinutes'], 15).clamp(5, 240);
    return SyncScheduleConfig(
      mode: mode,
      intervalMinutes: rawMins,
      dailyTime: (json['dailyTime'] ?? '22:00').toString(),
      syncOnReconnect: json['syncOnReconnect'] != false,
      lastSyncedAt: json['lastSyncedAt']?.toString(),
      lastAutoRunDate: json['lastAutoRunDate']?.toString(),
      lastError: json['lastError']?.toString(),
    );
  }
}

class QueuedOfflineOp {
  QueuedOfflineOp({
    required this.clientOpId,
    required this.type,
    required this.label,
    required this.createdAt,
    required this.payload,
  });

  final String clientOpId;
  final String type;
  final String label;
  final String createdAt;
  final Map<String, dynamic> payload;

  Map<String, dynamic> toJson() => {
        'clientOpId': clientOpId,
        'type': type,
        'label': label,
        'createdAt': createdAt,
        'payload': payload,
      };

  factory QueuedOfflineOp.fromJson(Map<String, dynamic> json) {
    return QueuedOfflineOp(
      clientOpId: (json['clientOpId'] ?? '').toString(),
      type: (json['type'] ?? '').toString(),
      label: (json['label'] ?? 'Offline Entry').toString(),
      createdAt: (json['createdAt'] ?? DateTime.now().toIso8601String())
          .toString(),
      payload: json['payload'] is Map<String, dynamic>
          ? Map<String, dynamic>.from(json['payload'] as Map<String, dynamic>)
          : <String, dynamic>{},
    );
  }
}

class OfflineSnapshot {
  OfflineSnapshot({
    this.store,
    required this.products,
    required this.customers,
    required this.invoices,
    this.returns = const [],
    required this.cachedAt,
  });

  final StoreProfile? store;
  final List<PosProduct> products;
  final List<PosCustomer> customers;
  final List<PosInvoice> invoices;
  final List<ReturnExchangeModel> returns;
  final String cachedAt;

  OfflineSnapshot copyWith({
    StoreProfile? store,
    List<PosProduct>? products,
    List<PosCustomer>? customers,
    List<PosInvoice>? invoices,
    List<ReturnExchangeModel>? returns,
    String? cachedAt,
  }) {
    return OfflineSnapshot(
      store: store ?? this.store,
      products: products ?? this.products,
      customers: customers ?? this.customers,
      invoices: invoices ?? this.invoices,
      returns: returns ?? this.returns,
      cachedAt: cachedAt ?? this.cachedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        if (store != null) 'store': store!.toJson(),
        'products': products.map((p) => p.toJson()).toList(),
        'customers': customers.map((c) => c.toJson()).toList(),
        'invoices': invoices.map((i) => i.toJson()).toList(),
        'returns': returns.map((r) => r.toJson()).toList(),
        'cachedAt': cachedAt,
      };

  factory OfflineSnapshot.fromJson(Map<String, dynamic> json) {
    final rawProducts =
        json['products'] is List ? json['products'] as List : const [];
    final rawCustomers =
        json['customers'] is List ? json['customers'] as List : const [];
    final rawInvoices =
        json['invoices'] is List ? json['invoices'] as List : const [];
    final rawReturns =
        json['returns'] is List ? json['returns'] as List : const [];
    return OfflineSnapshot(
      store: json['store'] is Map<String, dynamic>
          ? StoreProfile.fromJson(json['store'] as Map<String, dynamic>)
          : null,
      products: rawProducts
          .whereType<Map<String, dynamic>>()
          .map(PosProduct.fromJson)
          .toList(),
      customers: rawCustomers
          .whereType<Map<String, dynamic>>()
          .map(PosCustomer.fromJson)
          .toList(),
      invoices: rawInvoices
          .whereType<Map<String, dynamic>>()
          .map(PosInvoice.fromJson)
          .toList(),
      returns: rawReturns
          .whereType<Map<String, dynamic>>()
          .map(ReturnExchangeModel.fromJson)
          .toList(),
      cachedAt: (json['cachedAt'] ?? DateTime.now().toIso8601String())
          .toString(),
    );
  }
}

class OfflineSyncService extends ChangeNotifier {
  UserSession? _session;
  Map<String, String> Function()? _headersProvider;

  bool isOnline = true;
  bool isSyncing = false;
  bool sqliteActive = false;
  OfflineSnapshot? snapshot;
  DashboardSummary? lastServerSummary;
  String? lastServerSummaryStoreId;
  int summaryRevision = 0;
  List<QueuedOfflineOp> queue = [];
  SyncScheduleConfig schedule = SyncScheduleConfig.defaults;

  Timer? _cronTimer;
  String? _loadedStoreId;

  String get _storeKey =>
      _session?.storeId ?? _session?.store?.id ?? _session?.userId ?? 'default';

  static String generateClientOpId([String prefix = 'mob']) {
    final rand = math.Random().nextInt(900000) + 100000;
    return '${prefix}_${DateTime.now().millisecondsSinceEpoch}_$rand';
  }

  static bool isNetworkError(Object error) {
    if (error is SocketException ||
        error is TimeoutException ||
        error is http.ClientException ||
        error is HttpException ||
        error is HandshakeException) {
      return true;
    }
    final s = error.toString().toLowerCase();
    return s.contains('socketexception') ||
        s.contains('timeoutexception') ||
        s.contains('clientexception') ||
        s.contains('handshakeexception') ||
        s.contains('failed host lookup') ||
        s.contains('connection refused') ||
        s.contains('connection reset') ||
        s.contains('broken pipe') ||
        s.contains('network is unreachable') ||
        s.contains('cannot reach pos server');
  }

  static String _credDigest(String serverUrl, String email, String password) {
    final normalized =
        '${serverUrl.trim().toLowerCase()}::${email.trim().toLowerCase()}::$password::vb_offline_salt';
    final bytes = utf8.encode(normalized);
    var h1 = 0x811c9dc5;
    var h2 = 0x9e3779b9;
    for (final b in bytes) {
      h1 ^= b;
      h1 = (h1 * 0x01000193) & 0xffffffff;
      h2 = ((h2 << 5) - h2 + b) & 0xffffffff;
    }
    return '${h1.toRadixString(16)}_${h2.toRadixString(16)}_${bytes.length}';
  }

  Future<void> saveOfflineLogin({
    required String serverUrl,
    required String email,
    required String password,
    required UserSession session,
  }) async {
    final key =
        '${serverUrl.trim().toLowerCase()}_${email.trim().toLowerCase()}';
    await LocalSqliteDb.instance.saveOfflineLogin(
      credKey: key,
      digest: _credDigest(serverUrl, email, password),
      session: session,
    );
  }

  Future<UserSession?> tryOfflineLogin({
    required String serverUrl,
    required String email,
    required String password,
  }) async {
    final key =
        '${serverUrl.trim().toLowerCase()}_${email.trim().toLowerCase()}';
    final sess = await LocalSqliteDb.instance.tryOfflineLogin(
      credKey: key,
      expectedDigest: _credDigest(serverUrl, email, password),
    );
    if (sess != null) {
      isOnline = false;
      notifyListeners();
    }
    return sess;
  }

  static bool shouldRunCronNow(
    SyncScheduleConfig cfg,
    int pendingCount,
    DateTime now,
  ) {
    if (pendingCount <= 0) return false;
    if (cfg.mode == OfflineSyncScheduleMode.manual) return false;

    if (cfg.mode == OfflineSyncScheduleMode.dailyTime) {
      final todayKey =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      if (cfg.lastAutoRunDate == todayKey) return false;
      final parts = cfg.dailyTime.split(':');
      final targetH = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 22 : 22;
      final targetM = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
      final nowMins = now.hour * 60 + now.minute;
      final targetMins = targetH * 60 + targetM;
      return nowMins >= targetMins;
    }

    // INTERVAL mode
    if (cfg.lastSyncedAt == null) return true;
    final last = DateTime.tryParse(cfg.lastSyncedAt!);
    if (last == null) return true;
    final elapsedMins = now.difference(last).inMinutes;
    return elapsedMins >= cfg.intervalMinutes;
  }

  Future<void> bindSession(
    UserSession session,
    Map<String, String> Function() headersProvider,
  ) async {
    _session = session;
    _headersProvider = headersProvider;
    final sid = _storeKey;
    if (_loadedStoreId != sid) {
      _loadedStoreId = sid;
      await _loadLocalState(sid);
    }
    snapshot ??= OfflineSnapshot(
      store: session.store,
      products: const [],
      customers: const [],
      invoices: const [],
      cachedAt: DateTime.now().toIso8601String(),
    );
    _startCronLoop();
    // Warm cache silently in background
    unawaited(refreshSnapshot());
  }

  void cacheFetchedProducts(List<PosProduct> list, StoreProfile? store) {
    final base = snapshot ??
        OfflineSnapshot(
          store: store,
          products: const [],
          customers: const [],
          invoices: const [],
          cachedAt: DateTime.now().toIso8601String(),
        );
    final offlineItems =
        base.products.where((p) => p.id.startsWith('offline_prod_')).toList();
    snapshot = base.copyWith(
      store: store ?? base.store,
      products: [...offlineItems, ...list],
      cachedAt: DateTime.now().toIso8601String(),
    );
    unawaited(_persistSnapshot());
  }

  void cacheFetchedInvoices(List<PosInvoice> list, StoreProfile? store) {
    final base = snapshot ??
        OfflineSnapshot(
          store: store,
          products: const [],
          customers: const [],
          invoices: const [],
          cachedAt: DateTime.now().toIso8601String(),
        );
    final offlineInvs =
        base.invoices.where((i) => i.id.startsWith('offline_inv_')).toList();
    snapshot = base.copyWith(
      store: store ?? base.store,
      invoices: [...offlineInvs, ...list],
      cachedAt: DateTime.now().toIso8601String(),
    );
    unawaited(_persistSnapshot());
  }

  void cacheFetchedCustomers(List<PosCustomer> list, StoreProfile? store) {
    final base = snapshot ??
        OfflineSnapshot(
          store: store,
          products: const [],
          customers: const [],
          invoices: const [],
          cachedAt: DateTime.now().toIso8601String(),
        );
    final offlineCusts =
        base.customers.where((c) => c.id.startsWith('offline_cust_')).toList();
    snapshot = base.copyWith(
      store: store ?? base.store,
      customers: [...offlineCusts, ...list],
      cachedAt: DateTime.now().toIso8601String(),
    );
    unawaited(_persistSnapshot());
  }

  void unbindSession() {
    _cronTimer?.cancel();
    _cronTimer = null;
    _session = null;
    _headersProvider = null;
    _loadedStoreId = null;
    snapshot = null;
    queue = [];
    notifyListeners();
  }

  Future<void> _loadLocalState(String storeId) async {
    sqliteActive = await LocalSqliteDb.instance.isSqliteActive;
    final loadedSnap = await LocalSqliteDb.instance.loadSnapshot(storeId);
    if (loadedSnap != null) snapshot = loadedSnap;
    queue = await LocalSqliteDb.instance.loadQueue(storeId);
    schedule = await LocalSqliteDb.instance.loadSchedule(storeId);
    notifyListeners();
  }

  Future<void> _persistSnapshot() async {
    if (snapshot == null) return;
    await LocalSqliteDb.instance.saveSnapshot(_storeKey, snapshot!);
  }

  Future<void> _persistQueue() async {
    await LocalSqliteDb.instance.saveQueue(_storeKey, queue);
  }

  Future<void> _persistSchedule() async {
    await LocalSqliteDb.instance.saveSchedule(_storeKey, schedule);
  }

  void _startCronLoop() {
    _cronTimer?.cancel();
    _cronTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (isSyncing || _session == null) return;
      final now = DateTime.now();
      if (shouldRunCronNow(schedule, queue.length, now)) {
        unawaited(syncNow(isAuto: true));
      }
    });
  }

  Future<void> updateSchedule(SyncScheduleConfig next) async {
    schedule = next;
    await _persistSchedule();
    notifyListeners();
  }

  Future<void> removeQueuedOp(String clientOpId) async {
    queue = queue.where((o) => o.clientOpId != clientOpId).toList();
    await _persistQueue();
    notifyListeners();
  }

  void markNetworkState(bool online) {
    if (isOnline == online) return;
    final reconnected = !isOnline && online;
    isOnline = online;
    notifyListeners();
    if (reconnected && schedule.syncOnReconnect && queue.isNotEmpty) {
      unawaited(syncNow(isAuto: true));
    }
  }

  Future<bool> refreshSnapshot() async {
    final session = _session;
    final getHeaders = _headersProvider;
    if (session == null || getHeaders == null) return false;
    try {
      final uri = Uri.parse('${session.serverUrl}/api/pos/sync');
      final res = await http
          .get(uri, headers: getHeaders())
          .timeout(const Duration(seconds: 20));
      if (res.statusCode < 200 || res.statusCode >= 300) return false;
      final data = jsonDecode(res.body);
      if (data is! Map<String, dynamic> || data['ok'] != true) return false;
      _applyServerSnapshotPayload(data);
      markNetworkState(true);
      await _persistSnapshot();
      notifyListeners();
      return true;
    } catch (e) {
      if (isNetworkError(e)) markNetworkState(false);
      return false;
    }
  }

  void _applyServerSnapshotPayload(Map<String, dynamic> data) {
    final parsed = OfflineSnapshot(
      store: data['store'] is Map<String, dynamic>
          ? StoreProfile.fromJson(data['store'] as Map<String, dynamic>)
          : snapshot?.store,
      products: (data['products'] is List ? data['products'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map(PosProduct.fromJson)
          .toList(),
      customers:
          (data['customers'] is List ? data['customers'] as List : const [])
              .whereType<Map<String, dynamic>>()
              .map(PosCustomer.fromJson)
              .toList(),
      invoices: (data['invoices'] is List ? data['invoices'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map(PosInvoice.fromJson)
          .toList(),
      returns: (data['returns'] is List ? data['returns'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map(ReturnExchangeModel.fromJson)
          .toList(),
      cachedAt: DateTime.now().toIso8601String(),
    );

    // Keep any un-synced local offline items alongside server data
    if (queue.isNotEmpty && snapshot != null) {
      final offlineInvoices = snapshot!.invoices
          .where((i) => i.id.startsWith('offline_inv_'))
          .toList();
      final offlineProducts = snapshot!.products
          .where((p) => p.id.startsWith('offline_prod_'))
          .toList();
      final offlineCustomers = snapshot!.customers
          .where((c) => c.id.startsWith('offline_cust_'))
          .toList();
      final offlineReturns = snapshot!.returns
          .where((r) => r.id.startsWith('offline_ret_'))
          .toList();

      snapshot = parsed.copyWith(
        invoices: [...offlineInvoices, ...parsed.invoices],
        products: [...offlineProducts, ...parsed.products],
        customers: [...offlineCustomers, ...parsed.customers],
        returns: [...offlineReturns, ...parsed.returns],
      );
    } else {
      snapshot = parsed;
    }
  }

  Future<({int synced, int failed, String? error})> syncNow({
    bool isAuto = false,
  }) async {
    final session = _session;
    final getHeaders = _headersProvider;
    if (session == null || getHeaders == null) {
      return (synced: 0, failed: 0, error: 'Not signed in');
    }
    if (isSyncing) {
      return (synced: 0, failed: 0, error: null);
    }

    if (queue.isEmpty) {
      if (!isAuto) {
        final ok = await refreshSnapshot();
        if (!ok) {
          return (synced: 0, failed: 0, error: 'Offline: Cannot reach server');
        }
        final nowIso = DateTime.now().toIso8601String();
        schedule = schedule.copyWith(lastSyncedAt: nowIso, clearError: true);
        await _persistSchedule();
        notifyListeners();
      }
      return (synced: 0, failed: 0, error: null);
    }

    isSyncing = true;
    notifyListeners();
    try {
      final uri = Uri.parse('${session.serverUrl}/api/pos/sync');
      final res = await http
          .post(
            uri,
            headers: getHeaders(),
            body: jsonEncode({
              'operations': queue.map((o) => o.toJson()).toList(),
            }),
          )
          .timeout(const Duration(seconds: 25));

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode < 200 || res.statusCode >= 300 || data['ok'] != true) {
        final msg = (data['error'] ?? 'Sync failed (${res.statusCode})').toString();
        schedule = schedule.copyWith(lastError: msg);
        await _persistSchedule();
        return (synced: 0, failed: queue.length, error: msg);
      }

      markNetworkState(true);
      final syncedSet = <String>{
        ...(data['syncedIds'] is List
            ? (data['syncedIds'] as List).map((e) => e.toString())
            : const <String>[]),
        ...(data['skippedDuplicates'] is List
            ? (data['skippedDuplicates'] as List).map((e) => e.toString())
            : const <String>[]),
      };
      final failedList =
          data['failed'] is List ? data['failed'] as List : const [];

      queue = queue.where((o) => !syncedSet.contains(o.clientOpId)).toList();
      await _persistQueue();

      _applyServerSnapshotPayload(data);
      await _persistSnapshot();

      final now = DateTime.now();
      final todayKey =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      String? errMsg;
      if (failedList.isNotEmpty) {
        final first = failedList.first;
        errMsg = first is Map ? first['error']?.toString() : 'Some items failed';
      }

      schedule = schedule.copyWith(
        lastSyncedAt: now.toIso8601String(),
        lastAutoRunDate: isAuto ? todayKey : schedule.lastAutoRunDate,
        lastError: errMsg,
        clearError: errMsg == null,
      );
      await _persistSchedule();
      return (
        synced: syncedSet.length,
        failed: failedList.length,
        error: errMsg,
      );
    } catch (e) {
      if (isNetworkError(e)) markNetworkState(false);
      final msg = isNetworkError(e)
          ? 'Offline: Will sync automatically on cron/reconnect'
          : e.toString();
      schedule = schedule.copyWith(lastError: msg);
      await _persistSchedule();
      return (synced: 0, failed: queue.length, error: msg);
    } finally {
      isSyncing = false;
      notifyListeners();
    }
  }

  /// Pure local invoice calculation matching Next.js `executeInvoiceCreation`
  static ({PosInvoice invoice, List<PosProduct> updatedProducts})
  calculateOfflineInvoice({
    required StoreProfile store,
    required String cashierName,
    required String customerName,
    String? customerPhone,
    String? notes,
    required String discountType,
    required double discountValue,
    required String paymentMode,
    double? paidAmountReq,
    String upfrontMethod = 'CASH',
    double cashPaidReq = 0,
    double upiPaidReq = 0,
    double cardPaidReq = 0,
    required List<CartLine> items,
  }) {
    var rawSubtotal = 0.0;
    var totalLineTax = 0.0;
    final now = DateTime.now();

    final computedItems = <PosInvoiceItem>[];
    for (var i = 0; i < items.length; i++) {
      final line = items[i];
      final p = line.product;
      final disc = line.discountPct.clamp(0.0, 100.0);
      final gst = store.gstEnabled ? p.gstRate : 0.0;
      final gross = line.effectivePrice * line.qty;
      final discounted = gross * (1 - disc / 100);

      var lineTax = 0.0;
      var lineTotal = discounted;
      if (gst > 0) {
        if (store.taxInclusive) {
          lineTax = discounted - (discounted / (1 + gst / 100));
          lineTotal = discounted;
        } else {
          lineTax = discounted * (gst / 100);
          lineTotal = discounted + lineTax;
        }
      }
      rawSubtotal += discounted;
      totalLineTax += lineTax;

      computedItems.add(
        PosInvoiceItem(
          id: 'off_item_${now.millisecondsSinceEpoch}_$i',
          productName: p.name,
          barcode: p.barcode,
          size: p.size,
          unit: p.unit,
          packSize: p.packSize,
          qty: line.qty,
          mrp: p.mrp,
          unitPrice: line.effectivePrice,
          discountPct: disc,
          gstRate: gst,
          taxAmount: double.parse(lineTax.toStringAsFixed(2)),
          lineTotal: double.parse(lineTotal.toStringAsFixed(2)),
        ),
      );
    }

    final billDisc = discountType == 'PERCENT'
        ? math.min(
            rawSubtotal,
            (rawSubtotal * math.min(100.0, discountValue)) / 100,
          )
        : math.min(rawSubtotal, discountValue);

    final ratio =
        rawSubtotal > 0 ? (rawSubtotal - billDisc) / rawSubtotal : 1.0;
    final adjTax = double.parse((totalLineTax * ratio).toStringAsFixed(2));
    final preRound =
        computedItems.fold<double>(0, (s, e) => s + e.lineTotal) - billDisc;
    final grandTotal = math.max(0, preRound.round()).toDouble();
    final roundOff = double.parse((grandTotal - preRound).toStringAsFixed(2));

    var cashPaid = 0.0;
    var upiPaid = 0.0;
    var cardPaid = 0.0;
    var paidAmount = grandTotal;
    var dueAmount = 0.0;
    var paymentStatus = 'PAID';

    if (paymentMode == 'CASH') {
      cashPaid = grandTotal;
    } else if (paymentMode == 'UPI') {
      upiPaid = grandTotal;
    } else if (paymentMode == 'CARD') {
      cardPaid = grandTotal;
    } else if (paymentMode == 'SPLIT') {
      cashPaid = math.max(0.0, cashPaidReq);
      upiPaid = math.max(0.0, upiPaidReq);
      cardPaid = math.max(0.0, cardPaidReq);
      paidAmount = math.min(
        grandTotal,
        double.parse((cashPaid + upiPaid + cardPaid).toStringAsFixed(2)),
      );
      dueAmount = double.parse(math.max(0.0, grandTotal - paidAmount).toStringAsFixed(2));
      paymentStatus = dueAmount <= 0 ? 'PAID' : (paidAmount > 0 ? 'PARTIAL' : 'DUE');
    } else if (paymentMode == 'CREDIT') {
      paidAmount = math.min(grandTotal, math.max(0.0, paidAmountReq ?? 0));
      dueAmount = double.parse(math.max(0.0, grandTotal - paidAmount).toStringAsFixed(2));
      if (upfrontMethod == 'UPI') {
        upiPaid = paidAmount;
      } else if (upfrontMethod == 'CARD') {
        cardPaid = paidAmount;
      } else {
        cashPaid = paidAmount;
      }
      paymentStatus = dueAmount <= 0 ? 'PAID' : (paidAmount > 0 ? 'PARTIAL' : 'DUE');
    }

    final ms = now.millisecondsSinceEpoch.toString();
    final invoiceNo = 'OFF-${ms.substring(math.max(0, ms.length - 5))}';
    final updatedProducts = items
        .map(
          (l) => l.product.copyWith(
            stockQty: math.max(
              0.0,
              double.parse((l.product.stockQty - l.qty).toStringAsFixed(3)),
            ),
          ),
        )
        .toList();

    final invoice = PosInvoice(
      id: 'offline_inv_$ms',
      invoiceNo: invoiceNo,
      customerName: customerName.trim().isEmpty ? 'Walk-in Customer' : customerName.trim(),
      customerPhone: (customerPhone ?? '').trim().isEmpty ? null : customerPhone!.trim(),
      subtotal: double.parse(rawSubtotal.toStringAsFixed(2)),
      discountType: discountType,
      discountValue: discountValue,
      discountAmount: double.parse(billDisc.toStringAsFixed(2)),
      taxAmount: adjTax,
      roundOff: roundOff,
      grandTotal: grandTotal,
      paymentMode: paymentMode,
      paymentStatus: paymentStatus,
      paidAmount: paidAmount,
      dueAmount: dueAmount,
      cashPaid: cashPaid,
      upiPaid: upiPaid,
      cardPaid: cardPaid,
      status: 'PAID',
      notes: (notes ?? '').trim().isEmpty
          ? '[Offline - Pending Sync]'
          : '[Offline] ${notes!.trim()}',
      createdAt: now,
      items: computedItems,
      cashierName: cashierName,
      store: store,
    );

    return (invoice: invoice, updatedProducts: updatedProducts);
  }

  Future<PosInvoice> queueOfflineInvoice({
    required UserSession session,
    required Map<String, dynamic> requestPayload,
    required List<CartLine> items,
  }) async {
    final store = session.store ??
        snapshot?.store ??
        StoreProfile(
          id: session.storeId ?? 'store',
          name: 'POS Store',
          category: 'GENERAL',
          ownerName: session.name,
          phone: '',
          showUpiQrOnScanner: false,
          invoicePrefix: 'INV',
          gstEnabled: true,
          taxInclusive: true,
        );

    final built = calculateOfflineInvoice(
      store: store,
      cashierName: session.name,
      customerName: (requestPayload['customerName'] ?? 'Walk-in Customer').toString(),
      customerPhone: requestPayload['customerPhone']?.toString(),
      notes: requestPayload['notes']?.toString(),
      discountType: (requestPayload['discountType'] ?? 'FLAT').toString(),
      discountValue: toDouble(requestPayload['discountValue']),
      paymentMode: (requestPayload['paymentMode'] ?? 'CASH').toString(),
      paidAmountReq: requestPayload['paidAmount'] != null
          ? toDouble(requestPayload['paidAmount'])
          : null,
      upfrontMethod: (requestPayload['upfrontMethod'] ?? 'CASH').toString(),
      cashPaidReq: toDouble(requestPayload['cashPaid']),
      upiPaidReq: toDouble(requestPayload['upiPaid']),
      cardPaidReq: toDouble(requestPayload['cardPaid']),
      items: items,
    );

    final base = snapshot ??
        OfflineSnapshot(
          store: store,
          products: [],
          customers: [],
          invoices: [],
          cachedAt: DateTime.now().toIso8601String(),
        );
    final updatedMap = {for (final p in built.updatedProducts) p.id: p};
    snapshot = base.copyWith(
      products: base.products.map((p) => updatedMap[p.id] ?? p).toList(),
      invoices: [built.invoice, ...base.invoices],
      cachedAt: DateTime.now().toIso8601String(),
    );
    await _persistSnapshot();

    queue = [
      ...queue,
      QueuedOfflineOp(
        clientOpId: generateClientOpId('inv'),
        type: 'INVOICE_CREATE',
        label: 'Bill #${built.invoice.invoiceNo} • ${formatInr(built.invoice.grandTotal)}',
        createdAt: DateTime.now().toIso8601String(),
        payload: {
          ...requestPayload,
          'offlineInvoiceNo': built.invoice.invoiceNo,
        },
      ),
    ];
    await _persistQueue();
    summaryRevision++;
    notifyListeners();
    return built.invoice;
  }

  Future<PosProduct> queueOfflineProductCreate(
    UserSession session,
    Map<String, dynamic> payload,
  ) async {
    final localId = generateClientOpId('offline_prod');
    final barcode = (payload['barcode'] ?? '').toString().trim().isEmpty
        ? '200${DateTime.now().millisecondsSinceEpoch.toString().substring(4)}'
        : (payload['barcode'] ?? '').toString().trim();
    final sku = (payload['sku'] ?? '').toString().trim().isEmpty
        ? 'SKU-${barcode.substring(math.max(0, barcode.length - 6))}'
        : (payload['sku'] ?? '').toString().trim().toUpperCase();
    final product = PosProduct(
      id: localId,
      storeId: session.storeId ?? _storeKey,
      name: (payload['name'] ?? 'Product').toString().trim(),
      sku: sku,
      barcode: barcode,
      category: (payload['category'] ?? 'General').toString(),
      brand: payload['brand']?.toString(),
      size: payload['size']?.toString(),
      color: payload['color']?.toString(),
      unit: (payload['unit'] ?? 'pcs').toString(),
      packSize: payload['packSize']?.toString(),
      allowDecimalQty: payload['allowDecimalQty'] == true,
      hsnCode: payload['hsnCode']?.toString(),
      imageUrl: payload['imageUrl']?.toString(),
      costPrice: toDouble(payload['costPrice']),
      mrp: toDouble(payload['mrp'], toDouble(payload['sellingPrice'])),
      sellingPrice: toDouble(payload['sellingPrice'], 1),
      gstRate: toDouble(payload['gstRate'], 5),
      stockQty: toDouble(payload['stockQty']),
      lowStockAt: toDouble(payload['lowStockAt'], 5),
      isActive: true,
    );

    final base = snapshot ??
        OfflineSnapshot(
          store: session.store,
          products: [],
          customers: [],
          invoices: [],
          cachedAt: DateTime.now().toIso8601String(),
        );
    snapshot = base.copyWith(
      products: [product, ...base.products],
      cachedAt: DateTime.now().toIso8601String(),
    );
    await _persistSnapshot();

    queue = [
      ...queue,
      QueuedOfflineOp(
        clientOpId: generateClientOpId('prod'),
        type: 'PRODUCT_CREATE',
        label: 'New Product • ${product.name}',
        createdAt: DateTime.now().toIso8601String(),
        payload: {
          ...payload,
          'localId': localId,
          'barcode': barcode,
          'sku': sku,
        },
      ),
    ];
    await _persistQueue();
    notifyListeners();
    return product;
  }

  Future<PosProduct> queueOfflineStockAdjust({
    required String productId,
    required double qtyDelta,
    required String type,
    String? note,
  }) async {
    final base = snapshot;
    PosProduct? target;
    if (base != null) {
      final idx = base.products.indexWhere((p) => p.id == productId);
      if (idx >= 0) {
        final cur = base.products[idx];
        final nextQty = math.max(
          0.0,
          double.parse((cur.stockQty + qtyDelta).toStringAsFixed(3)),
        );
        target = cur.copyWith(stockQty: nextQty);
        final nextList = [...base.products];
        nextList[idx] = target;
        snapshot = base.copyWith(
          products: nextList,
          cachedAt: DateTime.now().toIso8601String(),
        );
        await _persistSnapshot();
      }
    }

    queue = [
      ...queue,
      QueuedOfflineOp(
        clientOpId: generateClientOpId('stk'),
        type: 'STOCK_ADJUST',
        label:
            'Stock ${qtyDelta > 0 ? '+' : ''}${formatQtyClean(qtyDelta)} • ${target?.name ?? 'Product'}',
        createdAt: DateTime.now().toIso8601String(),
        payload: {
          'productId': productId,
          'qtyDelta': qtyDelta,
          'type': type,
          'reference': 'Mobile Offline App',
          if (note != null && note.isNotEmpty) 'note': note,
        },
      ),
    ];
    await _persistQueue();
    notifyListeners();

    return target ??
        PosProduct(
          id: productId,
          storeId: _storeKey,
          name: 'Product',
          sku: '',
          barcode: '',
          category: 'General',
          unit: 'pcs',
          allowDecimalQty: false,
          costPrice: 0,
          mrp: 0,
          sellingPrice: 0,
          gstRate: 0,
          stockQty: math.max(0, qtyDelta),
          lowStockAt: 5,
          isActive: true,
        );
  }

  Future<void> queueOfflineCustomerCreate({
    required UserSession session,
    required String name,
    required String phone,
    double openingDue = 0,
  }) async {
    final localId = generateClientOpId('offline_cust');
    final customer = PosCustomer(
      id: localId,
      name: name.trim(),
      phone: phone.trim(),
      totalBilled: openingDue,
      totalPaid: 0,
      balanceDue: openingDue,
      invoiceCount: 0,
    );
    final base = snapshot ??
        OfflineSnapshot(
          store: session.store,
          products: [],
          customers: [],
          invoices: [],
          cachedAt: DateTime.now().toIso8601String(),
        );
    snapshot = base.copyWith(
      customers: [customer, ...base.customers],
      cachedAt: DateTime.now().toIso8601String(),
    );
    await _persistSnapshot();

    queue = [
      ...queue,
      QueuedOfflineOp(
        clientOpId: generateClientOpId('cust'),
        type: 'CUSTOMER_CREATE',
        label: 'New Customer • ${customer.name}',
        createdAt: DateTime.now().toIso8601String(),
        payload: {
          'localId': localId,
          'name': customer.name,
          'phone': customer.phone,
          'openingDue': openingDue,
        },
      ),
    ];
    await _persistQueue();
    notifyListeners();
  }

  Future<void> queueOfflineLedgerPayment({
    required String customerId,
    required double amount,
    required String paymentMode,
    String? note,
  }) async {
    String custName = 'Customer';
    final base = snapshot;
    if (base != null) {
      final idx = base.customers.indexWhere((c) => c.id == customerId);
      if (idx >= 0) {
        final cur = base.customers[idx];
        custName = cur.name;
        final nextDue = math.max(
          0.0,
          double.parse((cur.balanceDue - amount).toStringAsFixed(2)),
        );
        final nextList = [...base.customers];
        nextList[idx] = cur.copyWith(
          totalPaid: double.parse((cur.totalPaid + amount).toStringAsFixed(2)),
          balanceDue: nextDue,
        );
        snapshot = base.copyWith(
          customers: nextList,
          cachedAt: DateTime.now().toIso8601String(),
        );
        await _persistSnapshot();
      }
    }

    queue = [
      ...queue,
      QueuedOfflineOp(
        clientOpId: generateClientOpId('pay'),
        type: 'LEDGER_PAYMENT',
        label: 'Payment ${formatInr(amount)} • $custName',
        createdAt: DateTime.now().toIso8601String(),
        payload: {
          'customerId': customerId,
          'amount': amount,
          'paymentMode': paymentMode,
          if (note != null && note.isNotEmpty) 'note': note,
        },
      ),
    ];
    await _persistQueue();
    notifyListeners();
  }

  void upsertCachedProduct(PosProduct p) {
    final base = snapshot;
    if (base == null) return;
    final idx = base.products.indexWhere((e) => e.id == p.id);
    final next = idx >= 0
        ? (List<PosProduct>.from(base.products)..[idx] = p)
        : [p, ...base.products];
    snapshot = base.copyWith(products: next);
    unawaited(_persistSnapshot());
    notifyListeners();
  }

  void upsertCachedProducts(List<PosProduct> updatedList) {
    if (updatedList.isEmpty) return;
    final base = snapshot;
    if (base == null) return;
    final byId = {for (final u in updatedList) u.id: u};
    final next = <PosProduct>[];
    final seen = <String>{};
    for (final existing in base.products) {
      final repl = byId[existing.id];
      next.add(repl ?? existing);
      seen.add(existing.id);
    }
    for (final u in updatedList) {
      if (!seen.contains(u.id)) next.insert(0, u);
    }
    snapshot = base.copyWith(products: next);
    unawaited(_persistSnapshot());
    notifyListeners();
  }

  void removeCachedProduct(String productId) {
    final base = snapshot;
    if (base == null) return;
    final next = base.products.where((e) => e.id != productId).toList();
    snapshot = base.copyWith(products: next);
    unawaited(_persistSnapshot());
    notifyListeners();
  }

  void prependCachedInvoice(PosInvoice inv) {
    final base = snapshot;
    if (base == null) {
      summaryRevision++;
      notifyListeners();
      return;
    }
    if (!base.invoices.any((i) => i.id == inv.id)) {
      snapshot = base.copyWith(invoices: [inv, ...base.invoices]);
      unawaited(_persistSnapshot());
    }
    summaryRevision++;
    notifyListeners();
  }

  void prependCachedReturn(ReturnExchangeModel ret) {
    final base = snapshot ??
        OfflineSnapshot(
          store: _session?.store,
          products: const [],
          customers: const [],
          invoices: const [],
          returns: const [],
          cachedAt: DateTime.now().toIso8601String(),
        );
    if (base.returns.any((r) => r.id == ret.id)) return;
    snapshot = base.copyWith(returns: [ret, ...base.returns]);
    unawaited(_persistSnapshot());
  }

  Future<ReturnExchangeModel> queueOfflineReturnExchange({
    required UserSession session,
    required PosInvoice invoice,
    required List<ReturnLineItemModel> returnedItems,
    required List<ReturnLineItemModel> exchangedItems,
    required double returnTotal,
    required double exchangeTotal,
    required String settlementMode,
    String? reason,
  }) async {
    final ms = DateTime.now().millisecondsSinceEpoch.toString();
    final isExch = exchangedItems.isNotEmpty;
    final prefix = isExch ? 'EXC-OFF' : 'RET-OFF';
    final returnNo = '$prefix-${ms.substring(math.max(0, ms.length - 4))}';
    final netAmount = double.parse((exchangeTotal - returnTotal).toStringAsFixed(2));

    final rec = ReturnExchangeModel(
      id: generateClientOpId('offline_ret'),
      returnNo: returnNo,
      type: isExch ? 'EXCHANGE' : 'RETURN',
      originalInvoiceId: invoice.id,
      originalInvoiceNo: invoice.invoiceNo,
      customerName: invoice.customerName,
      customerPhone: invoice.customerPhone,
      returnedItems: returnedItems,
      exchangedItems: exchangedItems,
      returnTotal: returnTotal,
      exchangeTotal: exchangeTotal,
      netAmount: netAmount,
      settlementMode: netAmount == 0 ? 'NONE' : settlementMode,
      reason: reason,
      cashierName: session.name,
      createdAt: DateTime.now(),
    );

    final deltaMap = <String, double>{};
    for (final r in returnedItems) {
      if (r.productId != null && r.productId!.isNotEmpty) {
        deltaMap[r.productId!] = (deltaMap[r.productId!] ?? 0) + r.qty;
      }
    }
    for (final e in exchangedItems) {
      if (e.productId != null && e.productId!.isNotEmpty) {
        deltaMap[e.productId!] = (deltaMap[e.productId!] ?? 0) - e.qty;
      }
    }

    final base = snapshot ??
        OfflineSnapshot(
          store: session.store,
          products: const [],
          customers: const [],
          invoices: const [],
          returns: const [],
          cachedAt: DateTime.now().toIso8601String(),
        );

    final nextProducts = base.products.map((p) {
      final d = deltaMap[p.id];
      if (d == null) return p;
      return p.copyWith(
        stockQty: math.max(
          0.0,
          double.parse((p.stockQty + d).toStringAsFixed(3)),
        ),
      );
    }).toList();

    snapshot = base.copyWith(
      products: nextProducts,
      returns: [rec, ...base.returns],
      cachedAt: DateTime.now().toIso8601String(),
    );
    await _persistSnapshot();

    queue = [
      ...queue,
      QueuedOfflineOp(
        clientOpId: generateClientOpId('ret'),
        type: 'RETURN_EXCHANGE',
        label: '${rec.type} #$returnNo • ${formatInr(netAmount.abs())}',
        createdAt: DateTime.now().toIso8601String(),
        payload: {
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
          'settlementMode': rec.settlementMode,
          if (reason != null && reason.isNotEmpty) 'reason': reason,
        },
      ),
    ];
    await _persistQueue();
    notifyListeners();
    return rec;
  }

  void cacheServerSummary(String storeId, DashboardSummary summary) {
    lastServerSummaryStoreId = storeId;
    lastServerSummary = summary;
  }

  DashboardSummary buildCachedSummary() {
    if (isOnline &&
        lastServerSummary != null &&
        lastServerSummaryStoreId == _storeKey &&
        !queue.any((op) => op.type == 'CREATE_INVOICE')) {
      return lastServerSummary!;
    }
    final snap = snapshot;
    final prods = snap?.products ?? const <PosProduct>[];
    final invs = snap?.invoices ?? const <PosInvoice>[];
    final custs = snap?.customers ?? const <PosCustomer>[];

    final now = DateTime.now();
    final todayInvs = invs.where(
      (i) {
        final localDt = i.createdAt.toLocal();
        return i.status != 'CANCELLED' &&
            i.docType != 'ESTIMATE' &&
            localDt.year == now.year &&
            localDt.month == now.month &&
            localDt.day == now.day;
      },
    );

    var sales = 0.0;
    var tax = 0.0;
    var credit = 0.0;
    var cash = 0.0;
    var upi = 0.0;
    var card = 0.0;
    for (final inv in todayInvs) {
      sales += inv.grandTotal;
      tax += inv.taxAmount;
      credit += inv.dueAmount;
      final sumPaid = inv.cashPaid + inv.upiPaid + inv.cardPaid;
      if (sumPaid > 0) {
        cash += inv.cashPaid;
        upi += inv.upiPaid;
        card += inv.cardPaid;
      } else {
        final settled = inv.paidAmount > 0 ? inv.paidAmount : inv.grandTotal;
        if (inv.paymentMode == 'CASH') {
          cash += settled;
        } else if (inv.paymentMode == 'UPI') {
          upi += settled;
        } else if (inv.paymentMode == 'CARD') {
          card += settled;
        }
      }
    }

    final totalDue = custs.fold<double>(0, (s, c) => s + c.balanceDue);
    final lowStock = prods.where((p) => p.isLowStock || p.isOutOfStock).take(10).toList();

    return DashboardSummary(
      todaySales: sales,
      todayBills: todayInvs.length,
      todayTax: tax,
      todayCreditGiven: credit,
      totalReceivableDue: totalDue,
      cashTotal: cash,
      upiTotal: upi,
      cardTotal: card,
      totalProducts: prods.length,
      lowStockProducts: lowStock,
      recentInvoices: invs.take(10).toList(),
    );
  }
}
