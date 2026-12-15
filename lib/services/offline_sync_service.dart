import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;

/// Hive-backed local cache and offline mutation queue with sync-on-reconnect.
class OfflineSyncService extends ChangeNotifier {
  static final OfflineSyncService _instance = OfflineSyncService._internal();
  factory OfflineSyncService() => _instance;
  OfflineSyncService._internal();

  static String? firebaseIdToken;

  static const String _cacheBoxName = 'vp_integrated_cache';
  static const String _queueBoxName = 'vp_integrated_sync_queue';
  static const String _demoPurgeKey = 'demo_data_purged_prod_v4';

  bool _initialized = false;
  bool _syncing = false;
  Box? _cacheBox;
  Box? _queueBox;

  bool get isInitialized => _initialized;
  bool get isSyncing => _syncing;
  int get pendingCount => _queueBox?.length ?? 0;

  Future<void> init() async {
    if (_initialized) return;
    try {
      await Hive.initFlutter();
      _cacheBox = await Hive.openBox(_cacheBoxName);
      _queueBox = await Hive.openBox(_queueBoxName);
      _initialized = true;

      // Purge legacy demo reservations, guests, and audit logs from client storage
      if (_cacheBox?.get(_demoPurgeKey) != true) {
        await _cacheBox?.delete('reservations');
        await _cacheBox?.delete('guests');
        await _cacheBox?.delete('audit_logs');
        // Reset cached room status to CLEAN
        final cachedRooms = readCache('rooms');
        if (cachedRooms is List) {
          final resetRooms = cachedRooms.map((r) {
            final map = Map<String, dynamic>.from(r as Map);
            map['status'] = 'CLEAN';
            return map;
          }).toList();
          await saveCache('rooms', resetRooms);
        }
        await _cacheBox?.put(_demoPurgeKey, true);
      }

      notifyListeners();
    } catch (_) {
      // Safe no-op in widget test / headless environments without path_provider
    }
  }

  Future<void> clearCache(String key) async {
    if (!_initialized || _cacheBox == null) return;
    try {
      await _cacheBox!.delete(key);
    } catch (_) {}
  }

  Future<void> removeCachedReservation(String reservationId) async {
    final cached = readCache('reservations');
    if (cached is List) {
      final updated = cached.where((item) {
        if (item is Map) {
          final id = (item['id'] ?? item['reservationNumber'] ?? '').toString();
          return id != reservationId;
        }
        return true;
      }).toList();
      await saveCache('reservations', updated);
    }
  }

  Future<void> removeCachedGuest(String guestId) async {
    final cached = readCache('guests');
    if (cached is List) {
      final updated = cached.where((item) {
        if (item is Map) {
          final id = (item['id'] ?? '').toString();
          return id != guestId;
        }
        return true;
      }).toList();
      await saveCache('guests', updated);
    }
  }

  Future<void> saveCache(String key, dynamic data) async {
    if (!_initialized || _cacheBox == null) return;
    try {
      await _cacheBox!.put(key, jsonEncode(data));
    } catch (_) {}
  }

  dynamic readCache(String key) {
    if (!_initialized || _cacheBox == null) return null;
    try {
      final raw = _cacheBox!.get(key);
      if (raw is String && raw.isNotEmpty) {
        return jsonDecode(raw);
      }
    } catch (_) {}
    return null;
  }

  Future<void> queueMutation({
    required String method,
    required String url,
    required Map<String, dynamic> body,
    required String label,
  }) async {
    if (!_initialized) await init();
    if (_queueBox == null) return;
    await _queueBox!.add(jsonEncode({
      'id': '${DateTime.now().millisecondsSinceEpoch}',
      'method': method,
      'url': url,
      'body': body,
      'label': label,
      'queuedAt': DateTime.now().toIso8601String(),
    }));
    notifyListeners();
  }

