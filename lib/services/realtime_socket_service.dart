import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/pos_models.dart';

class StoreRealtimeEvent {
  StoreRealtimeEvent({
    required this.type,
    required this.action,
    this.title,
    this.summary,
    this.kitchenTitle,
    this.kitchenSummary,
    this.actorUserId,
    this.actorName,
    this.actorRole,
    this.targetRoles,
    this.suppressToast = false,
    this.entityId,
  });

  final String type; // "order" | "bill" | "table" | "product" | "sync"
  final String action;
  final String? title;
  final String? summary;
  final String? kitchenTitle;
  final String? kitchenSummary;
  final String? actorUserId;
  final String? actorName;
  final String? actorRole;
  final List<String>? targetRoles;
  final bool suppressToast;
  final String? entityId;

  factory StoreRealtimeEvent.fromJson(Map<String, dynamic> json) {
    final rawRoles = json['targetRoles'];
    return StoreRealtimeEvent(
      type: (json['type'] ?? 'sync').toString(),
      action: (json['action'] ?? 'UPDATED').toString(),
      title: json['title']?.toString(),
      summary: json['summary']?.toString(),
      kitchenTitle: json['kitchenTitle']?.toString(),
      kitchenSummary: json['kitchenSummary']?.toString(),
      actorUserId: json['actorUserId']?.toString(),
      actorName: json['actorName']?.toString(),
      actorRole: json['actorRole']?.toString(),
      targetRoles: rawRoles is List
          ? rawRoles.map((e) => e.toString().toUpperCase()).toList()
          : null,
      suppressToast: json['suppressToast'] == true,
      entityId: json['entityId']?.toString(),
    );
  }
}

class RealtimeSocketService extends ChangeNotifier {
  final StreamController<StoreRealtimeEvent> _controller =
      StreamController<StoreRealtimeEvent>.broadcast();

  Stream<StoreRealtimeEvent> get events => _controller.stream;

  bool _connected = false;
  bool get connected => _connected;

  DateTime? _lastLocalOrderFiredAt;

  void markLocalOrderFired() {
    _lastLocalOrderFiredAt = DateTime.now();
  }

  bool get isRecentlySelfFired {
    final t = _lastLocalOrderFiredAt;
    if (t == null) return false;
    return DateTime.now().difference(t).inSeconds < 7;
  }

  int _generation = 0;
  http.Client? _activeClient;
  String? _activeKey;

  void bindSession(
    UserSession session,
    Map<String, String> Function() headerBuilder,
  ) {
    final storeId = session.storeId ?? session.store?.id ?? '';
    final key = '${session.serverUrl}|$storeId|${session.token}';
    if (_activeKey == key && _connected) return;
    _activeKey = key;
    final myGen = ++_generation;
    _closeClient();
    unawaited(_connectLoop(session, storeId, headerBuilder, myGen));
  }

  void unbindSession() {
    _generation++;
    _activeKey = null;
    _closeClient();
    if (_connected) {
      _connected = false;
      notifyListeners();
    }
  }

  void _closeClient() {
    try {
      _activeClient?.close();
    } catch (_) {}
    _activeClient = null;
  }

  Future<void> _connectLoop(
    UserSession session,
    String storeId,
    Map<String, String> Function() headerBuilder,
    int myGen,
  ) async {
    if (session.serverUrl.trim().isEmpty || session.token.trim().isEmpty) {
      return;
    }

    while (_generation == myGen) {
      final client = http.Client();
      _activeClient = client;
      try {
        final base = session.serverUrl.trim().replaceAll(RegExp(r'/+$'), '');
        final uri = Uri.parse(
          '$base/api/pos/realtime/stream?storeId=${Uri.encodeQueryComponent(storeId)}',
        );
        final req = http.Request('GET', uri);
        req.headers.addAll(headerBuilder());
        req.headers['Accept'] = 'text/event-stream';
        req.headers['Cache-Control'] = 'no-cache';

        final streamed = await client.send(req).timeout(
              const Duration(seconds: 12),
            );

        if (_generation != myGen) break;
        if (streamed.statusCode == 200) {
          if (!_connected) {
            _connected = true;
            notifyListeners();
          }
          var buffer = '';
          await for (final chunk in streamed.stream.transform(utf8.decoder)) {
            if (_generation != myGen) break;
            buffer += chunk.replaceAll('\r', '');
            int idx;
            while ((idx = buffer.indexOf('\n\n')) != -1) {
              final frame = buffer.substring(0, idx);
              buffer = buffer.substring(idx + 2);
              String evName = '';
              final dataLines = <String>[];
              for (final line in frame.split('\n')) {
                if (line.startsWith('event:')) {
                  evName = line.substring(6).trim();
                } else if (line.startsWith('data:')) {
                  dataLines.add(line.substring(5).trim());
                }
              }
              if (evName == 'update' && dataLines.isNotEmpty) {
                try {
                  final decoded = jsonDecode(dataLines.join('\n'));
                  if (decoded is Map<String, dynamic>) {
                    _controller.add(StoreRealtimeEvent.fromJson(decoded));
                  }
                } catch (_) {}
              }
            }
          }
        }
      } catch (_) {
        // Reconnect silently on transient network drop
      } finally {
        try {
          client.close();
        } catch (_) {}
        if (_activeClient == client) {
          _activeClient = null;
        }
      }

      if (_connected) {
        _connected = false;
        notifyListeners();
      }
      if (_generation != myGen) break;
      await Future<void>.delayed(const Duration(seconds: 3));
    }
  }

  @override
  void dispose() {
    unbindSession();
    unawaited(_controller.close());
    super.dispose();
  }
}
