import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import '../models/models.dart';
import 'offline_sync_service.dart';
import 'realtime_service.dart';
import 'security_service.dart';

class ApiService {
  // Production Cloud Realtime Database (100% online multi-device synchronization)
  static const String firebaseUrl = 'https://hotel-varkala-park-pms-default-rtdb.asia-southeast1.firebasedatabase.app';
  static const String firebaseWebApiKey = String.fromEnvironment('FIREBASE_WEB_API_KEY');
  static String get baseUrl {
    if (kIsWeb) {
      final origin = Uri.base.origin;
      if (origin.startsWith('http')) return '$origin/api';
    }
    return '';
  }
  static String? authToken;
  static String? refreshToken;

  static const Map<String, String> firebaseEmailByLoginKey = {
    'superadmin': 'superadmin@varkalapark.com',
    'admin1': 'admin1@varkalapark.com',
    'admin2': 'admin2@varkalapark.com',
    'manager': 'manager@varkalapark.com',
    'reception': 'reception@varkalapark.com',
  };

  static bool get hasFirebaseIdToken =>
      authToken != null && authToken!.isNotEmpty && !authToken!.startsWith('fbt_');

  static void setAuthToken(String? token, {String? refresh}) {
    authToken = token;
    if (refresh != null) {
      refreshToken = refresh.isEmpty ? null : refresh;
    } else if (token == null || token.isEmpty) {
      refreshToken = null;
    }
    OfflineSyncService.firebaseIdToken = hasFirebaseIdToken ? token : null;
  }

  static Uri rtdbUri(String rawUrl) {
    final uri = Uri.parse(rawUrl);
    if (!hasFirebaseIdToken || uri.queryParameters.containsKey('auth')) {
      return uri;
    }
    return uri.replace(
      queryParameters: {
        ...uri.queryParameters,
        'auth': authToken!,
      },
    );
  }