  Future<http.Response> _executeHttp({
    required String method,
    required String url,
    required Map<String, String> headers,
    required String body,
  }) async {
    var uri = Uri.parse(url);
    final tok = firebaseIdToken;
    if (tok != null &&
        tok.isNotEmpty &&
        !tok.startsWith('fbt_') &&
        uri.host.contains('firebasedatabase.app') &&
        !uri.queryParameters.containsKey('auth')) {
      uri = uri.replace(queryParameters: {...uri.queryParameters, 'auth': tok});
    }
    final m = method.toUpperCase();
    if (m == 'PATCH') {
      return await http.patch(uri, headers: headers, body: body).timeout(const Duration(seconds: 5));
    } else if (m == 'PUT') {
      return await http.put(uri, headers: headers, body: body).timeout(const Duration(seconds: 5));
    } else if (m == 'DELETE') {
      return await http.delete(uri, headers: headers, body: body.isEmpty ? null : body).timeout(const Duration(seconds: 5));
    } else {
      return await http.post(uri, headers: headers, body: body).timeout(const Duration(seconds: 5));
    }
  }

  List<Map<String, dynamic>> getQueueItems() {
    if (!_initialized || _queueBox == null) return [];
    final items = <Map<String, dynamic>>[];
    for (final key in _queueBox!.keys) {
      final raw = _queueBox!.get(key);
      if (raw is String) {
        try {
          final decoded = jsonDecode(raw) as Map<String, dynamic>;
          items.add({
            'key': key,
            ...decoded,
          });
        } catch (_) {}
      }
    }
    return items;
  }

  Future<void> deleteQueueItem(dynamic key) async {
    if (!_initialized || _queueBox == null) return;
    try {
      await _queueBox!.delete(key);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> clearAllQueue() async {
    if (!_initialized || _queueBox == null) return;
    try {
      await _queueBox!.clear();
      notifyListeners();
    } catch (_) {}
  }

  Future<bool> syncSingleItem(dynamic key, {Map<String, String>? headers}) async {
    if (!_initialized || _queueBox == null) return false;
    final raw = _queueBox!.get(key);
    if (raw is! String) return false;
    try {
      final item = jsonDecode(raw) as Map<String, dynamic>;
      final method = (item['method'] ?? 'POST').toString().toUpperCase();
      final url = item['url'].toString();
      final encodedBody = jsonEncode(item['body'] ?? {});
      final reqHeaders = <String, String>{
        'Content-Type': 'application/json',
        ...?headers,
      };

      final res = await _executeHttp(
        method: method,
        url: url,
        headers: reqHeaders,
        body: encodedBody,
      );

      if (res.statusCode >= 200 && res.statusCode < 300) {
        await _queueBox!.delete(key);
        notifyListeners();
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<int> syncPendingQueue({Map<String, String>? headers}) async {
    if (!_initialized || _queueBox == null || _queueBox!.isEmpty || _syncing) {
      return 0;
    }
    _syncing = true;
    notifyListeners();

    int synced = 0;
    final keysToDelete = <dynamic>[];
    final reqHeaders = <String, String>{
      'Content-Type': 'application/json',
      ...?headers,
    };

    try {
      for (final key in _queueBox!.keys.toList()) {
        final raw = _queueBox!.get(key);
        if (raw is! String) {
          keysToDelete.add(key);
          continue;
        }
        final item = jsonDecode(raw) as Map<String, dynamic>;
        final method = (item['method'] ?? 'POST').toString().toUpperCase();
        final url = item['url'].toString();
        final encodedBody = jsonEncode(item['body'] ?? {});

        try {
          final res = await _executeHttp(
            method: method,
            url: url,
            headers: reqHeaders,
            body: encodedBody,
          );
          if (res.statusCode >= 200 && res.statusCode < 300) {
            keysToDelete.add(key);
            synced++;
          }
        } catch (_) {
          // Stop replaying if still offline
          break;
        }
      }

      for (final key in keysToDelete) {
        await _queueBox!.delete(key);
      }
    } finally {
      _syncing = false;
      notifyListeners();
    }
    return synced;
  }
}
