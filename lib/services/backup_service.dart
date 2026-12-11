import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../pos/services/download_helper.dart' as dl;
import '../pos/state/pos_store.dart';
import 'api_service.dart';
import 'audit_service.dart';
import 'auth_service.dart';
import 'config_service.dart';
import 'offline_sync_service.dart';
import 'security_service.dart';

/// Unified self-reliant backup, local disk vault sync, and integrity verification service
/// covering both Hotel PMS and Bar/Restaurant POS data.
class BackupService {
  static final BackupService _instance = BackupService._internal();
  factory BackupService() => _instance;
  BackupService._internal();

  String? get _baseOrigin {
    if (!kIsWeb) return null;
    final origin = Uri.base.origin;
    if (!origin.startsWith('http')) return null;
    return origin;
  }

  Map<String, dynamic> buildFullSnapshot({required POSStore posStore}) {
    final config = ConfigService();
    final offline = OfflineSyncService();

    final cachedReservations = offline.readCache('reservations');
    final pmsReservations = cachedReservations is List
        ? cachedReservations
        : ApiService.fallbackReservations.map((r) => r.toJson()).toList();
    final cachedGuests = offline.readCache('guests');
    final pmsGuests = cachedGuests is List
        ? cachedGuests
        : ApiService.fallbackGuests.map((g) => g.toJson()).toList();
    final cachedStaff = offline.readCache('staff_directory');

    final payload = <String, dynamic>{
      'pms': {
        'property': config.property.toJson(),
        'roomCatalog': config.roomCatalog.map((r) => r.toJson()).toList(),
        'rooms': config.rooms.map((r) => r.toJson()).toList(),
        'channels': config.channels.map((c) => c.toJson()).toList(),
        'reservations': pmsReservations,
        'guests': pmsGuests,
        if (cachedStaff is List) 'staffDirectory': cachedStaff,
      },
      'pos': posStore.exportSnapshotMap(),
    };

    final canonicalJson = jsonEncode(payload);
    final checksum = SecurityService().sha256Digest(canonicalJson);

    return {
      'schemaVersion': 2,
      'app': 'Hotel Varkala Park International Integrated PMS+POS',
      'exportedAt': DateTime.now().toIso8601String(),
      'integrityChecksum': checksum,
      'payload': payload,
    };
  }

