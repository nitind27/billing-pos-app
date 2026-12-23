import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../models/pos_models.dart';
import 'offline_sync_service.dart';

class LocalSqliteDb {
  LocalSqliteDb._();
  static final LocalSqliteDb instance = LocalSqliteDb._();

  static const _dbName = 'vastrabill_pos_offline_v1.db';
  static const _credVaultPrefix = 'vb_offline_cred_v1_';

  Database? _db;
  bool _unavailable = false;

  Future<Database?> get database async {
    if (_unavailable) return null;
    if (_db != null) return _db;
    try {
      final dbDir = await getDatabasesPath();
      final dbPath = p.join(dbDir, _dbName);
      _db = await openDatabase(
        dbPath,
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE products (
              id TEXT PRIMARY KEY,
              store_id TEXT NOT NULL,
              name TEXT NOT NULL,
              sku TEXT NOT NULL,
              barcode TEXT NOT NULL,
              category TEXT NOT NULL,
              selling_price REAL NOT NULL,
              stock_qty REAL NOT NULL,
              json_data TEXT NOT NULL
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_products_store_barcode ON products (store_id, barcode)',
          );
          await db.execute('''
            CREATE TABLE customers (
              id TEXT PRIMARY KEY,
              store_id TEXT NOT NULL,
              name TEXT NOT NULL,
              phone TEXT NOT NULL,
              balance_due REAL NOT NULL,
              json_data TEXT NOT NULL
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_customers_store ON customers (store_id, phone)',
          );
          await db.execute('''
            CREATE TABLE invoices (
              id TEXT PRIMARY KEY,
              store_id TEXT NOT NULL,
              invoice_no TEXT NOT NULL,
              created_at TEXT NOT NULL,
              json_data TEXT NOT NULL
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_invoices_store_created ON invoices (store_id, created_at DESC)',
          );
          await db.execute('''
            CREATE TABLE sync_queue (
              client_op_id TEXT PRIMARY KEY,
              store_id TEXT NOT NULL,
              type TEXT NOT NULL,
              label TEXT NOT NULL,
              created_at TEXT NOT NULL,
              payload_json TEXT NOT NULL
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_sync_queue_store ON sync_queue (store_id, created_at ASC)',
          );
          await db.execute('''
            CREATE TABLE offline_credentials (
              cred_key TEXT PRIMARY KEY,
              digest TEXT NOT NULL,
              session_json TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE store_meta (
              meta_key TEXT PRIMARY KEY,
              meta_value TEXT NOT NULL
            )
          ''');
        },
      );
      return _db;
    } on MissingPluginException {
      // Safe fallback when running pure unit tests without Android/iOS SQLite channel
      _unavailable = true;
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> get isSqliteActive async => (await database) != null;

  Future<void> saveOfflineLogin({
    required String credKey,
    required String digest,
    required UserSession session,
  }) async {
    final db = await database;
    final sessionJson = session.toRawJson();
    if (db != null) {
      await db.insert(
        'offline_credentials',
        {
          'cred_key': credKey,
          'digest': digest,
          'session_json': sessionJson,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_credVaultPrefix$credKey',
      jsonEncode({'digest': digest, 'session': session.toJson()}),
    );
  }

  Future<UserSession?> tryOfflineLogin({
    required String credKey,
    required String expectedDigest,
  }) async {
    final db = await database;
    if (db != null) {
      final rows = await db.query(
        'offline_credentials',
        where: 'cred_key = ?',
        whereArgs: [credKey],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final row = rows.first;
        if (row['digest'] == expectedDigest) {
          final decoded = jsonDecode(row['session_json'] as String);
          if (decoded is Map<String, dynamic>) {
            return UserSession.fromJson(decoded);
          }
        }
        return null;
      }
    }

    // Legacy SharedPreferences fallback + auto-migrate into SQLite
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_credVaultPrefix$credKey');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      if (decoded['digest'] != expectedDigest) return null;
      final sessionMap = decoded['session'];
      if (sessionMap is Map<String, dynamic>) {
        final sess = UserSession.fromJson(sessionMap);
        if (db != null) {
          await saveOfflineLogin(
            credKey: credKey,
            digest: expectedDigest,
            session: sess,
          );
        }
        return sess;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<OfflineSnapshot?> loadSnapshot(String storeId) async {
    final db = await database;
    if (db == null) return _loadLegacySnapshot(storeId);

    final metaRows = await db.query(
      'store_meta',
      where: 'meta_key IN (?, ?, ?)',
      whereArgs: ['store_$storeId', 'cachedAt_$storeId', 'returns_$storeId'],
    );
    StoreProfile? store;
    String? cachedAt;
    var returnsList = <ReturnExchangeModel>[];
    for (final row in metaRows) {
      final key = row['meta_key'] as String;
      final val = row['meta_value'] as String;
      if (key == 'store_$storeId') {
        store = StoreProfile.fromJson(jsonDecode(val) as Map<String, dynamic>);
      } else if (key == 'cachedAt_$storeId') {
        cachedAt = val;
      } else if (key == 'returns_$storeId') {
        try {
          final raw = jsonDecode(val);
          if (raw is List) {
            returnsList = raw
                .whereType<Map<String, dynamic>>()
                .map(ReturnExchangeModel.fromJson)
                .toList();
          }
        } catch (_) {}
      }
    }

    final prodRows = await db.query(
      'products',
      where: 'store_id = ?',
      whereArgs: [storeId],
    );
    final custRows = await db.query(
      'customers',
      where: 'store_id = ?',
      whereArgs: [storeId],
    );
    final invRows = await db.query(
      'invoices',
      where: 'store_id = ?',
      whereArgs: [storeId],
      orderBy: 'created_at DESC',
    );

    if (prodRows.isEmpty &&
        custRows.isEmpty &&
        invRows.isEmpty &&
        store == null) {
      final legacy = await _loadLegacySnapshot(storeId);
      if (legacy != null) {
        await saveSnapshot(storeId, legacy);
        return legacy;
      }
      return null;
    }

    return OfflineSnapshot(
      store: store,
      products: prodRows
          .map(
            (r) => PosProduct.fromJson(
              jsonDecode(r['json_data'] as String) as Map<String, dynamic>,
            ),
          )
          .toList(),
      customers: custRows
          .map(
            (r) => PosCustomer.fromJson(
              jsonDecode(r['json_data'] as String) as Map<String, dynamic>,
            ),
          )
          .toList(),
      invoices: invRows
          .map(
            (r) => PosInvoice.fromJson(
              jsonDecode(r['json_data'] as String) as Map<String, dynamic>,
            ),
          )
          .toList(),
      returns: returnsList,
      cachedAt: cachedAt ?? DateTime.now().toIso8601String(),
    );
  }

  Future<void> saveSnapshot(String storeId, OfflineSnapshot snapshot) async {
    final db = await database;
    if (db == null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'vb_mob_offline_snap_$storeId',
        jsonEncode(snapshot.toJson()),
      );
      return;
    }

    await db.transaction((txn) async {
      await txn.delete('products', where: 'store_id = ?', whereArgs: [storeId]);
      await txn.delete('customers', where: 'store_id = ?', whereArgs: [storeId]);
      await txn.delete('invoices', where: 'store_id = ?', whereArgs: [storeId]);

      final batch = txn.batch();
      if (snapshot.store != null) {
        batch.insert(
          'store_meta',
          {
            'meta_key': 'store_$storeId',
            'meta_value': jsonEncode(snapshot.store!.toJson()),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      batch.insert(
        'store_meta',
        {
          'meta_key': 'cachedAt_$storeId',
          'meta_value': snapshot.cachedAt,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      batch.insert(
        'store_meta',
        {
          'meta_key': 'returns_$storeId',
          'meta_value': jsonEncode(
            snapshot.returns.map((r) => r.toJson()).toList(),
          ),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      for (final prod in snapshot.products) {
        batch.insert(
          'products',
          {
            'id': prod.id,
            'store_id': storeId,
            'name': prod.name,
            'sku': prod.sku,
            'barcode': prod.barcode.toLowerCase(),
            'category': prod.category,
            'selling_price': prod.sellingPrice,
            'stock_qty': prod.stockQty,
            'json_data': jsonEncode(prod.toJson()),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final cust in snapshot.customers) {
        batch.insert(
          'customers',
          {
            'id': cust.id,
            'store_id': storeId,
            'name': cust.name,
            'phone': cust.phone,
            'balance_due': cust.balanceDue,
            'json_data': jsonEncode(cust.toJson()),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final inv in snapshot.invoices) {
        batch.insert(
          'invoices',
          {
            'id': inv.id,
            'store_id': storeId,
            'invoice_no': inv.invoiceNo,
            'created_at': inv.createdAt.toUtc().toIso8601String(),
            'json_data': jsonEncode(inv.toJson()),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<List<QueuedOfflineOp>> loadQueue(String storeId) async {
    final db = await database;
    if (db == null) return _loadLegacyQueue(storeId);

    final rows = await db.query(
      'sync_queue',
      where: 'store_id = ?',
      whereArgs: [storeId],
      orderBy: 'created_at ASC',
    );
    if (rows.isEmpty) {
      final legacy = await _loadLegacyQueue(storeId);
      if (legacy.isNotEmpty) {
        await saveQueue(storeId, legacy);
        return legacy;
      }
      return [];
    }
    return rows
        .map(
          (r) => QueuedOfflineOp(
            clientOpId: r['client_op_id'] as String,
            type: r['type'] as String,
            label: r['label'] as String,
            createdAt: r['created_at'] as String,
            payload: jsonDecode(r['payload_json'] as String)
                as Map<String, dynamic>,
          ),
        )
        .toList();
  }

  Future<void> saveQueue(String storeId, List<QueuedOfflineOp> queue) async {
    final db = await database;
    if (db == null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'vb_mob_offline_queue_$storeId',
        jsonEncode(queue.map((e) => e.toJson()).toList()),
      );
      return;
    }

    await db.transaction((txn) async {
      await txn.delete(
        'sync_queue',
        where: 'store_id = ?',
        whereArgs: [storeId],
      );
      final batch = txn.batch();
      for (final op in queue) {
        batch.insert(
          'sync_queue',
          {
            'client_op_id': op.clientOpId,
            'store_id': storeId,
            'type': op.type,
            'label': op.label,
            'created_at': op.createdAt,
            'payload_json': jsonEncode(op.payload),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<SyncScheduleConfig> loadSchedule(String storeId) async {
    final db = await database;
    if (db != null) {
      final rows = await db.query(
        'store_meta',
        where: 'meta_key = ?',
        whereArgs: ['sched_$storeId'],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        return SyncScheduleConfig.fromJson(
          jsonDecode(rows.first['meta_value'] as String)
              as Map<String, dynamic>,
        );
      }
    }

    final prefs = await SharedPreferences.getInstance();
    final sRaw = prefs.getString('vb_mob_offline_sched_$storeId');
    if (sRaw != null && sRaw.isNotEmpty) {
      try {
        final cfg = SyncScheduleConfig.fromJson(
          jsonDecode(sRaw) as Map<String, dynamic>,
        );
        if (db != null) await saveSchedule(storeId, cfg);
        return cfg;
      } catch (_) {}
    }
    return SyncScheduleConfig.defaults;
  }

  Future<void> saveSchedule(String storeId, SyncScheduleConfig cfg) async {
    final db = await database;
    if (db != null) {
      await db.insert(
        'store_meta',
        {
          'meta_key': 'sched_$storeId',
          'meta_value': jsonEncode(cfg.toJson()),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'vb_mob_offline_sched_$storeId',
      jsonEncode(cfg.toJson()),
    );
  }

  Future<OfflineSnapshot?> _loadLegacySnapshot(String storeId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('vb_mob_offline_snap_$storeId');
    if (raw == null || raw.isEmpty) return null;
    try {
      return OfflineSnapshot.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<List<QueuedOfflineOp>> _loadLegacyQueue(String storeId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('vb_mob_offline_queue_$storeId');
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list
            .whereType<Map<String, dynamic>>()
            .map(QueuedOfflineOp.fromJson)
            .toList();
      }
      return [];
    } catch (_) {
      return [];
    }
  }
}