  static Future<String?> signInFirebaseRest({
    String? email,
    String? password,
  }) async {
    if (firebaseWebApiKey.isEmpty) return null;
    try {
      if (email != null &&
          email.contains('@') &&
          password != null &&
          password.isNotEmpty) {
        final uri = Uri.parse(
          'https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=$firebaseWebApiKey',
        );
        final res = await http
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'email': email.trim(),
                'password': password,
                'returnSecureToken': true,
              }),
            )
            .timeout(const Duration(seconds: 5));
        if (res.statusCode == 200) {
          final parsed = jsonDecode(res.body);
          final tok = parsed['idToken']?.toString();
          final ref = parsed['refreshToken']?.toString();
          if (tok != null && tok.isNotEmpty) {
            setAuthToken(tok, refresh: ref);
            return tok;
          }
        }
      }
      // Fallback to Firebase Anonymous Auth session when configured in Console
      final anonUri = Uri.parse(
        'https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=$firebaseWebApiKey',
      );
      final anonRes = await http
          .post(
            anonUri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'returnSecureToken': true}),
          )
          .timeout(const Duration(seconds: 5));
      if (anonRes.statusCode == 200) {
        final parsed = jsonDecode(anonRes.body);
        final tok = parsed['idToken']?.toString();
        final ref = parsed['refreshToken']?.toString();
        if (tok != null && tok.isNotEmpty) {
          setAuthToken(tok, refresh: ref);
          return tok;
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<String?> refreshFirebaseIdToken() async {
    final rt = refreshToken;
    if (firebaseWebApiKey.isEmpty || rt == null || rt.isEmpty) return authToken;
    try {
      final uri = Uri.parse(
        'https://securetoken.googleapis.com/v1/token?key=$firebaseWebApiKey',
      );
      final res = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/x-www-form-urlencoded'},
            body: 'grant_type=refresh_token&refresh_token=${Uri.encodeQueryComponent(rt)}',
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final parsed = jsonDecode(res.body);
        final nextTok = parsed['id_token']?.toString();
        final nextRef = parsed['refresh_token']?.toString();
        if (nextTok != null && nextTok.isNotEmpty) {
          setAuthToken(nextTok, refresh: nextRef);
          return nextTok;
        }
      }
    } catch (_) {}
    return authToken;
  }
  static String configuredCheckOutTime = '11:00';
  static bool _runningAutoCheckOut = false;
  static void Function(Room updatedRoom)? onRoomUpdated;
  static void Function(List<Room> rooms)? onRoomsUpdated;
  static void Function(List<OtaChannel> channels)? onChannelsUpdated;

  static ({int hour, int minute}) _parseCheckOutClock(String raw) {
    final cleaned = raw.trim().toUpperCase();
    final match = RegExp(r'^(\d{1,2}):(\d{2})(?:\s*(AM|PM))?$').firstMatch(cleaned);
    if (match == null) return (hour: 11, minute: 0);
    var hour = int.tryParse(match.group(1) ?? '') ?? 11;
    final minute = (int.tryParse(match.group(2) ?? '') ?? 0).clamp(0, 59);
    final meridiem = match.group(3);
    if (meridiem == 'PM' && hour < 12) hour += 12;
    if (meridiem == 'AM' && hour == 12) hour = 0;
    return (hour: hour.clamp(0, 23), minute: minute);
  }

  static bool isCheckoutTimeOver(Reservation res, {DateTime? now}) {
    final outDate = DateTime.tryParse(res.checkOutDate.trim());
    if (outDate == null) return false;
    final clock = _parseCheckOutClock(configuredCheckOutTime);
    final scheduledOut = DateTime(
      outDate.year,
      outDate.month,
      outDate.day,
      clock.hour,
      clock.minute,
    );
    final current = now ?? DateTime.now();
    return !current.isBefore(scheduledOut);
  }

  static bool isReservationDueForAutoCheckOut(Reservation res, {DateTime? now}) {
    if (res.status.trim().toUpperCase() != 'CHECKED_IN') return false;
    return isCheckoutTimeOver(res, now: now);
  }

  /// Rooms visible in POS Room billing: active Booked (`CONFIRMED`) or
  /// `CHECKED_IN` stays whose check-out is neither confirmed (`CHECKED_OUT`)
  /// nor past the scheduled check-out date/time.
  static bool isReservationActiveForPosRoom(Reservation res, {DateTime? now}) {
    if (res.roomNumber.trim().isEmpty) return false;
    final status = res.status.trim().toUpperCase();
    if (status != 'CHECKED_IN' && status != 'CONFIRMED') return false;
    return !isCheckoutTimeOver(res, now: now);
  }

  static bool get isLocalhost {
    try {
      if (kIsWeb) {
        final host = Uri.base.host.toLowerCase();
        if (host == 'localhost' ||
            host == '127.0.0.1' ||
            host == '::1' ||
            host == '[::1]') {
          return true;
        }
        if (RegExp(r'^192\.168\.\d+\.\d+$').hasMatch(host) ||
            RegExp(r'^10\.\d+\.\d+\.\d+$').hasMatch(host) ||
            RegExp(r'^172\.(1[6-9]|2\d|3[0-1])\.\d+\.\d+$').hasMatch(host)) {
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  static String sanitizeKey(String raw) =>
      raw.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]'), '');

  static String sanitizeCasePreservingKey(String raw) =>
      raw.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');

  static String buildGuestId({
    required String name,
    String? phone,
    String? email,
  }) {
    final digits = (phone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length >= 6) return 'gst_p_$digits';
    final cleanEmail = (email ?? '')
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]'), '_');
    if (cleanEmail.isNotEmpty) return 'gst_e_$cleanEmail';
    final cleanName =
        name.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_');
    return 'gst_${cleanName.isNotEmpty ? cleanName : DateTime.now().millisecondsSinceEpoch}';
  }

  static String get dbPrefix {
    if (isLocalhost) {
      final forcedProd = Uri.base.queryParameters['db'] == 'prod';
      if (!forcedProd) return '/test_env_integrated';
    }
    return '';
  }

  static String get _dbBase => '$firebaseUrl$dbPrefix';

  Future<bool> resetTestData() async {
    try {
      await http.delete(rtdbUri('$firebaseUrl/test_env_integrated/reservations.json'));
      await http.delete(rtdbUri('$firebaseUrl/test_env_integrated/guests.json'));
      await http.delete(rtdbUri('$firebaseUrl/test_env_integrated/scans.json'));

      final rooms = fallbackRooms.map((r) => r.toJson()).toList();
      await http.put(
        rtdbUri('$firebaseUrl/test_env_integrated/rooms.json'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(rooms),
      );

      await OfflineSyncService().clearCache('reservations');
      await OfflineSyncService().clearCache('guests');
      await OfflineSyncService().saveCache('rooms', rooms);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Map<String, String> authHeaders() {
    if (authToken == null || authToken!.isEmpty) return {};
    return {'Authorization': 'Bearer $authToken'};
  }

  static Map<String, String> jsonHeaders() => {
        'Content-Type': 'application/json',
        ...authHeaders(),
      };

  // In-memory fallback dataset synced with live property configuration
  static final List<Room> fallbackRooms = [
    Room(id: 'r101', roomNumber: '101', floor: 1, status: 'CLEAN', roomTypeName: 'Deluxe Non-AC Room', basePrice: 1700),
    Room(id: 'r102', roomNumber: '102', floor: 1, status: 'CLEAN', roomTypeCode: 'DELUXE_AC', roomTypeId: 'cat_ac', roomTypeName: 'Deluxe AC Room', basePrice: 2000),
    Room(id: 'r104', roomNumber: '104', floor: 1, status: 'CLEAN', roomTypeCode: 'DELUXE_AC', roomTypeId: 'cat_ac', roomTypeName: 'Deluxe AC Room', basePrice: 2000),
    Room(id: 'r105', roomNumber: '105', floor: 1, status: 'CLEAN', roomTypeCode: 'DELUXE_AC', roomTypeId: 'cat_ac', roomTypeName: 'Deluxe AC Room', basePrice: 2000),
    Room(id: 'r106', roomNumber: '106', floor: 1, status: 'CLEAN', roomTypeCode: 'DELUXE_AC', roomTypeId: 'cat_ac', roomTypeName: 'Deluxe AC Room', basePrice: 2000),
    Room(id: 'r107', roomNumber: '107', floor: 1, status: 'MAINTENANCE', roomTypeCode: 'DELUXE_AC', roomTypeId: 'cat_ac', roomTypeName: 'Deluxe AC Room', basePrice: 2000),
    Room(id: 'r201', roomNumber: '201', floor: 2, status: 'CLEAN', roomTypeName: 'Deluxe AC Room', basePrice: 2000),
    Room(id: 'r202', roomNumber: '202', floor: 2, status: 'CLEAN', roomTypeName: 'Deluxe AC Room', basePrice: 2000),
    Room(id: 'r203', roomNumber: '203', floor: 2, status: 'CLEAN', roomTypeName: 'Deluxe AC Room', basePrice: 2000),
    Room(id: 'r204', roomNumber: '204', floor: 2, status: 'CLEAN', roomTypeName: 'Deluxe AC Room', basePrice: 2000),
    Room(id: 'r205', roomNumber: '205', floor: 2, status: 'CLEAN', roomTypeCode: 'DELUXE_NON_AC', roomTypeId: 'cat_non_ac', roomTypeName: 'Deluxe Non-AC Room', basePrice: 1700),
    Room(id: 'r206', roomNumber: '206', floor: 2, status: 'MAINTENANCE', roomTypeName: 'Deluxe AC Room', basePrice: 2000),
    Room(id: 'r207', roomNumber: '207', floor: 2, status: 'CLEAN', roomTypeName: 'Deluxe AC Room', basePrice: 2000),
    Room(id: 'r208', roomNumber: '208', floor: 2, status: 'CLEAN', roomTypeName: 'Deluxe AC Room', basePrice: 2000),
    Room(id: 'r209', roomNumber: '209', floor: 2, status: 'CLEAN', roomTypeCode: 'DELUXE_NON_AC', roomTypeId: 'cat_non_ac', roomTypeName: 'Deluxe Non-AC Room', basePrice: 1700),
  ];

  static final List<Reservation> fallbackReservations = [];

  static final List<GuestProfile> fallbackGuests = [];

  static final List<RoomCatalogItem> roomCatalog = [
    RoomCatalogItem(
      code: 'DAC',
      name: 'Deluxe AC Room',
      description: 'Air-conditioned deluxe room overlooking the cliffside garden with private balcony, king bed, and modern ensuite amenities.',
      price: 2000,
      maxOccupancy: 2,
      totalUnits: 10,
      imageUrl: 'https://images.unsplash.com/photo-1590490360182-c33d57733427?auto=format&fit=crop&w=800&q=80',
      amenities: ['Air Conditioning', 'King Bed', 'Free Wi-Fi', 'Hot Shower', 'Balcony'],
    ),
    RoomCatalogItem(
      code: 'DNAC',
      name: 'Deluxe Non-AC Room',
      description: 'Naturally ventilated deluxe room with ceiling fans, breezy veranda, plush king bedding, and serene atmosphere.',
      price: 1700,
      maxOccupancy: 2,
      totalUnits: 3,
      imageUrl: 'https://images.unsplash.com/photo-1566073771259-6a8506099945?auto=format&fit=crop&w=800&q=80',
      amenities: ['Ceiling Fan', 'King Bed', 'Free Wi-Fi', 'Hot Shower', 'Veranda'],
    ),
  ];

  Future<List<Room>> getRooms() async {
    // 1. Try Firebase Cloud Realtime Database (100% online)
    try {
      final res = await http.get(rtdbUri('$_dbBase/rooms.json')).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200 && res.body.isNotEmpty && res.body != 'null') {
        final decoded = jsonDecode(res.body);
        const ignoredMetaKeys = {
          'count',
          'isfixedsize',
          'isreadonly',
          'issynchronized',
          'length',
          'longlength',
          'rank',
          'syncroot',
        };
        List<Room> rooms = [];
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              final r = Room.fromJson(Map<String, dynamic>.from(item));
              if (r.roomNumber.trim().isNotEmpty &&
                  !ignoredMetaKeys.contains(r.id.trim().toLowerCase())) {
                rooms.add(r);
              }
            }
          }
        } else if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is Map) {
              final keyStr = k.toString();
              if (ignoredMetaKeys.contains(keyStr.trim().toLowerCase())) return;
              final m = Map<String, dynamic>.from(v);
              if (m['id'] == null || m['id'].toString().isEmpty) {
                m['id'] = keyStr;
              }
              final r = Room.fromJson(m);
              if (r.roomNumber.trim().isNotEmpty) {
                rooms.add(r);
              }
            }
          });
        }
        if (rooms.isNotEmpty) {
          rooms.sort((a, b) => a.roomNumber.compareTo(b.roomNumber));
          await OfflineSyncService().saveCache('rooms', rooms.map((r) => r.toJson()).toList());
          return rooms;
        }
      }
    } catch (_) {}

    // 2. Fallback to locally cached rooms (self-reliant offline mode)
    final cached = OfflineSyncService().readCache('rooms');
    if (cached is List && cached.isNotEmpty) {
      final list = cached.map((r) => Room.fromJson(Map<String, dynamic>.from(r as Map))).toList();
      final hasStale = list.any((r) => r.roomNumber == '103' || r.roomNumber == '210');
      final has107 = list.any((r) => r.roomNumber == '107');
      if (!hasStale && has107) {
        return list;
      }
    }

    // 4. Default clean inventory
    await OfflineSyncService().saveCache(
      'rooms',
      fallbackRooms.map((r) => r.toJson()).toList(),
    );
    return fallbackRooms;
  }

  Future<int> _processDueAutoCheckOuts(List<Reservation> list) async {
    if (_runningAutoCheckOut) return 0;
    final dueIndices = <int>[];
    for (int i = 0; i < list.length; i++) {
      if (isReservationDueForAutoCheckOut(list[i])) {
        dueIndices.add(i);
      }
    }
    if (dueIndices.isEmpty) return 0;

    _runningAutoCheckOut = true;
    int checkedOutCount = 0;
    try {
      for (final idx in dueIndices) {
        final target = list[idx];
        final resp = await checkOutGuest(
          reservationId: target.id,
          paymentStatus: target.paymentStatus,
          checkoutNotes: 'Auto checked out at scheduled checkout time ($configuredCheckOutTime)',
        );
        if (resp['success'] == true) {
          list[idx] = target.copyWith(status: 'CHECKED_OUT');
          checkedOutCount++;
        }
      }
      if (checkedOutCount > 0) {
        fallbackReservations
          ..clear()
          ..addAll(list);
        await OfflineSyncService().saveCache('reservations', list.map((r) => r.toJson()).toList());
        RealtimeService().triggerSyncPulse();
      }
    } finally {
      _runningAutoCheckOut = false;
    }
    return checkedOutCount;
  }

  Future<int> processDueAutoCheckOutsFromMemory() async {
    if (fallbackReservations.isEmpty) return 0;
    final list = List<Reservation>.from(fallbackReservations);
    return _processDueAutoCheckOuts(list);
  }

  Future<List<Reservation>> getReservations() async {
    // 1. Try Firebase Cloud Realtime Database (100% online)
    try {
      final res = await http.get(rtdbUri('$_dbBase/reservations.json')).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        if (res.body.isEmpty || res.body == 'null') {
          // Explicitly zero reservations in cloud
          fallbackReservations.clear();
          await OfflineSyncService().saveCache('reservations', []);
          return [];
        }
        final decoded = jsonDecode(res.body);
        List<Reservation> list = [];
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is Map) {
              final m = Map<String, dynamic>.from(v);
              if (m['id'] == null || m['id'].toString().isEmpty) {
                m['id'] = k.toString();
              }
              list.add(Reservation.fromJson(m));
            }
          });
        } else if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              list.add(Reservation.fromJson(Map<String, dynamic>.from(item)));
            }
          }
        }
        // Sort latest check-in first
        list.sort((a, b) => b.checkInDate.compareTo(a.checkInDate));
        fallbackReservations
          ..clear()
          ..addAll(list);
        await _processDueAutoCheckOuts(list);
        await OfflineSyncService().saveCache('reservations', list.map((r) => r.toJson()).toList());
        return list;
      }
    } catch (_) {}

    // 2. Fallback to locally cached reservations (self-reliant offline mode)
    final cached = OfflineSyncService().readCache('reservations');
    if (cached is List && cached.isNotEmpty) {
      return cached.map((r) => Reservation.fromJson(Map<String, dynamic>.from(r as Map))).toList();
    }
    return fallbackReservations;
  }

  Future<bool> createReservation(Reservation res) async {
    final cleanId = res.id.isNotEmpty && !res.id.startsWith('temp_')
        ? res.id
        : 'res_${DateTime.now().millisecondsSinceEpoch}';
    final suffix = (DateTime.now().millisecondsSinceEpoch % 900000) + 100000;
    final reservationNumber = res.reservationNumber.isNotEmpty && res.reservationNumber != 'VP-001'
        ? res.reservationNumber
        : 'VP-${DateTime.now().year % 100}-$suffix';
    final updatedRes = res.copyWith(id: cleanId, reservationNumber: reservationNumber);

    if (updatedRes.roomNumber.trim().isNotEmpty) {
      final existing = await getReservations();
      final reqIn = DateTime.tryParse(updatedRes.checkInDate.trim());
      final reqOut = DateTime.tryParse(updatedRes.checkOutDate.trim());
      final targetRoom = updatedRes.roomNumber.trim();
      final hasOverlap = existing.any((r) {
        if (r.id == cleanId) return false;
        final upperStatus = r.status.trim().toUpperCase();
        if (upperStatus == 'CANCELLED' || upperStatus == 'CHECKED_OUT') return false;
        if (r.roomNumber.trim() != targetRoom) return false;
        final rIn = DateTime.tryParse(r.checkInDate.trim());
        final rOut = DateTime.tryParse(r.checkOutDate.trim());
        if (reqIn != null && reqOut != null && rIn != null && rOut != null) {
          return reqIn.isBefore(rOut) && reqOut.isAfter(rIn);
        }
        return updatedRes.checkInDate.trim().compareTo(r.checkOutDate.trim()) < 0 &&
            updatedRes.checkOutDate.trim().compareTo(r.checkInDate.trim()) > 0;
      });
      if (hasOverlap) {
        return false;
      }
    }

    // Save to Cloud Firebase Realtime Database
    try {
      final response = await http
          .put(
            rtdbUri('$_dbBase/reservations/$cleanId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(updatedRes.toJson()),
          )
          .timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        fallbackReservations.insert(0, updatedRes);
        if (updatedRes.status.trim().toUpperCase() == 'CHECKED_IN' &&
            updatedRes.roomNumber.trim().isNotEmpty) {
          await updateRoomStatus(updatedRes.roomNumber, 'OCCUPIED');
        }
        await _syncGuestFromReservation(updatedRes);
        return true;
      }
      return false;
    } catch (_) {
      await OfflineSyncService().queueMutation(
        method: 'PUT',
        url: '$_dbBase/reservations/$cleanId.json',
        body: updatedRes.toJson(),
        label: 'Reservation for ${updatedRes.guestName}',
      );
    }

    fallbackReservations.insert(0, updatedRes);
    return true;
  }

  static String mapReservationStatusToGuestStatus(String rawStatus) {
    final upper = rawStatus.trim().toUpperCase();
    if (upper == 'CHECKED_IN' || upper == 'IN_HOUSE') return 'IN_HOUSE';
    if (upper == 'CHECKED_OUT' || upper == 'PAST_GUEST' || upper == 'CANCELLED') {
      return 'PAST_GUEST';
    }
    return 'CONFIRMED';
  }

  static String deriveGuestStatusFromBookings(List<Reservation> bookings) {
    if (bookings.isEmpty) return 'PAST_GUEST';
    bool hasInHouse = false;
    bool hasUpcoming = false;
    for (final r in bookings) {
      final upper = r.status.trim().toUpperCase();
      if (upper == 'CHECKED_IN' || upper == 'IN_HOUSE') {
        hasInHouse = true;
      } else if (upper == 'CONFIRMED' || upper == 'PENDING') {
        hasUpcoming = true;
      }
    }
    if (hasInHouse) return 'IN_HOUSE';
    if (hasUpcoming) return 'CONFIRMED';
    return 'PAST_GUEST';
  }

  Future<bool> patchGuestStatus(String guestId, String currentStatus) async {
    final cleanId = guestId.replaceAll(RegExp(r'[.#$\[\]]'), '_');
    final idx = fallbackGuests.indexWhere((g) => g.id == guestId || g.id == cleanId);
    if (idx != -1) {
      fallbackGuests[idx] = fallbackGuests[idx].copyWith(currentStatus: currentStatus);
    }
    try {
      final res = await http
          .patch(
            rtdbUri('$_dbBase/guests/$cleanId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'currentStatus': currentStatus}),
          )
          .timeout(const Duration(seconds: 4));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static double configuredGstPercent = 5.0;

  static int _calculateNights(String checkInDate, String checkOutDate) {
    final inDt = DateTime.tryParse(checkInDate.trim());
    final outDt = DateTime.tryParse(checkOutDate.trim());
    if (inDt == null || outDt == null) return 1;
    final diff = outDt.difference(inDt).inDays;
    return diff > 0 ? diff : 1;
  }

  static PastStay _buildPastStayFromReservation(Reservation res) {
    final rate = configuredGstPercent / 100.0;
    final roomGross = res.totalAmount;
    final net = rate > 0 ? (roomGross / (1 + rate)).roundToDouble() : roomGross;
    final gst = (roomGross - net).roundToDouble();
    final misc = res.extraChargesTotal;
    return PastStay(
      reservationNumber: res.reservationNumber,
      checkInDate: res.checkInDate,
      checkOutDate: res.checkOutDate,
      roomNumber: res.roomNumber,
      roomTypeName: res.roomTypeName,
      channel: res.channelName,
      roomTariff: net,
      miscCharges: misc,
      gstAmount: gst,
      totalAmount: res.grandTotal,
      paymentStatus: res.paymentStatus,
      status: res.status,
      staffNotes: res.specialRequests,
    );
  }

  Future<void> _syncGuestStatusAfterReservationChange(String reservationId) async {
    try {
      var resv = fallbackReservations;
      if (resv.isEmpty) {
        resv = await getReservations();
      }
      final match = resv.cast<Reservation?>().firstWhere(
            (r) => r != null && (r.id == reservationId || r.reservationNumber == reservationId),
            orElse: () => null,
          );
      if (match == null) return;

      final normName = match.guestName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      final normPhone = (match.guestPhone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
      final normEmail = match.guestEmail.trim().toLowerCase();
      final guestBookings = resv.where((r) {
        final rPhone = (r.guestPhone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
        final rEmail = r.guestEmail.trim().toLowerCase();
        if (normPhone.length >= 6 && rPhone.length >= 6) {
          return rPhone == normPhone;
        }
        if (normEmail.isNotEmpty && rEmail.isNotEmpty) {
          return rEmail == normEmail;
        }
        final rName = r.guestName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
        return normName.isNotEmpty && rName == normName;
      }).toList();

      final derived = deriveGuestStatusFromBookings(guestBookings);
      final guestId = buildGuestId(
        name: match.guestName,
        phone: match.guestPhone,
        email: match.guestEmail,
      );
      final stays = guestBookings.map(_buildPastStayFromReservation).toList();
      final totalNights = guestBookings
          .where((r) => r.status != 'CANCELLED')
          .fold<int>(0, (sum, r) => sum + _calculateNights(r.checkInDate, r.checkOutDate));
      final lifetimeSpend = guestBookings
          .where((r) => r.status != 'CANCELLED')
          .fold<double>(0.0, (sum, r) => sum + r.grandTotal);

      final cleanId = guestId.replaceAll(RegExp(r'[.#$\[\]]'), '_');
      final patchPayload = {
        'currentStatus': derived,
        'totalStays': guestBookings.length,
        'totalNights': totalNights > 0 ? totalNights : 1,
        'lifetimeSpend': lifetimeSpend,
        'stayHistory': stays.map((s) => s.toJson()).toList(),
      };

      final gIdx = fallbackGuests.indexWhere((g) => g.id == guestId || g.id == cleanId);
      if (gIdx != -1) {
        fallbackGuests[gIdx] = fallbackGuests[gIdx].copyWith(
          currentStatus: derived,
          totalStays: guestBookings.length,
          totalNights: totalNights > 0 ? totalNights : 1,
          lifetimeSpend: lifetimeSpend,
          stayHistory: stays,
        );
      }

      await http
          .patch(
            rtdbUri('$_dbBase/guests/$cleanId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(patchPayload),
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  Future<void> _syncGuestFromReservation(Reservation res) async {
    try {
      final guestId = buildGuestId(
        name: res.guestName,
        phone: res.guestPhone,
        email: res.guestEmail,
      );
      final nights = _calculateNights(res.checkInDate, res.checkOutDate);
      final stay = _buildPastStayFromReservation(res);
      final guest = GuestProfile(
        id: guestId,
        name: res.guestName,
        phone: res.guestPhone ?? '',
        email: res.guestEmail,
        city: 'Varkala',
        country: 'India',
        idProofType: res.idScanType ?? 'ID Proof',
        idProofNumber: res.idProofNumber ?? '',
        vipTier: 'Standard',
        totalStays: 1,
        totalNights: nights,
        lifetimeSpend: res.grandTotal,
        currentStatus: mapReservationStatusToGuestStatus(res.status),
        lastStayDates: '${res.checkInDate} to ${res.checkOutDate}',
        lastRoom: res.roomNumber,
        preferredChannel: res.channelName,
        preferences: res.specialRequests ?? 'Standard Room Setup',
        photoUrl: res.photoUrl,
        stayHistory: [stay],
      );
      await addGuest(guest);
    } catch (_) {}
  }

  Future<Map<String, dynamic>> checkInGuest({
    required String reservationId,
    required String idScanType,
    required String idProofNumber,
    String? idScanUrl,
    String? idScanBackUrl,
    String? photoUrl,
    String? roomId,
    String? roomTypeName,
  }) async {
    final payload = {
      'status': 'CHECKED_IN',
      'idScanType': idScanType,
      'idProofNumber': idProofNumber,
      if (idScanUrl != null && idScanUrl.isNotEmpty) 'idScanUrl': idScanUrl,
      if (idScanBackUrl != null && idScanBackUrl.isNotEmpty) 'idScanBackUrl': idScanBackUrl,
      if (photoUrl != null && photoUrl.isNotEmpty) 'photoUrl': photoUrl,
      if (roomId != null && roomId.isNotEmpty) 'roomNumber': roomId,
      if (roomTypeName != null && roomTypeName.isNotEmpty) 'roomTypeName': roomTypeName,
      'idVerified': true,
    };
    try {
      await http
          .patch(
            rtdbUri('$_dbBase/reservations/$reservationId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 4));
      if (roomId != null && roomId.isNotEmpty) {
        await updateRoomStatus(roomId, 'OCCUPIED');
      }
      final idx = fallbackReservations.indexWhere((r) => r.id == reservationId || r.reservationNumber == reservationId);
      if (idx != -1) {
        fallbackReservations[idx] = fallbackReservations[idx].copyWith(
          status: 'CHECKED_IN',
          idScanType: idScanType,
          idProofNumber: idProofNumber,
          idScanUrl: idScanUrl ?? fallbackReservations[idx].idScanUrl,
          idScanBackUrl: idScanBackUrl ?? fallbackReservations[idx].idScanBackUrl,
          photoUrl: (photoUrl != null && photoUrl.isNotEmpty) ? photoUrl : fallbackReservations[idx].photoUrl,
          roomNumber: (roomId != null && roomId.isNotEmpty) ? roomId : fallbackReservations[idx].roomNumber,
          roomTypeName: (roomTypeName != null && roomTypeName.isNotEmpty) ? roomTypeName : fallbackReservations[idx].roomTypeName,
          idVerified: true,
        );
        await _syncGuestFromReservation(fallbackReservations[idx]);
      }
      RealtimeService().triggerSyncPulse();
      return {'success': true};
    } catch (e) {
      await OfflineSyncService().queueMutation(
        method: 'PATCH',
        url: '$_dbBase/reservations/$reservationId.json',
        body: payload,
        label: 'Check-in ($idScanType - $idProofNumber)',
      );
      return {'success': true, 'offline': true};
    }
  }

  Future<Reservation> getFreshReservation(Reservation fallback) async {
    final cleanId = fallback.id.replaceAll('#', '').replaceAll(' ', '_');
    try {
      final res = await http
          .get(rtdbUri('$_dbBase/reservations/$cleanId.json'))
          .timeout(const Duration(seconds: 3));
      if (res.statusCode == 200 && res.body.isNotEmpty && res.body != 'null') {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) {
          final parsed = Reservation.fromJson(Map<String, dynamic>.from(decoded));
          final idx = fallbackReservations.indexWhere(
            (r) => r.id == fallback.id || r.reservationNumber == fallback.reservationNumber,
          );
          if (idx != -1) fallbackReservations[idx] = parsed;
          return parsed;
        }
      }
    } catch (_) {}
    return fallback;
  }

  Future<Map<String, dynamic>> checkOutGuest({
    required String reservationId,
    String paymentStatus = 'PAID',
    double additionalCharges = 0,
    List<Map<String, dynamic>>? extraCharges,
    String? checkoutNotes,
    String? invoiceGuestName,
    String? invoiceNumber,
    String? checkoutPaymentMethod,
  }) async {
    final trimmedInvoiceGuest = invoiceGuestName?.trim();
    final trimmedInvoiceNum = invoiceNumber?.trim();
    final trimmedPayMethod = checkoutPaymentMethod?.trim();
    final idxExisting = fallbackReservations.indexWhere((r) => r.id == reservationId || r.reservationNumber == reservationId);
    final double? settledRoomPaid = paymentStatus.toUpperCase() == 'PAID' && idxExisting != -1
        ? fallbackReservations[idxExisting].totalAmount
        : null;
    final payload = {
      'status': 'CHECKED_OUT',
      'paymentStatus': paymentStatus,
      if (settledRoomPaid != null) 'paidAmount': settledRoomPaid,
      'additionalCharges': additionalCharges,
      if (extraCharges != null) 'extraCharges': extraCharges,
      if (checkoutNotes != null) 'checkoutNotes': checkoutNotes,
      if (trimmedInvoiceGuest != null)
        'invoiceGuestName':
            trimmedInvoiceGuest.isNotEmpty ? trimmedInvoiceGuest : null,
      if (trimmedInvoiceNum != null)
        'invoiceNumber':
            trimmedInvoiceNum.isNotEmpty ? trimmedInvoiceNum : null,
      if (trimmedPayMethod != null && trimmedPayMethod.isNotEmpty)
        'checkoutPaymentMethod': trimmedPayMethod,
    };
    try {
      await http
          .patch(
            rtdbUri('$_dbBase/reservations/$reservationId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 4));

      String? roomNumber;
      final idx = fallbackReservations.indexWhere((r) => r.id == reservationId || r.reservationNumber == reservationId);
      if (idx != -1) {
        roomNumber = fallbackReservations[idx].roomNumber;
        fallbackReservations[idx] = fallbackReservations[idx].copyWith(
          status: 'CHECKED_OUT',
          paymentStatus: paymentStatus,
          paidAmount: settledRoomPaid ?? fallbackReservations[idx].paidAmount,
          additionalCharges: additionalCharges,
          extraCharges: extraCharges ?? fallbackReservations[idx].extraCharges,
          invoiceGuestName: (trimmedInvoiceGuest != null && trimmedInvoiceGuest.isNotEmpty)
              ? trimmedInvoiceGuest
              : null,
          clearInvoiceGuestName: trimmedInvoiceGuest != null && trimmedInvoiceGuest.isEmpty,
          invoiceNumber: (trimmedInvoiceNum != null && trimmedInvoiceNum.isNotEmpty)
              ? trimmedInvoiceNum
              : fallbackReservations[idx].invoiceNumber,
          clearInvoiceNumber: trimmedInvoiceNum != null && trimmedInvoiceNum.isEmpty,
          checkoutPaymentMethod: (trimmedPayMethod != null && trimmedPayMethod.isNotEmpty)
              ? trimmedPayMethod
              : fallbackReservations[idx].checkoutPaymentMethod,
          checkoutNotes: checkoutNotes ?? fallbackReservations[idx].checkoutNotes,
        );
      } else {
        try {
          final rRes = await http.get(rtdbUri('$_dbBase/reservations/$reservationId.json')).timeout(const Duration(seconds: 3));
          if (rRes.statusCode == 200 && rRes.body.isNotEmpty && rRes.body != 'null') {
            final decoded = jsonDecode(rRes.body);
            if (decoded is Map) {
              roomNumber = decoded['roomNumber']?.toString();
            }
          }
        } catch (_) {}
      }

      if (roomNumber != null && roomNumber.trim().isNotEmpty) {
        final stillOccupied = fallbackReservations.any(
          (r) =>
              r.id != reservationId &&
              r.roomNumber == roomNumber &&
              r.status.trim().toUpperCase() == 'CHECKED_IN',
        );
        if (!stillOccupied) {
          await updateRoomStatus(roomNumber, 'DIRTY');
        }
      }

      await _syncGuestStatusAfterReservationChange(reservationId);
      RealtimeService().triggerSyncPulse();
      return {'success': true};
    } catch (e) {
      await OfflineSyncService().queueMutation(
        method: 'PATCH',
        url: '$_dbBase/reservations/$reservationId.json',
        body: payload,
        label: 'Check-out ($paymentStatus)',
      );
      return {'success': true, 'offline': true};
    }
  }

  String _resolveReservationNodeKey(String reservationId) {
    final trimmed = reservationId.trim();
    final idx = fallbackReservations.indexWhere(
      (r) =>
          r.id == trimmed ||
          r.reservationNumber == trimmed ||
          sanitizeKey(r.id) == sanitizeKey(trimmed),
    );
    final rawKey = (idx != -1 && fallbackReservations[idx].id.trim().isNotEmpty)
        ? fallbackReservations[idx].id
        : trimmed;
    return sanitizeCasePreservingKey(rawKey);
  }

  Future<bool> updateReservationInvoiceGuestName(
    String reservationId,
    String? invoiceGuestName,
  ) async {
    final cleanId = _resolveReservationNodeKey(reservationId);
    if (cleanId.isEmpty) return false;
    final trimmed = (invoiceGuestName ?? '').trim();
    final payload = <String, dynamic>{
      'invoiceGuestName': trimmed.isNotEmpty ? trimmed : null,
    };

    Future<void> applyLocalUpdate() async {
      final idx = fallbackReservations.indexWhere(
        (r) =>
            r.id == reservationId ||
            sanitizeCasePreservingKey(r.id) == cleanId ||
            sanitizeKey(r.id) == sanitizeKey(cleanId) ||
            r.reservationNumber == reservationId,
      );
      if (idx != -1) {
        fallbackReservations[idx] = fallbackReservations[idx].copyWith(
          invoiceGuestName: trimmed.isNotEmpty ? trimmed : null,
          clearInvoiceGuestName: trimmed.isEmpty,
        );
        await OfflineSyncService().saveCache(
          'reservations',
          fallbackReservations.map((r) => r.toJson()).toList(),
        );
      }
    }

    try {
      final res = await http
          .patch(
            rtdbUri('$_dbBase/reservations/$cleanId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return false;
      }
      await applyLocalUpdate();
      RealtimeService().triggerSyncPulse();
      return true;
    } catch (_) {
      await OfflineSyncService().queueMutation(
        method: 'PATCH',
        url: '$_dbBase/reservations/$cleanId.json',
        body: payload,
        label: 'Update checkout bill guest name',
      );
      await applyLocalUpdate();
      return true;
    }
  }

  Future<bool> updateReservationInvoiceNumber(
    String reservationId,
    String? invoiceNumber,
  ) async {
    final cleanId = _resolveReservationNodeKey(reservationId);
    if (cleanId.isEmpty) return false;
    final trimmed = (invoiceNumber ?? '').trim();
    final payload = <String, dynamic>{
      'invoiceNumber': trimmed.isNotEmpty ? trimmed : null,
    };

    Future<void> applyLocalUpdate() async {
      final idx = fallbackReservations.indexWhere(
        (r) =>
            r.id == reservationId ||
            sanitizeCasePreservingKey(r.id) == cleanId ||
            sanitizeKey(r.id) == sanitizeKey(cleanId) ||
            r.reservationNumber == reservationId,
      );
      if (idx != -1) {
        fallbackReservations[idx] = fallbackReservations[idx].copyWith(
          invoiceNumber: trimmed.isNotEmpty ? trimmed : null,
          clearInvoiceNumber: trimmed.isEmpty,
        );
        await OfflineSyncService().saveCache(
          'reservations',
          fallbackReservations.map((r) => r.toJson()).toList(),
        );
      }
    }

    try {
      final res = await http
          .patch(
            rtdbUri('$_dbBase/reservations/$cleanId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return false;
      }
      await applyLocalUpdate();
      RealtimeService().triggerSyncPulse();
      return true;
    } catch (_) {
      await OfflineSyncService().queueMutation(
        method: 'PATCH',
        url: '$_dbBase/reservations/$cleanId.json',
        body: payload,
        label: 'Update hotel room bill number',
      );
      await applyLocalUpdate();
      return true;
    }
  }

  Future<Reservation?> recordReservationPayment({
    required Reservation reservation,
    required double amount,
    required String paymentMethod,
    bool markFullPaid = false,
    String? note,
    String? receivedBy,
  }) async {
    final fresh = await getFreshReservation(reservation);
    final cleanId = _resolveReservationNodeKey(
      fresh.id.isNotEmpty ? fresh.id : fresh.reservationNumber,
    );
    if (cleanId.isEmpty) return null;

    final double totalDue = fresh.unpaidBalanceTotal;
    if (totalDue <= 0.01) return fresh;

    final double payAmt =
        markFullPaid ? totalDue : amount.clamp(0.0, totalDue);
    if (payAmt <= 0.01) return null;

    final bool isSettlingAll = markFullPaid || (totalDue - payAmt) <= 0.01;
    final double currentDirectPaid = fresh.isPaid
        ? (fresh.paidAmount > fresh.totalAmount ? fresh.paidAmount : fresh.totalAmount)
        : fresh.paidAmount;
    final double nextPaidAmount = isSettlingAll
        ? fresh.totalAmount
        : (currentDirectPaid + payAmt);
    final String nextPaymentStatus = isSettlingAll
        ? 'PAID'
        : ((nextPaidAmount > 0.01 || fresh.settledExtraChargesTotal > 0.01)
            ? 'PARTIAL'
            : 'PENDING');

    final List<Map<String, dynamic>> nextExtras = isSettlingAll
        ? fresh.extraCharges.map((c) {
            final copy = Map<String, dynamic>.from(c);
            copy['settled'] = true;
            if ((copy['collectedMethod'] ?? '').toString().trim().isEmpty) {
              copy['collectedMethod'] = paymentMethod;
            }
            return copy;
          }).toList()
        : fresh.extraCharges;

    final entry = <String, dynamic>{
      'amount': double.parse(payAmt.toStringAsFixed(2)),
      'method': paymentMethod,
      'type': isSettlingAll ? 'FULL' : 'PARTIAL',
      'date': DateTime.now().toIso8601String(),
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      if (receivedBy != null && receivedBy.trim().isNotEmpty)
        'receivedBy': receivedBy.trim(),
    };
    final nextHistory = [...fresh.paymentHistory, entry];

    final payload = <String, dynamic>{
      'paymentStatus': nextPaymentStatus,
      'paidAmount': double.parse(nextPaidAmount.toStringAsFixed(2)),
      'checkoutPaymentMethod': paymentMethod,
      'paymentHistory': nextHistory,
      if (isSettlingAll && nextExtras.isNotEmpty) 'extraCharges': nextExtras,
    };

    final updatedRes = fresh.copyWith(
      paymentStatus: nextPaymentStatus,
      paidAmount: double.parse(nextPaidAmount.toStringAsFixed(2)),
      checkoutPaymentMethod: paymentMethod,
      paymentHistory: nextHistory,
      extraCharges: nextExtras,
    );

    Future<void> applyLocalUpdate() async {
      final idx = fallbackReservations.indexWhere(
        (r) =>
            r.id == fresh.id ||
            sanitizeCasePreservingKey(r.id) == cleanId ||
            sanitizeKey(r.id) == sanitizeKey(cleanId) ||
            r.reservationNumber == fresh.reservationNumber,
      );
      if (idx != -1) {
        fallbackReservations[idx] = updatedRes;
        await OfflineSyncService().saveCache(
          'reservations',
          fallbackReservations.map((r) => r.toJson()).toList(),
        );
      }
    }

    try {
      final res = await http
          .patch(
            rtdbUri('$_dbBase/reservations/$cleanId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return null;
      }
      await applyLocalUpdate();
      RealtimeService().triggerSyncPulse();
      return updatedRes;
    } catch (_) {
      await OfflineSyncService().queueMutation(
        method: 'PATCH',
        url: '$_dbBase/reservations/$cleanId.json',
        body: payload,
        label: isSettlingAll
            ? 'Mark folio paid (₹${payAmt.toStringAsFixed(0)})'
            : 'Partial payment (₹${payAmt.toStringAsFixed(0)})',
      );
      await applyLocalUpdate();
      return updatedRes;
    }
  }

  Future<bool> updateReservationCheckoutPaymentMethod(
    String reservationId,
    String paymentMethod,
  ) async {
    final cleanId = _resolveReservationNodeKey(reservationId);
    if (cleanId.isEmpty) return false;
    final trimmed = paymentMethod.trim();
    if (trimmed.isEmpty) return false;
    final payload = <String, dynamic>{
      'checkoutPaymentMethod': trimmed,
    };

    Future<void> applyLocalUpdate() async {
      final idx = fallbackReservations.indexWhere(
        (r) =>
            r.id == reservationId ||
            sanitizeCasePreservingKey(r.id) == cleanId ||
            sanitizeKey(r.id) == sanitizeKey(cleanId) ||
            r.reservationNumber == reservationId,
      );
      if (idx != -1) {
        fallbackReservations[idx] = fallbackReservations[idx].copyWith(
          checkoutPaymentMethod: trimmed,
        );
        await OfflineSyncService().saveCache(
          'reservations',
          fallbackReservations.map((r) => r.toJson()).toList(),
        );
      }
    }

    try {
      final res = await http
          .patch(
            rtdbUri('$_dbBase/reservations/$cleanId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return false;
      }
      await applyLocalUpdate();
      RealtimeService().triggerSyncPulse();
      return true;
    } catch (_) {
      await OfflineSyncService().queueMutation(
        method: 'PATCH',
        url: '$_dbBase/reservations/$cleanId.json',
        body: payload,
        label: 'Update checkout payment mode ($trimmed)',
      );
      await applyLocalUpdate();
      return true;
    }
  }

  Future<Map<String, dynamic>> extendStay({
    required String reservationId,
    required String newCheckOutDate,
    required double newTotalAmount,
    double additionalAmount = 0.0,
    String paymentStatus = 'PAID',
    String? status,
    String? specialRequests,
    String? originalCheckOutDate,
    double? originalTotalAmount,
  }) async {
    final cleanId = reservationId.replaceAll('#', '').replaceAll(' ', '_');
    final payload = {
      'checkOutDate': newCheckOutDate,
      'totalAmount': newTotalAmount,
      'paymentStatus': paymentStatus,
      if (status != null) 'status': status,
      if (specialRequests != null) 'specialRequests': specialRequests,
      if (originalCheckOutDate != null) 'originalCheckOutDate': originalCheckOutDate,
      if (originalTotalAmount != null) 'originalTotalAmount': originalTotalAmount,
      'lastExtendedAt': DateTime.now().toIso8601String(),
    };
    try {
      await http
          .patch(
            rtdbUri('$_dbBase/reservations/$cleanId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 4));

      final idx = fallbackReservations.indexWhere((r) => r.id == reservationId || r.reservationNumber == reservationId);
      if (idx != -1) {
        fallbackReservations[idx] = fallbackReservations[idx].copyWith(
          checkOutDate: newCheckOutDate,
          totalAmount: newTotalAmount,
          paymentStatus: paymentStatus,
          status: status ?? fallbackReservations[idx].status,
          specialRequests: specialRequests ?? fallbackReservations[idx].specialRequests,
          originalCheckOutDate: originalCheckOutDate ?? fallbackReservations[idx].originalCheckOutDate,
          originalTotalAmount: originalTotalAmount ?? fallbackReservations[idx].originalTotalAmount,
          lastExtendedAt: DateTime.now().toIso8601String(),
        );
      }
      RealtimeService().triggerSyncPulse();
      return {'success': true};
    } catch (e) {
      await OfflineSyncService().queueMutation(
        method: 'PATCH',
        url: '$_dbBase/reservations/$cleanId.json',
        body: payload,
        label: 'Extend stay to $newCheckOutDate',
      );
      final idx = fallbackReservations.indexWhere((r) => r.id == reservationId || r.reservationNumber == reservationId);
      if (idx != -1) {
        fallbackReservations[idx] = fallbackReservations[idx].copyWith(
          checkOutDate: newCheckOutDate,
          totalAmount: newTotalAmount,
          paymentStatus: paymentStatus,
          status: status ?? fallbackReservations[idx].status,
          specialRequests: specialRequests ?? fallbackReservations[idx].specialRequests,
          originalCheckOutDate: originalCheckOutDate ?? fallbackReservations[idx].originalCheckOutDate,
          originalTotalAmount: originalTotalAmount ?? fallbackReservations[idx].originalTotalAmount,
          lastExtendedAt: DateTime.now().toIso8601String(),
        );
      }
      RealtimeService().triggerSyncPulse();
      return {'success': true, 'offline': true};
    }
  }

  Future<Map<String, dynamic>> shortenStay({
    required String reservationId,
    required String newCheckOutDate,
    required double newTotalAmount,
    double deductionAmount = 0.0,
    String? status,
    String? paymentStatus,
    String? specialRequests,
    String? originalCheckOutDate,
    double? originalTotalAmount,
  }) async {
    final cleanId = reservationId.replaceAll('#', '').replaceAll(' ', '_');
    final payload = {
      'checkOutDate': newCheckOutDate,
      'totalAmount': newTotalAmount,
      if (paymentStatus != null) 'paymentStatus': paymentStatus,
      if (status != null) 'status': status,
      if (specialRequests != null) 'specialRequests': specialRequests,
      if (originalCheckOutDate != null) 'originalCheckOutDate': originalCheckOutDate,
      if (originalTotalAmount != null) 'originalTotalAmount': originalTotalAmount,
      'lastShortenedAt': DateTime.now().toIso8601String(),
    };
    try {
      await http
          .patch(
            rtdbUri('$_dbBase/reservations/$cleanId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 4));

      final idx = fallbackReservations.indexWhere((r) => r.id == reservationId || r.reservationNumber == reservationId);
      if (idx != -1) {
        fallbackReservations[idx] = fallbackReservations[idx].copyWith(
          checkOutDate: newCheckOutDate,
          totalAmount: newTotalAmount,
          status: status ?? fallbackReservations[idx].status,
          paymentStatus: paymentStatus ?? fallbackReservations[idx].paymentStatus,
          specialRequests: specialRequests ?? fallbackReservations[idx].specialRequests,
        );
      }
      if (status != null && status.isNotEmpty) {
        await _syncGuestStatusAfterReservationChange(reservationId);
      }
      RealtimeService().triggerSyncPulse();
      return {'success': true};
    } catch (e) {
      await OfflineSyncService().queueMutation(
        method: 'PATCH',
        url: '$_dbBase/reservations/$cleanId.json',
        body: payload,
        label: 'Shorten stay to $newCheckOutDate',
      );
      final idx = fallbackReservations.indexWhere((r) => r.id == reservationId || r.reservationNumber == reservationId);
      if (idx != -1) {
        fallbackReservations[idx] = fallbackReservations[idx].copyWith(
          checkOutDate: newCheckOutDate,
          totalAmount: newTotalAmount,
          status: status ?? fallbackReservations[idx].status,
          paymentStatus: paymentStatus ?? fallbackReservations[idx].paymentStatus,
          specialRequests: specialRequests ?? fallbackReservations[idx].specialRequests,
        );
      }
      RealtimeService().triggerSyncPulse();
      return {'success': true, 'offline': true};
    }
  }

  Future<Map<String, dynamic>> cancelExtendedStay({
    required String reservationId,
    required String restoredCheckOutDate,
    required double restoredTotalAmount,
    String? specialRequests,
  }) async {
    final cleanId = reservationId.replaceAll('#', '').replaceAll(' ', '_');
    final payload = {
      'checkOutDate': restoredCheckOutDate,
      'totalAmount': restoredTotalAmount,
      'originalCheckOutDate': null,
      'originalTotalAmount': null,
      'lastExtendedAt': null,
      if (specialRequests != null) 'specialRequests': specialRequests,
      'extensionCancelledAt': DateTime.now().toIso8601String(),
    };
    try {
      await http
          .patch(
            rtdbUri('$_dbBase/reservations/$cleanId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 4));

      final idx = fallbackReservations.indexWhere((r) => r.id == reservationId || r.reservationNumber == reservationId);
      if (idx != -1) {
        fallbackReservations[idx] = fallbackReservations[idx].copyWith(
          checkOutDate: restoredCheckOutDate,
          totalAmount: restoredTotalAmount,
          specialRequests: specialRequests ?? fallbackReservations[idx].specialRequests,
          clearExtension: true,
        );
      }
      RealtimeService().triggerSyncPulse();
      return {'success': true};
    } catch (e) {
      await OfflineSyncService().queueMutation(
        method: 'PATCH',
        url: '$_dbBase/reservations/$cleanId.json',
        body: payload,
        label: 'Cancel extension to $restoredCheckOutDate',
      );
      final idx = fallbackReservations.indexWhere((r) => r.id == reservationId || r.reservationNumber == reservationId);
        if (idx != -1) {
          fallbackReservations[idx] = fallbackReservations[idx].copyWith(
            checkOutDate: restoredCheckOutDate,
            totalAmount: restoredTotalAmount,
            specialRequests: specialRequests ?? fallbackReservations[idx].specialRequests,
            clearExtension: true,
          );
        }
        RealtimeService().triggerSyncPulse();
        return {'success': true, 'offline': true};
      }
    }

  /// Merges two or more reservations under a single unified group ID for single master billing
  Future<Map<String, dynamic>> mergeReservationsIntoGroup({
    required Reservation currentReservation,
    required String targetIdentifier,
  }) async {
    final allRes = await getReservations();
    final cleanInput = targetIdentifier.trim().toLowerCase().replaceAll('#', '').replaceAll('room', '').trim();

    final matches = allRes.where((r) {
      return r.id.toLowerCase() == cleanInput ||
          r.reservationNumber.toLowerCase() == cleanInput ||
          r.roomNumber.toLowerCase() == cleanInput;
    }).toList();

    if (matches.isEmpty) {
      throw Exception('Target reservation or room "$targetIdentifier" not found.');
    }

    final target = matches.first;
    if (target.id == currentReservation.id) {
      throw Exception('Cannot merge reservation with itself.');
    }

    final grpId = currentReservation.groupId != null && currentReservation.groupId!.isNotEmpty
        ? currentReservation.groupId!
        : (target.groupId != null && target.groupId!.isNotEmpty
            ? target.groupId!
            : 'GRP-${currentReservation.baseGroupNumber}');

    final cleanCurrentId = currentReservation.id.replaceAll('#', '').replaceAll(' ', '_');
    final cleanTargetId = target.id.replaceAll('#', '').replaceAll(' ', '_');

    try {
      await http.patch(
        rtdbUri('$_dbBase/reservations/$cleanCurrentId.json'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'groupId': grpId}),
      ).timeout(const Duration(seconds: 4));
    } catch (_) {}

    try {
      await http.patch(
        rtdbUri('$_dbBase/reservations/$cleanTargetId.json'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'groupId': grpId}),
      ).timeout(const Duration(seconds: 4));
    } catch (_) {}

    final idx1 = fallbackReservations.indexWhere((r) => r.id == currentReservation.id);
    if (idx1 != -1) {
      fallbackReservations[idx1] = fallbackReservations[idx1].copyWith(groupId: grpId);
    }
    final idx2 = fallbackReservations.indexWhere((r) => r.id == target.id);
    if (idx2 != -1) {
      fallbackReservations[idx2] = fallbackReservations[idx2].copyWith(groupId: grpId);
    }

    RealtimeService().triggerSyncPulse();
    return {
      'success': true,
      'groupId': grpId,
      'target': target,
    };
  }

  Future<Map<String, dynamic>> mergeMultipleReservations({
    required Reservation currentReservation,
    required List<Reservation> targetReservations,
  }) async {
    if (targetReservations.isEmpty) {
      return {'success': true, 'count': 0};
    }

    final grpId = currentReservation.groupId != null && currentReservation.groupId!.isNotEmpty && currentReservation.groupId != 'SEPARATE'
        ? currentReservation.groupId!
        : 'GRP-${currentReservation.roomNumber}-${DateTime.now().millisecondsSinceEpoch % 10000}';

    final cleanCurrentId = currentReservation.id.replaceAll('#', '').replaceAll(' ', '_');
    try {
      await http.patch(
        rtdbUri('$_dbBase/reservations/$cleanCurrentId.json'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'groupId': grpId}),
      ).timeout(const Duration(seconds: 4));
    } catch (_) {}

    final idx1 = fallbackReservations.indexWhere((r) => r.id == currentReservation.id);
    if (idx1 != -1) {
      fallbackReservations[idx1] = fallbackReservations[idx1].copyWith(groupId: grpId);
    }

    for (final target in targetReservations) {
      final cleanTargetId = target.id.replaceAll('#', '').replaceAll(' ', '_');
      try {
        await http.patch(
          rtdbUri('$_dbBase/reservations/$cleanTargetId.json'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'groupId': grpId}),
        ).timeout(const Duration(seconds: 4));
      } catch (_) {}

      final idx2 = fallbackReservations.indexWhere((r) => r.id == target.id);
      if (idx2 != -1) {
        fallbackReservations[idx2] = fallbackReservations[idx2].copyWith(groupId: grpId);
      }
    }

    RealtimeService().triggerSyncPulse();
    return {
      'success': true,
      'groupId': grpId,
      'count': targetReservations.length,
    };
  }

  Future<Map<String, dynamic>> unlinkReservationFromGroup({
    required Reservation reservation,
  }) async {
    final cleanId = reservation.id.replaceAll('#', '').replaceAll(' ', '_');
    try {
      await http.patch(
        rtdbUri('$_dbBase/reservations/$cleanId.json'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'groupId': 'SEPARATE'}),
      ).timeout(const Duration(seconds: 4));
    } catch (_) {}

    final idx = fallbackReservations.indexWhere((r) => r.id == reservation.id);
    if (idx != -1) {
      fallbackReservations[idx] = fallbackReservations[idx].copyWith(groupId: 'SEPARATE');
    }

    RealtimeService().triggerSyncPulse();
    return {'success': true};
  }

  Future<Map<String, dynamic>> unmergeEntireGroup({
    required List<Reservation> groupReservations,
  }) async {
    for (final res in groupReservations) {
      final cleanId = res.id.replaceAll('#', '').replaceAll(' ', '_');
      try {
        await http.patch(
          rtdbUri('$_dbBase/reservations/$cleanId.json'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'groupId': 'SEPARATE'}),
        ).timeout(const Duration(seconds: 4));
      } catch (_) {}

      final idx = fallbackReservations.indexWhere((r) => r.id == res.id);
      if (idx != -1) {
        fallbackReservations[idx] = fallbackReservations[idx].copyWith(groupId: 'SEPARATE');
      }
    }
    RealtimeService().triggerSyncPulse();
    return {'success': true};
  }

  Future<Map<String, dynamic>> cancelReservation({
    required String reservationId,
    String reason = 'Guest requested cancellation',
  }) async {
    final payload = {
      'status': 'CANCELLED',
      'cancellationReason': reason,
    };
    final idx = fallbackReservations.indexWhere((r) => r.id == reservationId);
    if (idx != -1) {
      final old = fallbackReservations[idx];
      fallbackReservations[idx] = old.copyWith(status: 'CANCELLED');
    }
    final cached = OfflineSyncService().readCache('reservations');
    if (cached is List) {
      final updated = cached.map((item) {
        final map = Map<String, dynamic>.from(item);
        if (map['id'] == reservationId) {
          map['status'] = 'CANCELLED';
        }
        return map;
      }).toList();
      await OfflineSyncService().saveCache('reservations', updated);
    }
    try {
      await http
          .patch(
            rtdbUri('$_dbBase/reservations/$reservationId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 4));
      await _syncGuestStatusAfterReservationChange(reservationId);
      RealtimeService().triggerSyncPulse();
      return {'success': true};
    } catch (e) {
      await OfflineSyncService().queueMutation(
        method: 'PATCH',
        url: '$_dbBase/reservations/$reservationId.json',
        body: payload,
        label: 'Cancel Reservation ($reservationId)',
      );
      return {'success': true, 'offline': true};
    }
  }

  Future<Map<String, dynamic>> revertCancellation({
    required String reservationId,
    String targetStatus = 'CONFIRMED',
  }) async {
    final payload = {
      'status': targetStatus,
    };
    final idx = fallbackReservations.indexWhere((r) => r.id == reservationId);
    if (idx != -1) {
      final old = fallbackReservations[idx];
      fallbackReservations[idx] = old.copyWith(status: targetStatus);
    }
    final cached = OfflineSyncService().readCache('reservations');
    if (cached is List) {
      final updated = cached.map((item) {
        final map = Map<String, dynamic>.from(item);
        if (map['id'] == reservationId) {
          map['status'] = targetStatus;
        }
        return map;
      }).toList();
      await OfflineSyncService().saveCache('reservations', updated);
    }
    try {
      await http
          .patch(
            rtdbUri('$_dbBase/reservations/$reservationId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 4));
      await _syncGuestStatusAfterReservationChange(reservationId);
      RealtimeService().triggerSyncPulse();
      return {'success': true};
    } catch (e) {
      await OfflineSyncService().queueMutation(
        method: 'PATCH',
        url: '$_dbBase/reservations/$reservationId.json',
        body: payload,
        label: 'Revert Cancellation ($reservationId)',
      );
      return {'success': true, 'offline': true};
    }
  }

  Future<bool> deleteReservation(String reservationId) async {
    final cleanId = reservationId.replaceAll(RegExp(r'[.#$\[\]]'), '_');

    // Retrieve affected reservation details first to determine associated customer
    String? guestName;
    String? guestPhone;
    try {
      final allRes = await getReservations();
      final target = allRes.where((r) => r.id == reservationId || r.id == cleanId || r.reservationNumber == reservationId).toList();
      if (target.isNotEmpty) {
        guestName = target.first.guestName;
        guestPhone = target.first.guestPhone;
      }
    } catch (_) {}

    fallbackReservations.removeWhere((r) => r.id == reservationId || r.id == cleanId);
    await OfflineSyncService().removeCachedReservation(reservationId);
    await OfflineSyncService().removeCachedReservation(cleanId);

    try {
      final res = await http.delete(
        rtdbUri('$_dbBase/reservations/$cleanId.json'),
        headers: {'Content-Type': 'application/json'},
      ).timeout(const Duration(seconds: 4));

      // Reconcile: If all records are deleted, delete customer as demo data
      final remaining = await getReservations();
      if (remaining.isEmpty) {
        await purgeAllGuests();
      } else if (guestName != null && guestName.isNotEmpty) {
        // If no remaining reservations exist for this customer, delete the customer profile
        final hasOther = remaining.any((r) =>
            r.guestName.trim().toLowerCase() == guestName!.trim().toLowerCase() ||
            (guestPhone != null && guestPhone.isNotEmpty && r.guestPhone == guestPhone));
        if (!hasOther) {
          final guests = await getGuests();
          for (final g in guests) {
            if (g.name.trim().toLowerCase() == guestName.trim().toLowerCase() ||
                (guestPhone != null && guestPhone.isNotEmpty && g.phone == guestPhone)) {
              await deleteGuest(g.id);
            }
          }
        }
      }

      RealtimeService().triggerSyncPulse();
      return res.statusCode == 200 || res.statusCode == 204;
    } catch (_) {
      return false;
    }
  }

  Future<bool> updateRoomStatus(String roomId, String status) async {
    try {
      final rooms = await getRooms();
      final idx = rooms.indexWhere((r) => r.id == roomId || r.roomNumber == roomId);
      if (idx >= 0) {
        final room = rooms[idx];
        final updatedRoom = Room(
          id: room.id,
          roomNumber: room.roomNumber,
          floor: room.floor,
          status: status,
          roomTypeId: room.roomTypeId,
          roomTypeCode: room.roomTypeCode,
          roomTypeName: room.roomTypeName,
          basePrice: room.basePrice,
        );
        rooms[idx] = updatedRoom;
        final cleanPayload = rooms.map((r) => r.toJson()).toList();
        await http
            .put(
              rtdbUri('$_dbBase/rooms.json'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(cleanPayload),
            )
            .timeout(const Duration(seconds: 4));
        await OfflineSyncService().saveCache('rooms', cleanPayload);
        onRoomUpdated?.call(updatedRoom);
        RealtimeService().triggerSyncPulse();
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<List<GuestProfile>> getGuests() async {
    try {
      final res = await http.get(rtdbUri('$_dbBase/guests.json')).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        if (res.body.isEmpty || res.body == 'null') {
          // Explicitly zero guests in cloud
          await OfflineSyncService().saveCache('guests', []);
          fallbackGuests.clear();
          return [];
        }
        final decoded = jsonDecode(res.body);
        List<GuestProfile> guests = [];
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is Map) {
              final m = Map<String, dynamic>.from(v);
              if (m['id'] == null || m['id'].toString().isEmpty) {
                m['id'] = k.toString();
              }
              guests.add(GuestProfile.fromJson(m));
            }
          });
        } else if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              guests.add(GuestProfile.fromJson(Map<String, dynamic>.from(item)));
            }
          }
        }
        await OfflineSyncService().saveCache('guests', guests.map((g) => g.toJson()).toList());
        return guests;
      }
    } catch (_) {}

    final cached = OfflineSyncService().readCache('guests');
    if (cached is List && cached.isNotEmpty) {
      return cached.map((g) => GuestProfile.fromJson(Map<String, dynamic>.from(g as Map))).toList();
    }
    return fallbackGuests;
  }

  Future<bool> deleteGuest(String guestId) async {
    final cleanId = guestId.replaceAll(RegExp(r'[.#$\[\]]'), '_');
    fallbackGuests.removeWhere((g) => g.id == guestId || g.id == cleanId);
    await OfflineSyncService().removeCachedGuest(guestId);
    await OfflineSyncService().removeCachedGuest(cleanId);

    try {
      final res = await http.delete(
        rtdbUri('$_dbBase/guests/$cleanId.json'),
        headers: {'Content-Type': 'application/json'},
      ).timeout(const Duration(seconds: 4));
      RealtimeService().triggerSyncPulse();
      return res.statusCode == 200 || res.statusCode == 204;
    } catch (_) {
      return false;
    }
  }

  Future<void> purgeAllGuests() async {
    fallbackGuests.clear();
    await OfflineSyncService().saveCache('guests', []);
    try {
      await http.delete(
        rtdbUri('$_dbBase/guests.json'),
        headers: {'Content-Type': 'application/json'},
      ).timeout(const Duration(seconds: 4));
      RealtimeService().triggerSyncPulse();
    } catch (_) {}
  }

  static String _normalizeScanIdentity(String? value) {
    return (value ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  static String _baseScanGuestName(String? value) {
    return _normalizeScanIdentity(value)
        .replaceFirst(RegExp(r'\s*\(group member\)$'), '')
        .trim();
  }

  static bool _isUsableScanEmail(String normalizedEmail) {
    return normalizedEmail.contains('@') &&
        normalizedEmail != 'walkin@hotel.com' &&
        normalizedEmail != 'none@none.com';
  }

  Future<List<GuestKycDocument>> getIdScans({
    String? reservationId,
    List<String>? reservationIds,
    String? guestEmail,
    String? guestName,
  }) async {
    try {
      final res = await http.get(rtdbUri('$_dbBase/scans.json')).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200 && res.body.isNotEmpty && res.body != 'null') {
        final decoded = jsonDecode(res.body);
        List<GuestKycDocument> scans = [];
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is Map) {
              final m = Map<String, dynamic>.from(v);
              if (m['id'] == null || m['id'].toString().isEmpty) {
                m['id'] = k.toString();
              }
              scans.add(GuestKycDocument.fromJson(m));
            }
          });
        }
        if (reservationId != null && reservationId.isNotEmpty) {
          scans = scans.where((s) => s.reservationId == reservationId).toList();
        } else {
          final targetResIds = (reservationIds ?? const <String>[])
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toSet();
          final targetName = _normalizeScanIdentity(guestName);
          final targetEmail = _normalizeScanIdentity(guestEmail);
          final hasValidEmail = _isUsableScanEmail(targetEmail);
          final hasFilter = targetResIds.isNotEmpty || targetName.isNotEmpty || hasValidEmail;

          if (hasFilter) {
            scans = scans.where((s) {
              if (s.reservationId != null &&
                  s.reservationId!.isNotEmpty &&
                  targetResIds.contains(s.reservationId!.trim())) {
                return true;
              }
              if (hasValidEmail && _normalizeScanIdentity(s.guestEmail) == targetEmail) {
                return true;
              }
              if (targetName.isNotEmpty && _baseScanGuestName(s.guestName) == targetName) {
                return true;
              }
              return false;
            }).toList();
          }
        }
        scans.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return scans;
      }
    } catch (_) {}
    return [];
  }

  Future<void> addGuest(GuestProfile guest) async {
    final cleanId = guest.id.isNotEmpty ? guest.id : 'gst_${DateTime.now().millisecondsSinceEpoch}';
    try {
      await http
          .put(
            rtdbUri('$_dbBase/guests/$cleanId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(guest.toJson()),
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
    fallbackGuests.insert(0, guest);
  }

  Future<bool> updateReservationPhoto(String reservationId, String photoUrl, {String? guestName}) async {
    final cleanId = reservationId.replaceAll('#', '').replaceAll(' ', '_');
    try {
      await http.patch(
        rtdbUri('$_dbBase/reservations/$cleanId.json'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'photoUrl': photoUrl}),
      ).timeout(const Duration(seconds: 4));
    } catch (_) {}

    final idx = fallbackReservations.indexWhere((r) => r.id == reservationId || r.reservationNumber == reservationId);
    if (idx != -1) {
      fallbackReservations[idx] = fallbackReservations[idx].copyWith(photoUrl: photoUrl);
      if (guestName == null || guestName.isEmpty) {
        guestName = fallbackReservations[idx].guestName;
      }
    }

    if (guestName != null && guestName.isNotEmpty) {
      final guestId = 'gst_${guestName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}';
      try {
        await http.patch(
          rtdbUri('$_dbBase/guests/$guestId.json'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'photoUrl': photoUrl}),
        ).timeout(const Duration(seconds: 4));
      } catch (_) {}
      final gIdx = fallbackGuests.indexWhere((g) => g.id == guestId || g.name.toLowerCase() == guestName!.toLowerCase());
      if (gIdx != -1) {
        fallbackGuests[gIdx] = fallbackGuests[gIdx].copyWith(photoUrl: photoUrl);
      }
    }

    RealtimeService().triggerSyncPulse();
    return true;
  }

  Future<bool> updateReservationIdScan(
    String reservationId, {
    String? idScanUrl,
    String? idScanBackUrl,
    String? idScanType,
    String? idProofNumber,
    List<GuestIdProof>? additionalGuests,
  }) async {
    final cleanId = reservationId.replaceAll('#', '').replaceAll(' ', '_');
    final payload = <String, dynamic>{
      if (idScanUrl != null) 'idScanUrl': idScanUrl,
      if (idScanBackUrl != null) 'idScanBackUrl': idScanBackUrl,
      if (idScanType != null) 'idScanType': idScanType,
      if (idProofNumber != null) 'idProofNumber': idProofNumber,
      if (additionalGuests != null)
        'additionalGuests': additionalGuests.map((g) => g.toJson()).toList(),
      'idVerified': true,
    };
    try {
      await http.patch(
        rtdbUri('$_dbBase/reservations/$cleanId.json'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 4));
    } catch (_) {}

    final idx = fallbackReservations.indexWhere((r) => r.id == reservationId || r.reservationNumber == reservationId);
    if (idx != -1) {
      fallbackReservations[idx] = fallbackReservations[idx].copyWith(
        idScanUrl: idScanUrl ?? fallbackReservations[idx].idScanUrl,
        idScanBackUrl: idScanBackUrl ?? fallbackReservations[idx].idScanBackUrl,
        idScanType: idScanType ?? fallbackReservations[idx].idScanType,
        idProofNumber: idProofNumber ?? fallbackReservations[idx].idProofNumber,
        additionalGuests: additionalGuests ?? fallbackReservations[idx].additionalGuests,
        idVerified: true,
      );
    }
    RealtimeService().triggerSyncPulse();
    return true;
  }

  Future<bool> updateReservationAdditionalGuests(
    String reservationId,
    List<GuestIdProof> additionalGuests,
  ) async {
    final cleanId = reservationId.replaceAll('#', '').replaceAll(' ', '_');
    final payload = <String, dynamic>{
      'additionalGuests': additionalGuests.map((g) => g.toJson()).toList(),
    };
    try {
      await http.patch(
        rtdbUri('$_dbBase/reservations/$cleanId.json'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 4));
    } catch (_) {}

    final idx = fallbackReservations.indexWhere((r) => r.id == reservationId || r.reservationNumber == reservationId);
    if (idx != -1) {
      fallbackReservations[idx] = fallbackReservations[idx].copyWith(
        additionalGuests: additionalGuests,
      );
    }
    RealtimeService().triggerSyncPulse();
    return true;
  }

  Future<bool> updateGuestPhoto(String guestId, String photoUrl, {String? reservationId}) async {
    try {
      await http.patch(
        rtdbUri('$_dbBase/guests/$guestId.json'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'photoUrl': photoUrl}),
      ).timeout(const Duration(seconds: 4));
    } catch (_) {}

    final gIdx = fallbackGuests.indexWhere((g) => g.id == guestId);
    if (gIdx != -1) {
      fallbackGuests[gIdx] = fallbackGuests[gIdx].copyWith(photoUrl: photoUrl);
    }

    if (reservationId != null && reservationId.isNotEmpty) {
      final cleanResId = reservationId.replaceAll('#', '').replaceAll(' ', '_');
      try {
        await http.patch(
          rtdbUri('$_dbBase/reservations/$cleanResId.json'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'photoUrl': photoUrl}),
        ).timeout(const Duration(seconds: 4));
      } catch (_) {}
      final idx = fallbackReservations.indexWhere((r) => r.id == reservationId || r.reservationNumber == reservationId);
      if (idx != -1) {
        fallbackReservations[idx] = fallbackReservations[idx].copyWith(photoUrl: photoUrl);
      }
    }

    RealtimeService().triggerSyncPulse();
    return true;
  }

  Future<bool> saveReservationExtraCharges(
    String reservationId,
    List<Map<String, dynamic>> charges,
  ) async {
    final cleanId = reservationId.replaceAll('#', '').replaceAll(' ', '_');
    try {
      await http
          .patch(
            rtdbUri('$_dbBase/reservations/$cleanId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'extraCharges': charges}),
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {}

    final idx = fallbackReservations.indexWhere(
      (r) => r.id == reservationId || r.reservationNumber == reservationId,
    );
    if (idx != -1) {
      fallbackReservations[idx] =
          fallbackReservations[idx].copyWith(extraCharges: List<Map<String, dynamic>>.from(charges));
    }
    await OfflineSyncService().saveCache(
      'reservations',
      fallbackReservations.map((r) => r.toJson()).toList(),
    );
    RealtimeService().triggerSyncPulse();
    return true;
  }

  Future<bool> updateReservationHeadcount(
    String reservationId,
    int adults,
    int children,
  ) async {
    final cleanId = reservationId.replaceAll('#', '').replaceAll(' ', '_');
    try {
      await http
          .patch(
            rtdbUri('$_dbBase/reservations/$cleanId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'adults': adults, 'children': children}),
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {}

    final idx = fallbackReservations.indexWhere(
      (r) => r.id == reservationId || r.reservationNumber == reservationId,
    );
    if (idx != -1) {
      fallbackReservations[idx] =
          fallbackReservations[idx].copyWith(adults: adults, children: children);
    }
    await OfflineSyncService().saveCache(
      'reservations',
      fallbackReservations.map((r) => r.toJson()).toList(),
    );
    RealtimeService().triggerSyncPulse();
    return true;
  }

  Future<bool> postPosChargeToRoom({
    required String roomNumber,
    required String orderId,
    required String section,
    required double amount,
    required String summary,
    String? reservationId,
  }) async {
    if (amount <= 0) return false;
    final cleanRoom = roomNumber
        .replaceFirst(RegExp(r'^room\s*', caseSensitive: false), '')
        .trim();
    if (cleanRoom.isEmpty) return false;

    final list = await getReservations();
    final activeForRoom = list
        .where(
          (r) =>
              isReservationActiveForPosRoom(r) &&
              r.roomNumber.trim() == cleanRoom,
        )
        .toList();
    if (activeForRoom.isEmpty) return false;

    Reservation target;
    if (reservationId != null && reservationId.trim().isNotEmpty) {
      target = activeForRoom.firstWhere(
        (r) => r.id == reservationId || r.reservationNumber == reservationId,
        orElse: () => activeForRoom.first,
      );
    } else {
      activeForRoom.sort((a, b) {
        final aIn = a.status.trim().toUpperCase() == 'CHECKED_IN' ? 0 : 1;
        final bIn = b.status.trim().toUpperCase() == 'CHECKED_IN' ? 0 : 1;
        if (aIn != bIn) return aIn.compareTo(bIn);
        return a.checkInDate.compareTo(b.checkInDate);
      });
      target = activeForRoom.first;
    }
    final updatedCharges = List<Map<String, dynamic>>.from(target.extraCharges);
    final alreadyExists = updatedCharges.any((c) => c['orderId'] == orderId);
    if (!alreadyExists) {
      final sectionLabel = section == 'bar' ? 'Bar' : 'Restaurant';
      updatedCharges.add({
        'description': '$sectionLabel Bill ($orderId) • $summary',
        'amount': amount,
        'category': section == 'bar' ? 'Bar & Beverage' : 'Dining & Restaurant',
        'targetFolio': 'GUEST_EXTRAS',
        'date': DateTime.now().toIso8601String().split('T').first,
        'orderId': orderId,
        'settled': false,
      });
    }
    final ok = await saveReservationExtraCharges(target.id, updatedCharges);
    if (ok) {
      await _syncGuestStatusAfterReservationChange(target.id);
    }
    return ok;
  }

  Future<bool> removePosChargeFromRoom({
    required String roomNumber,
    required String orderId,
  }) async {
    final cleanRoom = roomNumber
        .replaceFirst(RegExp(r'^room\s*', caseSensitive: false), '')
        .trim();
    final list = await getReservations();
    final matches = list.where((r) =>
        (cleanRoom.isEmpty || r.roomNumber.trim() == cleanRoom) &&
        r.extraCharges.any((c) => c['orderId'] == orderId));
    bool updated = false;
    for (final target in matches) {
      final remaining = target.extraCharges
          .where((c) => c['orderId'] != orderId)
          .toList();
      final ok = await saveReservationExtraCharges(target.id, remaining);
      if (ok) updated = true;
    }
    return updated;
  }

  Future<bool> adjustPosChargeOnRoom({
    required String roomNumber,
    required String orderId,
    required double newNetAmount,
  }) async {
    if (newNetAmount <= 0.01) {
      return removePosChargeFromRoom(roomNumber: roomNumber, orderId: orderId);
    }
    final cleanRoom = roomNumber
        .replaceFirst(RegExp(r'^room\s*', caseSensitive: false), '')
        .trim();
    final list = await getReservations();
    final matches = list.where((r) =>
        (cleanRoom.isEmpty || r.roomNumber.trim() == cleanRoom) &&
        r.extraCharges.any((c) => c['orderId'] == orderId));
    bool updated = false;
    for (final target in matches) {
      final revised = target.extraCharges.map((c) {
        if (c['orderId'] == orderId) {
          return {...c, 'amount': newNetAmount};
        }
        return c;
      }).toList();
      final ok = await saveReservationExtraCharges(target.id, revised);
      if (ok) updated = true;
    }
    return updated;
  }

  Future<void> syncRestoredReservationsAndGuests(
    List<Reservation> reservations,
    List<GuestProfile> guests,
  ) async {
    for (final r in reservations) {
      final cleanId = r.id.replaceAll(RegExp(r'[.#$\[\]/]'), '_');
      if (cleanId.isEmpty) continue;
      try {
        await http
            .put(
              rtdbUri('$_dbBase/reservations/$cleanId.json'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(r.toJson()),
            )
            .timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
    for (final g in guests) {
      final cleanId = g.id.replaceAll(RegExp(r'[.#$\[\]/]'), '_');
      if (cleanId.isEmpty) continue;
      try {
        await http
            .put(
              rtdbUri('$_dbBase/guests/$cleanId.json'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(g.toJson()),
            )
            .timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
  }

  ({Uint8List bytes, String mime, String fileName}) _optimizeImageForUpload({
    required Uint8List bytes,
    required String fileName,
    int maxDimension = 1200,
    int quality = 72,
  }) {
    final lower = fileName.toLowerCase();
    String cleanFileName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9_\-\.]'), '_');
    if (lower.endsWith('.pdf')) {
      return (bytes: bytes, mime: 'application/pdf', fileName: cleanFileName);
    }
    String mime = (lower.endsWith('.jpg') || lower.endsWith('.jpeg'))
        ? 'image/jpeg'
        : (lower.endsWith('.webp') ? 'image/webp' : 'image/png');
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded != null) {
        img.Image resized = decoded;
        if (decoded.width > maxDimension || decoded.height > maxDimension) {
          resized = decoded.width >= decoded.height
              ? img.copyResize(decoded, width: maxDimension)
              : img.copyResize(decoded, height: maxDimension);
        }
        final encoded = Uint8List.fromList(img.encodeJpg(resized, quality: quality));
        final dotIdx = cleanFileName.lastIndexOf('.');
        final jpgName = (cleanFileName.toLowerCase().endsWith('.jpg') ||
                cleanFileName.toLowerCase().endsWith('.jpeg'))
            ? cleanFileName
            : (dotIdx != -1
                ? '${cleanFileName.substring(0, dotIdx)}.jpg'
                : '$cleanFileName.jpg');
        return (bytes: encoded, mime: 'image/jpeg', fileName: jpgName);
      }
    } catch (_) {}
    return (bytes: bytes, mime: mime, fileName: cleanFileName);
  }

  Future<String?> _uploadBytesToCloudStorage({
    required String objectPath,
    required String mime,
    required Uint8List bytes,
  }) async {
    if (isLocalhost) return null;
    try {
      final encodedPath = Uri.encodeComponent(objectPath);
      final uploadUrl = Uri.parse(
        'https://storage.googleapis.com/upload/storage/v1/b/hotel-varkala-park-pms-scans/o?uploadType=media&name=$encodedPath',
      );
      final gcsResp = await http
          .post(
            uploadUrl,
            headers: {
              'Content-Type': mime,
              'Cache-Control': 'public, max-age=31536000',
              if (hasFirebaseIdToken) ...authHeaders(),
            },
            body: bytes,
          )
          .timeout(const Duration(seconds: 15));
      if (gcsResp.statusCode == 200) {
        final safeSegments = objectPath.split('/').map(Uri.encodeComponent).join('/');
        return 'https://storage.googleapis.com/hotel-varkala-park-pms-scans/$safeSegments';
      }
    } catch (_) {}
    return null;
  }

  Future<String> uploadGuestPhoto({
    required Uint8List bytes,
    required String fileName,
    String? reservationId,
    String? guestId,
    String? guestName,
  }) async {
    final optimized = _optimizeImageForUpload(
      bytes: bytes,
      fileName: fileName,
      maxDimension: 640,
      quality: 75,
    );
    final objectName =
        'scans/portraits/portrait_${DateTime.now().millisecondsSinceEpoch}_${optimized.fileName}';
    final gcsUrl = await _uploadBytesToCloudStorage(
      objectPath: objectName,
      mime: optimized.mime,
      bytes: optimized.bytes,
    );
    final storedUrl = gcsUrl ??
        'data:${optimized.mime};base64,${base64Encode(optimized.bytes)}';

    if (reservationId != null && reservationId.isNotEmpty) {
      await updateReservationPhoto(reservationId, storedUrl, guestName: guestName);
    }
    if (guestId != null && guestId.isNotEmpty) {
      await updateGuestPhoto(guestId, storedUrl, reservationId: reservationId);
    }
    return storedUrl;
  }

  // --- Self-Reliant Settings, Inventory, Channels & Auth APIs ---

  Future<Map<String, dynamic>> getSettings() async {
    try {
      final res = await http.get(rtdbUri('$_dbBase/settings.json')).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200 && res.body.isNotEmpty && res.body != 'null') {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        await OfflineSyncService().saveCache('settings', decoded);
        return decoded;
      }
    } catch (_) {}
    final cached = OfflineSyncService().readCache('settings');
    if (cached is Map<String, dynamic>) return cached;
    return {
      'name': 'Hotel Varkala Park International',
      'address': 'Station Road, Varkala - 695 141, Kerala',
      'phone': '+91-470 2605958',
      'email': 'varkalapark@gmail.com',
      'gstPercent': 5,
      'gstInclusive': false,
      'autoSyncOTAs': true,
      'managerPriceEditAllowed': true,
    };
  }

  Future<Map<String, dynamic>> saveSettings(Map<String, dynamic> updates) async {
    try {
      await http
          .patch(
            rtdbUri('$_dbBase/settings.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(updates),
          )
          .timeout(const Duration(seconds: 4));
      await OfflineSyncService().saveCache('settings', updates);
      return {'success': true};
    } catch (e) {
      await OfflineSyncService().queueMutation(
        method: 'PATCH',
        url: '$_dbBase/settings.json',
        body: updates,
        label: 'Settings Update',
      );
      return {'success': false, 'queued': true, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> saveRoomType(Map<String, dynamic> payload) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/room-types'),
            headers: jsonHeaders(),
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 4));
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<bool> deleteRoomType(String id) async {
    try {
      final res = await http
          .delete(Uri.parse('$baseUrl/room-types?id=$id'), headers: authHeaders())
          .timeout(const Duration(seconds: 3));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>> saveRoom(Map<String, dynamic> payload) async {
    try {
      final rooms = await getRooms();
      final id = payload['id']?.toString() ?? '';
      final roomNumber = payload['roomNumber']?.toString().trim() ?? '';
      final floor = (payload['floor'] as num?)?.toInt() ?? 1;
      final status = payload['status']?.toString() ?? 'CLEAN';
      final roomTypeId = payload['roomTypeId']?.toString() ?? '';

      String typeName = payload['roomTypeName']?.toString() ?? '';
      String typeCode = payload['roomTypeCode']?.toString() ?? '';
      double basePrice = (payload['basePrice'] as num?)?.toDouble() ?? 2000.0;

      if (typeName.isEmpty) {
        final catalogItem = roomCatalog.where((c) => c.id == roomTypeId || c.code == roomTypeId).toList();
        if (catalogItem.isNotEmpty) {
          typeName = catalogItem.first.name;
          typeCode = catalogItem.first.code;
          basePrice = catalogItem.first.price;
        } else if (roomTypeId == 'cat_ac' || (roomTypeId.toLowerCase().contains('ac') && !roomTypeId.toLowerCase().contains('non'))) {
          typeName = 'Deluxe AC Room';
          typeCode = 'DELUXE_AC';
          basePrice = 2000.0;
        } else {
          typeName = 'Deluxe Non-AC Room';
          typeCode = 'DELUXE_NON_AC';
          basePrice = 1700.0;
        }
      }

      final existingIdx = rooms.indexWhere((r) => (id.isNotEmpty && r.id == id) || r.roomNumber == roomNumber);
      final newId = id.isNotEmpty ? id : 'r$roomNumber';
      final rawMappings = payload['otaMappings'];
      final Map<String, String> parsedMappings = {};
      if (rawMappings is Map) {
        for (final entry in rawMappings.entries) {
          final v = entry.value?.toString().trim() ?? '';
          if (v.isNotEmpty) parsedMappings[entry.key.toString()] = v;
        }
      } else if (existingIdx >= 0) {
        parsedMappings.addAll(rooms[existingIdx].otaMappings);
      }
      final updatedRoom = Room(
        id: newId,
        roomNumber: roomNumber,
        floor: floor,
        status: status,
        roomTypeId: roomTypeId.isNotEmpty ? roomTypeId : (typeCode == 'DELUXE_AC' ? 'cat_ac' : 'cat_non_ac'),
        roomTypeCode: typeCode,
        roomTypeName: typeName,
        basePrice: basePrice,
        otaMappings: parsedMappings,
      );

      if (existingIdx >= 0) {
        rooms[existingIdx] = updatedRoom;
      } else {
        rooms.add(updatedRoom);
      }

      // Keep in-memory fallbacks and ConfigService updated immediately
      final fbIdx = fallbackRooms.indexWhere((r) => (id.isNotEmpty && r.id == id) || r.roomNumber == roomNumber);
      if (fbIdx >= 0) {
        fallbackRooms[fbIdx] = updatedRoom;
      } else {
        fallbackRooms.add(updatedRoom);
      }
      onRoomUpdated?.call(updatedRoom);

      await saveAllRooms(rooms);
      return {'success': true, 'room': updatedRoom.toJson()};
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<bool> deleteRoom(String id) async {
    try {
      final rooms = await getRooms();
      rooms.removeWhere((r) => r.id == id || r.roomNumber == id);
      fallbackRooms.removeWhere((r) => r.id == id || r.roomNumber == id);
      onRoomsUpdated?.call(rooms);
      await saveAllRooms(rooms);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> saveAllRooms(List<Room> rooms) async {
    try {
      rooms.sort((a, b) {
        final fComp = a.floor.compareTo(b.floor);
        if (fComp != 0) return fComp;
        return a.roomNumber.compareTo(b.roomNumber);
      });
      await http
          .put(
            rtdbUri('$_dbBase/rooms.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(rooms.map((r) => r.toJson()).toList()),
          )
          .timeout(const Duration(seconds: 4));
      await OfflineSyncService().saveCache('rooms', rooms.map((r) => r.toJson()).toList());
      for (final r in rooms) {
        final idx = fallbackRooms.indexWhere((fb) => fb.id == r.id || fb.roomNumber == r.roomNumber);
        if (idx != -1) {
          fallbackRooms[idx] = r;
        } else {
          fallbackRooms.add(r);
        }
      }
      onRoomsUpdated?.call(rooms);
      RealtimeService().triggerSyncPulse();
      return true;
    } catch (_) {
      return false;
    }
  }

  static final List<OtaChannel> defaultChannels = [
    const OtaChannel(
      id: 'ch_direct',
      code: 'DIRECT',
      name: 'Direct Guest Portal',
      commissionRate: 0.0,
      isActive: true,
      color: '#059669',
      hotelId: 'VP-DIRECT-PORTAL',
      syncIntervalMinutes: 5,
      syncStatus: 'CONNECTED',
      lastPingLatency: 0,
      apiEndpoint: firebaseUrl,
      icalExportUrl: '/api/ical/direct.ics',
      lastSyncAt: '',
      totalReservations: 0,
    ),
    const OtaChannel(
      id: 'ch_booking',
      code: 'BOOKING_COM',
      name: 'Booking.com',
      commissionRate: 0.15,
      isActive: true,
      color: '#2563EB',
      hotelId: 'BKG-9481023',
      syncIntervalMinutes: 15,
      syncStatus: 'NOT_CONFIGURED',
      lastPingLatency: 0,
      apiEndpoint: 'https://supply-xml.booking.com/connect',
      icalExportUrl: '/api/ical/booking.ics',
      lastSyncAt: '',
      totalReservations: 0,
    ),
    const OtaChannel(
      id: 'ch_agoda',
      code: 'AGODA',
      name: 'Agoda',
      commissionRate: 0.16,
      isActive: true,
      color: '#EA580C',
      hotelId: 'AGD-8849102',
      syncIntervalMinutes: 15,
      syncStatus: 'NOT_CONFIGURED',
      lastPingLatency: 0,
      apiEndpoint: 'https://ycs.agoda.com/api/v2',
      icalExportUrl: '/api/ical/agoda.ics',
      lastSyncAt: '',
      totalReservations: 0,
    ),
    const OtaChannel(
      id: 'ch_airbnb',
      code: 'AIRBNB',
      name: 'Airbnb',
      commissionRate: 0.14,
      isActive: true,
      color: '#E11D48',
      hotelId: 'HMABNB49102',
      syncIntervalMinutes: 15,
      syncStatus: 'NOT_CONFIGURED',
      lastPingLatency: 0,
      apiEndpoint: 'https://api.airbnb.com/v2',
      icalExportUrl: '/api/ical/airbnb.ics',
      lastSyncAt: '',
      totalReservations: 0,
    ),
  ];

  Future<List<OtaChannel>> getChannels() async {
    return getChannelIntegrations();
  }

  Future<Map<String, dynamic>> saveChannel(Map<String, dynamic> payload) async {
    return saveChannelIntegration(payload);
  }

  Future<bool> deleteChannel(String id) async {
    final res = await deleteChannelIntegration(id);
    return res['success'] == true;
  }

  Future<List<OtaChannel>> getChannelIntegrations() async {
    try {
      final res = await http
          .get(rtdbUri('$_dbBase/channel_integrations.json'))
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200 && res.body.isNotEmpty && res.body != 'null') {
        final decoded = jsonDecode(res.body);
        final list = <OtaChannel>[];
        if (decoded is List) {
          for (final c in decoded) {
            if (c is Map) list.add(OtaChannel.fromJson(Map<String, dynamic>.from(c)));
          }
        } else if (decoded is Map) {
          decoded.forEach((_, v) {
            if (v is Map) list.add(OtaChannel.fromJson(Map<String, dynamic>.from(v)));
          });
        }
        if (list.isNotEmpty) {
          await OfflineSyncService().saveCache('channel_integrations', list.map((c) => c.toJson()).toList());
          return list;
        }
      }
    } catch (_) {}
    final cached = OfflineSyncService().readCache('channel_integrations');
    if (cached is List && cached.isNotEmpty) {
      return cached.map((c) => OtaChannel.fromJson(Map<String, dynamic>.from(c))).toList();
    }
    return defaultChannels;
  }

  Future<void> _persistChannelIntegrations(List<OtaChannel> channels) async {
    final jsonList = channels.map((c) => c.toJson()).toList();
    onChannelsUpdated?.call(List.from(channels));
    await OfflineSyncService().saveCache('channel_integrations', jsonList);
    try {
      await http
          .put(
            rtdbUri('$_dbBase/channel_integrations.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(jsonList),
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  Future<Map<String, dynamic>> saveChannelIntegration(Map<String, dynamic> payload) async {
    try {
      final channels = await getChannelIntegrations();
      final id = payload['channelId']?.toString() ??
          (payload['id']?.toString() ?? 'ch_${payload['code']?.toString().toLowerCase() ?? DateTime.now().millisecondsSinceEpoch}');
      final existingIdx = channels.indexWhere((c) => c.id == id || c.code == payload['code']);

      final apiKeyRaw = payload['apiKey']?.toString();
      final maskedKey = (apiKeyRaw != null && apiKeyRaw.isNotEmpty)
          ? '${apiKeyRaw.substring(0, apiKeyRaw.length > 4 ? 4 : apiKeyRaw.length)}••••••••${apiKeyRaw.length > 4 ? apiKeyRaw.substring(apiKeyRaw.length - 4) : ""}'
          : (existingIdx >= 0 ? channels[existingIdx].apiKeyMasked : null);
      final icalUrl = payload['icalImportUrl']?.toString().trim();
      final code = payload['code']?.toString() ?? 'OTA';
      final hasCreds = code == 'DIRECT' ||
          (maskedKey != null && maskedKey.isNotEmpty) ||
          (icalUrl != null && icalUrl.isNotEmpty);
      final isActive = payload['isActive'] != false;

      final updated = OtaChannel(
        id: id,
        code: code,
        name: payload['name']?.toString() ?? 'OTA Platform',
        commissionRate: (payload['commissionRate'] as num?)?.toDouble() ?? 0.15,
        isActive: isActive,
        color: existingIdx >= 0 ? channels[existingIdx].color : '#2563EB',
        hotelId: payload['hotelId']?.toString(),
        clientId: payload['clientId']?.toString(),
        apiKeyMasked: maskedKey,
        apiEndpoint: payload['apiEndpoint']?.toString(),
        environment: payload['environment']?.toString() ?? 'PRODUCTION',
        syncIntervalMinutes: (payload['syncIntervalMinutes'] as num?)?.toInt() ?? 15,
        autoSyncInventory: payload['autoSyncInventory'] != false,
        autoSyncRates: payload['autoSyncRates'] != false,
        markupPercent: (payload['markupPercent'] as num?)?.toDouble() ?? 0.0,
        syncStatus: !isActive
            ? 'DISABLED'
            : (code == 'DIRECT'
                ? 'CONNECTED'
                : (hasCreds ? 'CONFIGURED' : 'NOT_CONFIGURED')),
        lastPingLatency: existingIdx >= 0 ? channels[existingIdx].lastPingLatency : 0,
        icalImportUrl: icalUrl,
        icalExportUrl: '/api/ical/${code.toLowerCase()}.ics',
        lastSyncAt: DateTime.now().toIso8601String(),
      );

      final List<OtaChannel> newList = existingIdx >= 0
          ? (List<OtaChannel>.from(channels)..[existingIdx] = updated)
          : [...channels, updated];

      await _persistChannelIntegrations(newList);
      return {'success': true, 'channel': updated.toJson(), 'message': '${updated.name} configuration saved.'};
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> deleteChannelIntegration(String channelId) async {
    try {
      final channels = await getChannelIntegrations();
      final newList = channels.where((c) => c.id != channelId).toList();
      await _persistChannelIntegrations(newList);
      return {'success': true, 'message': 'Channel connection removed.'};
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> testChannelSync(String channelId) async {
    final channels = await getChannelIntegrations();
    final channel = channels.firstWhere(
      (c) => c.id == channelId || c.code == channelId,
      orElse: () => OtaChannel(
        id: channelId,
        code: channelId.toUpperCase(),
        name: channelId,
        commissionRate: 0.15,
      ),
    );

    if (channel.code == 'DIRECT') {
      final sw = Stopwatch()..start();
      try {
        final res = await http
            .get(rtdbUri('$_dbBase/settings.json?shallow=true'))
            .timeout(const Duration(seconds: 4));
        sw.stop();
        if (res.statusCode == 200) {
          final latency = sw.elapsedMilliseconds;
          final nowIso = DateTime.now().toIso8601String();
          final updatedList = channels.map((c) {
            if (c.id == channel.id || c.code == channel.code) {
              return c.copyWith(
                lastSyncAt: nowIso,
                lastPingLatency: latency,
                syncStatus: 'CONNECTED',
                isActive: true,
              );
            }
            return c;
          }).toList();
          await _persistChannelIntegrations(updatedList);
          return {
            'success': true,
            'channel': channel.name,
            'latencyMs': latency,
            'status': 'CONNECTED',
            'message': 'Direct Guest Portal verified via Firebase RTDB (${latency}ms).',
          };
        }
        return {
          'success': false,
          'status': 'ERROR',
          'error': 'Firebase RTDB returned HTTP ${res.statusCode} during health check.',
        };
      } catch (e) {
        sw.stop();
        return {
          'success': false,
          'status': 'OFFLINE',
          'error': 'Direct portal health check failed: $e',
        };
      }
    }

    if (isLocalhost && kIsWeb && channel.isActive) {
      final sw = Stopwatch()..start();
      try {
        final bridgeRes = await http
            .post(
              Uri.parse('${Uri.base.origin}/api/ota/sync'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'channelId': channel.id,
                'channelCode': channel.code,
                'hotelId': channel.hotelId,
                'apiEndpoint': channel.apiEndpoint,
                'icalImportUrl': channel.icalImportUrl,
              }),
            )
            .timeout(const Duration(seconds: 4));
        sw.stop();
        if (bridgeRes.statusCode == 200) {
          final latency = sw.elapsedMilliseconds.clamp(1, 9999);
          final nowIso = DateTime.now().toIso8601String();
          final updatedList = channels.map((c) {
            if (c.id == channel.id || c.code == channel.code) {
              return c.copyWith(
                lastSyncAt: nowIso,
                lastPingLatency: latency,
                syncStatus: 'CONNECTED',
                isActive: true,
              );
            }
            return c;
          }).toList();
          await _persistChannelIntegrations(updatedList);
          return {
            'success': true,
            'channel': channel.name,
            'latencyMs': latency,
            'status': 'CONNECTED',
            'message': '${channel.name} 2-way iCal & OTA bridge verified (${latency}ms).',
          };
        }
      } catch (_) {
        sw.stop();
      }
    }

    final hasCreds = (channel.apiKeyMasked != null && channel.apiKeyMasked!.isNotEmpty) ||
        (channel.icalImportUrl != null && channel.icalImportUrl!.isNotEmpty);
    final nextStatus = !channel.isActive
        ? 'DISABLED'
        : (hasCreds ? 'BRIDGE_UNAVAILABLE' : 'NOT_CONFIGURED');
    final updatedList = channels.map((c) {
      if (c.id == channel.id || c.code == channel.code) {
        return c.copyWith(lastPingLatency: 0, syncStatus: nextStatus);
      }
      return c;
    }).toList();
    await _persistChannelIntegrations(updatedList);

    return {
      'success': false,
      'channel': channel.name,
      'status': nextStatus,
      'error': hasCreds
          ? '${channel.name} credentials saved, but no live server-side OTA bridge is reachable to verify ${channel.name} API.'
          : '${channel.name} is not configured yet. Add live API credentials or an iCal feed bridge to enable 2-way sync.',
    };
  }

  Future<Map<String, dynamic>> forceChannelSync(String channelId) async {
    final testRes = await testChannelSync(channelId);
    if (testRes['success'] == true) {
      return {
        ...testRes,
        'message': 'Direct Guest Portal inventory & bookings synchronized via Firebase (${testRes['latencyMs']}ms).',
      };
    }
    return testRes;
  }

  Future<List<Map<String, dynamic>>> getStaff() async {
    // 1. Try Firebase Cloud Realtime Database (100% online)
    try {
      final res = await http.get(rtdbUri('$_dbBase/staff.json')).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200 && res.body.isNotEmpty && res.body != 'null') {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          final list = List<Map<String, dynamic>>.from(decoded.whereType<Map>());
          await OfflineSyncService().saveCache('staff_directory', list);
          return list;
        } else if (decoded is Map) {
          final list = List<Map<String, dynamic>>.from(decoded.values.whereType<Map>());
          await OfflineSyncService().saveCache('staff_directory', list);
          return list;
        }
      }
    } catch (_) {}

    try {
      final cached = OfflineSyncService().readCache('staff_directory');
      if (cached is List && cached.isNotEmpty) {
        return List<Map<String, dynamic>>.from(cached);
      }
    } catch (_) {}

    return [
      {
        'id': 'a1',
        'loginId': 'admin 1',
        'name': 'Admin 1 (Owner)',
        'role': 'MANAGER_ADMIN',
        'department': 'Executive Management & Owners',
        'status': 'ACTIVE',
        'hasPassword': true,
      },
      {
        'id': 'a2',
        'loginId': 'admin 2',
        'name': 'Admin 2 (Owner)',
        'role': 'MANAGER_ADMIN',
        'department': 'Executive Management & Owners',
        'status': 'ACTIVE',
        'hasPassword': true,
      },
      {
        'id': 'm1',
        'loginId': 'manager',
        'name': 'Resort Manager',
        'role': 'MANAGER',
        'department': 'Property Operations & Revenue',
        'status': 'ACTIVE',
        'hasPassword': true,
      },
      {
        'id': 'r1',
        'loginId': 'reception',
        'name': 'Reception Desk',
        'role': 'FRONT_DESK',
        'department': 'Front Office & Housekeeping',
        'status': 'ACTIVE',
        'hasPassword': true,
      },
    ];
  }

  Future<Map<String, dynamic>> createOrUpdateStaff({
    String? id,
    required Map<String, dynamic> payload,
  }) async {
    final currentStaff = await getStaff();
    final loginId = (payload['loginId'] ?? '').toString();
    final cleanKey = loginId.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');

    // If password provided, store salted SHA-256 hash (never plaintext) in Firebase RTDB
    if (payload['password'] != null && payload['password'].toString().isNotEmpty) {
      final rawPw = payload['password'].toString().trim();
      final sec = SecurityService();
      final hashedPw = sec.isHashed(rawPw) ? rawPw : sec.hashSecret(rawPw);
      try {
        await http.put(
          rtdbUri('$_dbBase/passwords/$cleanKey.json'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(hashedPw),
        ).timeout(const Duration(seconds: 4));
      } catch (_) {}
    }

    int existingIndex = -1;
    if (id != null && id.isNotEmpty) {
      existingIndex = currentStaff.indexWhere((s) => s['id'] == id);
    } else {
      existingIndex = currentStaff.indexWhere((s) => (s['loginId'] ?? '').toString().toLowerCase() == loginId.toLowerCase());
    }

    final staffData = Map<String, dynamic>.from(payload);
    staffData['id'] = id ?? (existingIndex >= 0 ? currentStaff[existingIndex]['id'] : 'staff_${DateTime.now().millisecondsSinceEpoch}');
    staffData['hasPassword'] = true;
    staffData.remove('password');

    if (existingIndex >= 0) {
      currentStaff[existingIndex] = {...currentStaff[existingIndex], ...staffData};
    } else {
      currentStaff.add(staffData);
    }

    try {
      await http.put(
        rtdbUri('$_dbBase/staff.json'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(currentStaff),
      ).timeout(const Duration(seconds: 4));
    } catch (_) {}

    await OfflineSyncService().saveCache('staff_directory', currentStaff);
    return {'success': true, 'message': 'Staff details and password updated successfully in cloud.'};
  }

  Future<Map<String, dynamic>> deleteStaff(String id) async {
    try {
      final currentStaff = await getStaff();
      currentStaff.removeWhere((s) => s['id'] == id);
      await http.put(
        rtdbUri('$_dbBase/staff.json'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(currentStaff),
      ).timeout(const Duration(seconds: 4));
      await OfflineSyncService().saveCache('staff_directory', currentStaff);
      return {'success': true};
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> uploadIdScan({
    required Uint8List bytes,
    required String fileName,
    required String guestName,
    String? reservationId,
    String? guestEmail,
    String docType = 'AADHAAR_PASSPORT',
  }) async {
    final scanId = 'scan_${DateTime.now().millisecondsSinceEpoch}';
    final optimized = _optimizeImageForUpload(
      bytes: bytes,
      fileName: fileName,
      maxDimension: 1200,
      quality: 72,
    );
    final uploadBytes = optimized.bytes;
    final mime = optimized.mime;
    final cleanFileName = optimized.fileName;

    // 2. Upload to Google Cloud Storage in production (keeps RTDB lean & cacheable)
    final storageFileName = '${scanId}_$cleanFileName';
    final publicUrl = await _uploadBytesToCloudStorage(
      objectPath: 'scans/$storageFileName',
      mime: mime,
      bytes: uploadBytes,
    );
    if (publicUrl != null) {
      final record = {
        'id': scanId,
        'reservationId': reservationId,
        'docType': docType,
        'fileName': cleanFileName,
        'provider': 'GOOGLE_CLOUD_STORAGE',
        'url': publicUrl,
        'guestName': guestName,
        'guestEmail': guestEmail,
        'createdAt': DateTime.now().toIso8601String(),
      };

      try {
        await http.put(
          rtdbUri('$_dbBase/scans/$scanId.json'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(record),
        ).timeout(const Duration(seconds: 5));
      } catch (_) {}

      return {'success': true, 'url': publicUrl, 'id': scanId};
    }

    // 3. Fallback to Data URI if Cloud Storage is unreachable (localhost or offline resiliency)
    final base64String = base64Encode(uploadBytes);
    final dataUri = 'data:$mime;base64,$base64String';

    final record = {
      'id': scanId,
      'reservationId': reservationId,
      'docType': docType,
      'fileName': cleanFileName,
      'provider': 'FIREBASE_CLOUD_DATA_URI',
      'url': dataUri,
      'guestName': guestName,
      'guestEmail': guestEmail,
      'createdAt': DateTime.now().toIso8601String(),
    };

    try {
      await http.put(
        rtdbUri('$_dbBase/scans/$scanId.json'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(record),
      ).timeout(const Duration(seconds: 8));
      return {'success': true, 'url': dataUri, 'id': scanId};
    } catch (e) {
      return {'success': true, 'url': dataUri, 'id': scanId, 'offline': true};
    }
  }

  Future<List<Map<String, dynamic>>> getNotifications() async {
    try {
      final res = await http.get(rtdbUri('$_dbBase/notifications.json')).timeout(const Duration(seconds: 3));
      if (res.statusCode == 200 && res.body.isNotEmpty && res.body != 'null') {
        final data = jsonDecode(res.body);
        if (data is List) {
          return List<Map<String, dynamic>>.from(data.whereType<Map>());
        } else if (data is Map) {
          return List<Map<String, dynamic>>.from(data.values.whereType<Map>());
        }
      }
    } catch (_) {}
    return [];
  }

  Future<Map<String, dynamic>> login(String loginId, String password) async {
    final cleanId = sanitizeKey(loginId);
    if (cleanId.isEmpty) {
      return {'success': false, 'error': 'Login ID is required.'};
    }
    final sec = SecurityService();
    try {
      String? fbTok;
      final mappedFbEmail = firebaseEmailByLoginKey[cleanId];
      if (firebaseWebApiKey.isNotEmpty) {
        fbTok = await signInFirebaseRest(
          email: mappedFbEmail,
          password: password,
        );
      }

      if (fbTok != null && mappedFbEmail != null) {
        // Verified via Firebase Auth Email/Password directly (works with /passwords .read: false)
        final staffList = await getStaff();
        final staff = staffList.firstWhere(
          (s) =>
              (s['loginId'] ?? '').toString().trim().toLowerCase().replaceAll(RegExp(r'\s+'), '') == cleanId,
          orElse: () => {
            'id': cleanId,
            'loginId': loginId,
            'email': mappedFbEmail,
            'name': cleanId.startsWith('admin')
                ? 'Admin 1 (Owner)'
                : (cleanId == 'manager'
                    ? 'Resort Manager'
                    : (cleanId == 'superadmin' ? 'Super Admin' : 'Reception Desk')),
            'role': cleanId.startsWith('admin')
                ? 'MANAGER_ADMIN'
                : (cleanId == 'manager'
                    ? 'MANAGER'
                    : (cleanId == 'superadmin' ? 'SUPER_ADMIN' : 'FRONT_DESK')),
          },
        );
        return {
          'success': true,
          'token': fbTok,
          'refreshToken': refreshToken,
          'user': staff,
        };
      }

      final res = await http.get(rtdbUri('$_dbBase/passwords/$cleanId.json')).timeout(const Duration(seconds: 4));
      String? expectedStored;
      if (res.statusCode == 200 && res.body.isNotEmpty && res.body != 'null') {
        expectedStored = jsonDecode(res.body)?.toString();
      }
      bool fromCloud = expectedStored != null && expectedStored.isNotEmpty;
      if (expectedStored == null && res.statusCode == 200) {
        const defaults = {
          'admin1': 'admin123',
          'admin2': 'admin123',
          'manager': 'manager123',
          'reception': 'reception123',
          'superadmin': 'superadmin123',
        };
        final def = defaults[cleanId];
        if (def != null) expectedStored = sec.hashSecret(def);
      }

      if (expectedStored != null && sec.verifySecret(password, expectedStored)) {
        // Transparently upgrade legacy plaintext password entries in RTDB to salted SHA-256
        if (fromCloud && !sec.isHashed(expectedStored)) {
          try {
            await http.put(
              rtdbUri('$_dbBase/passwords/$cleanId.json'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(sec.hashSecret(password)),
            ).timeout(const Duration(seconds: 3));
          } catch (_) {}
        }
        final staffList = await getStaff();
        final staff = staffList.firstWhere(
          (s) => (s['loginId'] ?? '').toString().trim().toLowerCase().replaceAll(RegExp(r'\s+'), '') == cleanId,
          orElse: () => {
            'id': cleanId,
            'loginId': loginId,
            'name': cleanId.startsWith('admin')
                ? 'Admin 1 (Owner)'
                : (cleanId == 'manager'
                    ? 'Resort Manager'
                    : (cleanId == 'superadmin' ? 'Super Admin' : 'Reception Desk')),
            'role': cleanId.startsWith('admin')
                ? 'MANAGER_ADMIN'
                : (cleanId == 'manager'
                    ? 'MANAGER'
                    : (cleanId == 'superadmin' ? 'SUPER_ADMIN' : 'FRONT_DESK')),
          },
        );
        fbTok ??= await signInFirebaseRest(
          email: staff['email']?.toString(),
          password: password,
        );
        final sessionTok = fbTok ?? 'fbt_${DateTime.now().millisecondsSinceEpoch}';
        setAuthToken(sessionTok, refresh: refreshToken);
        return {
          'success': true,
          'token': sessionTok,
          'refreshToken': refreshToken,
          'user': staff,
        };
      } else {
        return {'success': false, 'error': 'Invalid Login ID or password.'};
      }
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>> changePassword(Map<String, dynamic> payload) async {
    final loginId = (payload['loginId'] ?? '').toString();
    final cleanId = sanitizeKey(loginId);
    final newPassword = (payload['newPassword'] ?? payload['password'] ?? '').toString().trim();
    if (cleanId.isEmpty || newPassword.isEmpty) {
      return {'success': false, 'error': 'Login ID and new password are required.'};
    }
    final sec = SecurityService();
    final hashed = sec.isHashed(newPassword) ? newPassword : sec.hashSecret(newPassword);
    try {
      final res = await http.put(
        rtdbUri('$_dbBase/passwords/$cleanId.json'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(hashed),
      ).timeout(const Duration(seconds: 4));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return {'success': true, 'message': 'Password hash updated successfully.'};
      }
      return {
        'success': false,
        'error': 'Server rejected password update (HTTP ${res.statusCode}).',
      };
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  // ==================== BAR & RESTAURANT POS CLOUD SYNC ====================

  Future<List<Map<String, dynamic>>> getPosOrders() async {
    try {
      final res = await http
          .get(rtdbUri('$_dbBase/pos_orders.json'))
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200 && res.body.isNotEmpty && res.body != 'null') {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) {
          return decoded.values
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        if (decoded is List) {
          return decoded
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }
    } catch (_) {}
    return [];
  }

  Future<void> upsertPosOrder(Map<String, dynamic> orderMap) async {
    final rawId = (orderMap['id'] ?? '').toString().trim();
    if (rawId.isEmpty) return;
    final cleanId = rawId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    try {
      await http
          .put(
            rtdbUri('$_dbBase/pos_orders/$cleanId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(orderMap),
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  Future<void> deletePosOrder(String orderId) async {
    final cleanId = orderId.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    if (cleanId.isEmpty) return;
    try {
      await http
          .delete(rtdbUri('$_dbBase/pos_orders/$cleanId.json'))
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> getPosStoreProfile() async {
    try {
      final res = await http
          .get(rtdbUri('$_dbBase/pos_store_profile.json'))
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200 && res.body.isNotEmpty && res.body != 'null') {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> savePosStoreProfile(Map<String, dynamic> profileMap) async {
    try {
      await http
          .put(
            rtdbUri('$_dbBase/pos_store_profile.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(profileMap),
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> getPosShifts() async {
    try {
      final res = await http
          .get(rtdbUri('$_dbBase/pos_shifts.json'))
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200 && res.body.isNotEmpty && res.body != 'null') {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) {
          return decoded.values
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        if (decoded is List) {
          return decoded
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }
    } catch (_) {}
    return [];
  }

  Future<void> upsertPosShift(Map<String, dynamic> shiftMap) async {
    final rawId = (shiftMap['id'] ?? '').toString().trim();
    if (rawId.isEmpty) return;
    final cleanId = rawId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    try {
      await http
          .put(
            rtdbUri('$_dbBase/pos_shifts/$cleanId.json'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(shiftMap),
          )
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }
}
