import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'api_service.dart';
import 'auth_service.dart';
import 'offline_sync_service.dart';

class AuditLogEntry {
  final String id;
  final String time;
  final DateTime timestamp;
  final String actor;
  final String action;
  final String entity;
  final String desc;
  final String category; // 'SESSION', 'CHECKIN', 'RATE', 'SECURITY', 'NIGHT_AUDIT', 'HOUSEKEEPING', 'FINANCIAL', 'BOOKING'
  final String ipAddress;
  final String userAgent;

  AuditLogEntry({
    required this.id,
    required this.time,
    required this.timestamp,
    required this.actor,
    required this.action,
    required this.entity,
    required this.desc,
    this.category = 'SESSION',
    this.ipAddress = '192.168.1.104',
    this.userAgent = 'Chrome / Windows 11',
  });

  bool get isAdminActivity =>
      actor.contains('MANAGER_ADMIN') ||
      actor.contains('Admin 1') ||
      actor.contains('Admin 2') ||
      actor.contains('admin 1') ||
      actor.contains('admin 2');

  bool get isSuperAdminActivity =>
      actor.contains('SUPER_ADMIN') ||
      actor.contains('Super Admin') ||
      actor.contains('superadmin') ||
      action.contains('SUPER_ADMIN') ||
      action.contains('SUPERADMIN') ||
      desc.contains('Super Admin') ||
      desc.contains('superadmin');

  Map<String, dynamic> toJson() => {
        'id': id,
        'time': time,
        'timestamp': timestamp.toIso8601String(),
        'actor': actor,
        'action': action,
        'entity': entity,
        'desc': desc,
        'category': category,
        'ipAddress': ipAddress,
        'userAgent': userAgent,
      };

  factory AuditLogEntry.fromJson(Map<String, dynamic> json) {
    DateTime ts;
    try {
      ts = json['timestamp'] != null
          ? DateTime.parse(json['timestamp'].toString())
          : DateTime.now();
    } catch (_) {
      ts = DateTime.now();
    }
    return AuditLogEntry(
      id: json['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
      time: json['time']?.toString() ?? DateFormat('yyyy-MM-dd, hh:mm a').format(ts),
      timestamp: ts,
      actor: json['actor']?.toString() ?? 'System',
      action: json['action']?.toString() ?? 'SYSTEM_EVENT',
      entity: json['entity']?.toString() ?? 'General',
      desc: json['desc']?.toString() ?? '',
      category: json['category']?.toString() ?? 'SESSION',
      ipAddress: json['ipAddress']?.toString() ?? '192.168.1.104',
      userAgent: json['userAgent']?.toString() ?? 'Chrome / Windows 11',
    );
  }
}

class AuditService extends ChangeNotifier {
  static final AuditService _instance = AuditService._internal();
  factory AuditService() => _instance;
  AuditService._internal();

  final OfflineSyncService _offline = OfflineSyncService();
  static const String _cacheKey = 'vp_audit_logs_v2';
  bool _initialized = false;
  final List<AuditLogEntry> _entries = [];

  List<AuditLogEntry> get entries => List.unmodifiable(_entries);

  static String get _cloudAuditUrl {
    final prefix = ApiService.dbPrefix;
    return '${ApiService.firebaseUrl}$prefix/audit_logs.json';
  }

  static String _cloudAuditEntryUrl(String entryId) {
    final prefix = ApiService.dbPrefix;
    final cleanId = ApiService.sanitizeKey(entryId.replaceAll('-', '_'));
    return '${ApiService.firebaseUrl}$prefix/audit_logs/${cleanId.isEmpty ? DateTime.now().millisecondsSinceEpoch : cleanId}.json';
  }