  Future<Map<String, dynamic>> syncToLocalVault({
    required POSStore posStore,
    bool auditEvent = false,
  }) async {
    final base = _baseOrigin;
    if (base == null) {
      return {'ok': false, 'error': 'Local server vault only available on Web host.'};
    }
    try {
      final snapshot = buildFullSnapshot(posStore: posStore);
      final res = await http
          .post(
            Uri.parse('$base/api/vault/snapshot'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'integrityChecksum': snapshot['integrityChecksum'],
              'snapshot': snapshot,
            }),
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        if (auditEvent) {
          final auth = AuthService();
          await AuditService().logEvent(
            actor: '${auth.currentUser.name} (${auth.currentUser.roleCode})',
            action: 'LOCAL_VAULT_SYNCED',
            entity: 'Local Host Disk Vault',
            desc: 'Synced full PMS & POS snapshot (checksum ${decoded['serverChecksum']?.toString().substring(0, 10) ?? ''}).',
            category: 'SECURITY',
          );
        }
        return {'ok': true, ...decoded};
      }
      return {'ok': false, 'error': 'HTTP ${res.statusCode}'};
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>?> fetchLocalServerHealth() async {
    final base = _baseOrigin;
    if (base == null) return null;
    try {
      final res = await http
          .get(Uri.parse('$base/api/health'))
          .timeout(const Duration(seconds: 3));
      if (res.statusCode == 200) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  Future<void> downloadSnapshotFile({required POSStore posStore}) async {
    final snapshot = buildFullSnapshot(posStore: posStore);
    final formattedJson = const JsonEncoder.withIndent('  ').convert(snapshot);
    final bytes = Uint8List.fromList(utf8.encode(formattedJson));
    final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
    dl.downloadBytes(
      bytes,
      'Varkala_Park_Full_Backup_$stamp.json',
      mimeType: 'application/json',
    );
    final auth = AuthService();
    await AuditService().logEvent(
      actor: '${auth.currentUser.name} (${auth.currentUser.roleCode})',
      action: 'SYSTEM_BACKUP_EXPORTED',
      entity: 'Full PMS & POS Snapshot',
      desc: 'Downloaded verified JSON backup (SHA-256 ${snapshot['integrityChecksum'].toString().substring(0, 12)}...).',
      category: 'SECURITY',
    );
  }

  Future<Map<String, dynamic>> restoreFromLocalVault({
    required POSStore posStore,
  }) async {
    final auth = AuthService();
    if (!auth.isAuthenticated ||
        (auth.currentUser.role != UserRole.superAdmin &&
            auth.currentUser.role != UserRole.managerAdmin)) {
      return {'success': false, 'error': 'Only Admin or Super Admin can restore backups.'};
    }
    final base = _baseOrigin;
    if (base == null) {
      return {'success': false, 'error': 'Local vault requires Web host.'};
    }
    try {
      final res = await http
          .get(Uri.parse('$base/api/vault/snapshot'))
          .timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) {
        return {'success': false, 'error': 'Vault request failed (HTTP ${res.statusCode}).'};
      }
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if (body['exists'] != true || body['snapshot'] == null) {
        return {'success': false, 'error': 'No saved snapshot found in local server vault yet.'};
      }
      return await restoreFromSnapshotMap(
        snapshot: Map<String, dynamic>.from(body['snapshot'] as Map),
        posStore: posStore,
      );
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> restoreFromJsonString({
    required String rawJson,
    required POSStore posStore,
  }) async {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) {
        return {'success': false, 'error': 'Invalid backup JSON format.'};
      }
      return await restoreFromSnapshotMap(
        snapshot: Map<String, dynamic>.from(decoded),
        posStore: posStore,
      );
    } catch (e) {
      return {'success': false, 'error': 'Could not parse backup file: $e'};
    }
  }

  Future<Map<String, dynamic>> restoreFromSnapshotMap({
    required Map<String, dynamic> snapshot,
    required POSStore posStore,
  }) async {
    final auth = AuthService();
    if (!auth.isAuthenticated ||
        (auth.currentUser.role != UserRole.superAdmin &&
            auth.currentUser.role != UserRole.managerAdmin)) {
      return {'success': false, 'error': 'Only Admin or Super Admin can restore backups.'};
    }
    final rawPayload = snapshot['payload'];
    if (rawPayload is! Map) {
      return {'success': false, 'error': 'Backup payload section missing.'};
    }
    final payload = Map<String, dynamic>.from(rawPayload);

    final expectedChecksum = snapshot['integrityChecksum']?.toString();
    if (expectedChecksum == null || expectedChecksum.trim().isEmpty) {
      return {
        'success': false,
        'error': 'Backup integrity checksum is missing. File rejected.',
      };
    }
    final recomputed = SecurityService().sha256Digest(jsonEncode(payload));
    if (!SecurityService().constantTimeEquals(recomputed, expectedChecksum)) {
      return {
        'success': false,
        'error': 'Backup integrity verification failed (SHA-256 checksum mismatch). File rejected.',
      };
    }

    final offline = OfflineSyncService();
    final pmsMap = payload['pms'] is Map ? Map<String, dynamic>.from(payload['pms'] as Map) : null;
    if (pmsMap != null) {
      PropertySettings? restoredProp;
      if (pmsMap['property'] is Map) {
        restoredProp = PropertySettings.fromJson(Map<String, dynamic>.from(pmsMap['property'] as Map));
      }
      List<RoomCatalogItem>? restoredCatalog;
      if (pmsMap['roomCatalog'] is List) {
        restoredCatalog = (pmsMap['roomCatalog'] as List)
            .whereType<Map>()
            .map((e) => RoomCatalogItem.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
      List<Room>? restoredRooms;
      if (pmsMap['rooms'] is List) {
        restoredRooms = (pmsMap['rooms'] as List)
            .whereType<Map>()
            .map((e) => Room.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
      List<OtaChannel>? restoredChannels;
      if (pmsMap['channels'] is List) {
        restoredChannels = (pmsMap['channels'] as List)
            .whereType<Map>()
            .map((e) => OtaChannel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
      await ConfigService().applySnapshot(
        property: restoredProp,
        roomCatalog: restoredCatalog,
        rooms: restoredRooms,
        channels: restoredChannels,
      );
      if (pmsMap['reservations'] is List) {
        await offline.saveCache('reservations', pmsMap['reservations']);
        ApiService.fallbackReservations
          ..clear()
          ..addAll((pmsMap['reservations'] as List)
              .whereType<Map>()
              .map((e) => Reservation.fromJson(Map<String, dynamic>.from(e))));
      }
      if (pmsMap['guests'] is List) {
        await offline.saveCache('guests', pmsMap['guests']);
        ApiService.fallbackGuests
          ..clear()
          ..addAll((pmsMap['guests'] as List)
              .whereType<Map>()
              .map((e) => GuestProfile.fromJson(Map<String, dynamic>.from(e))));
      }
      if (pmsMap['reservations'] is List || pmsMap['guests'] is List) {
        await ApiService().syncRestoredReservationsAndGuests(
          ApiService.fallbackReservations,
          ApiService.fallbackGuests,
        );
      }
      if (pmsMap['staffDirectory'] is List) {
        await offline.saveCache('staff_directory', pmsMap['staffDirectory']);
      }
    }

    final posMap = payload['pos'] is Map ? Map<String, dynamic>.from(payload['pos'] as Map) : null;
    if (posMap != null) {
      await posStore.restoreSnapshotMap(posMap);
    }

    await AuditService().logEvent(
      actor: '${auth.currentUser.name} (${auth.currentUser.roleCode})',
      action: 'SYSTEM_BACKUP_RESTORED',
      entity: 'Full PMS & POS Snapshot',
      desc: 'Verified and restored backup from ${snapshot['exportedAt'] ?? 'snapshot'}.',
      category: 'SECURITY',
    );
    return {'success': true};
  }
}