  Future<void> init() async {
    if (_initialized) return;
    try {
      final res = await http.get(ApiService.rtdbUri(_cloudAuditUrl)).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200 && res.body.isNotEmpty && res.body != 'null') {
        final decoded = jsonDecode(res.body);
        final loaded = <AuditLogEntry>[];
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              loaded.add(AuditLogEntry.fromJson(Map<String, dynamic>.from(item)));
            }
          }
        } else if (decoded is Map) {
          for (final item in decoded.values) {
            if (item is Map) {
              loaded.add(AuditLogEntry.fromJson(Map<String, dynamic>.from(item)));
            }
          }
        }
        if (loaded.isNotEmpty) {
          loaded.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          _entries
            ..clear()
            ..addAll(loaded.take(300));
          await _offline.saveCache(_cacheKey, _entries.map((e) => e.toJson()).toList());
        }
      }
    } catch (_) {}

    if (_entries.isEmpty) {
      try {
        final cached = _offline.readCache(_cacheKey);
        if (cached is List && cached.isNotEmpty) {
          _entries.clear();
          for (final item in cached) {
            if (item is Map) {
              _entries.add(AuditLogEntry.fromJson(Map<String, dynamic>.from(item)));
            }
          }
        }
      } catch (_) {}
    }

    _initialized = true;
    notifyListeners();
  }

  Future<void> logEvent({
    required String actor,
    required String action,
    required String entity,
    required String desc,
    String category = 'SESSION',
    String ipAddress = 'Local Workstation',
    String userAgent = 'Varkala Park Web Terminal',
  }) async {
    final now = DateTime.now();
    final entry = AuditLogEntry(
      id: 'log_${now.millisecondsSinceEpoch}_${_entries.length}',
      time: '${DateFormat('yyyy-MM-dd, hh:mm:ss a').format(now)} IST',
      timestamp: now,
      actor: actor,
      action: action,
      entity: entity,
      desc: desc,
      category: category,
      ipAddress: ipAddress,
      userAgent: userAgent,
    );

    _entries.insert(0, entry);
    // Keep last 300 logs
    if (_entries.length > 300) {
      _entries.removeRange(300, _entries.length);
    }
    await _persistEntry(entry);
    notifyListeners();
  }

  Future<void> logLogin({
    required String name,
    required String loginId,
    required String roleCode,
    String clientPlatform = 'Web Client',
  }) async {
    await logEvent(
      actor: '$name ($roleCode)',
      action: 'USER_LOGIN',
      entity: 'Session Auth • ID: $loginId',
      desc: 'User $name ($loginId) successfully signed in from $clientPlatform.',
      category: 'SESSION',
    );
  }

  Future<void> logSessionOpened({
    required String name,
    required String loginId,
    required String roleCode,
  }) async {
    await logEvent(
      actor: '$name ($roleCode)',
      action: 'APP_OPENED',
      entity: 'Active Session • ID: $loginId',
      desc: 'Application opened and active session restored for $name ($loginId).',
      category: 'SESSION',
    );
  }

  Future<void> logSessionClosedWithoutLogout({
    required String name,
    required String loginId,
    required String roleCode,
  }) async {
    await logEvent(
      actor: '$name ($roleCode)',
      action: 'SESSION_CLOSED_NO_LOGOUT',
      entity: 'Window / App Exit',
      desc: 'User closed the application / browser tab without signing out.',
      category: 'SESSION',
    );
  }

  Future<void> logLogout({
    required String name,
    required String loginId,
    required String roleCode,
  }) async {
    await logEvent(
      actor: '$name ($roleCode)',
      action: 'USER_LOGOUT',
      entity: 'Session Auth • ID: $loginId',
      desc: 'User $name ($loginId) explicitly signed out and ended session.',
      category: 'SESSION',
    );
  }

  Future<void> _persistEntry(AuditLogEntry entry) async {
    try {
      final list = _entries.map((e) => e.toJson()).toList();
      await _offline.saveCache(_cacheKey, list);
      await http
          .put(
            ApiService.rtdbUri(_cloudAuditEntryUrl(entry.id)),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(entry.toJson()),
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  Future<void> clearLogs() async {
    final auth = AuthService();
    if (!auth.isAuthenticated || auth.currentUser.role != UserRole.superAdmin) {
      return;
    }
    _entries.clear();
    try {
      await _offline.saveCache(_cacheKey, const []);
      await http
          .delete(ApiService.rtdbUri(_cloudAuditUrl))
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
    notifyListeners();
  }
}
