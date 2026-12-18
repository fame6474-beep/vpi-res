import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/models.dart';
import 'api_service.dart';
import 'audit_service.dart';
import 'auth_service.dart';
import 'config_service.dart';

class ImportedOtaBooking {
  final String externalId;
  final String guestName;
  final String guestEmail;
  final String? guestPhone;
  final String checkInDate;
  final String checkOutDate;
  final String roomNumber;
  final String roomTypeName;
  final double totalAmount;
  final int adults;
  final int children;
  final String paymentStatus;
  final String status; // CONFIRMED or CANCELLED
  final String channelCode;
  final String channelName;
  final String? notes;

  const ImportedOtaBooking({
    required this.externalId,
    required this.guestName,
    this.guestEmail = '',
    this.guestPhone,
    required this.checkInDate,
    required this.checkOutDate,
    required this.roomNumber,
    required this.roomTypeName,
    required this.totalAmount,
    this.adults = 2,
    this.children = 0,
    this.paymentStatus = 'PAID',
    this.status = 'CONFIRMED',
    this.channelCode = 'AGODA',
    this.channelName = 'Agoda',
    this.notes,
  });

  int get nights {
    final i = DateTime.tryParse(checkInDate);
    final o = DateTime.tryParse(checkOutDate);
    if (i == null || o == null) return 1;
    final diff = o.difference(i).inDays;
    return diff > 0 ? diff : 1;
  }
}

class OtaImportResult {
  final int parsedCount;
  final int importedCount;
  final int skippedDuplicates;
  final int cancelledCount;
  final int failedCount;
  final List<String> details;

  const OtaImportResult({
    required this.parsedCount,
    required this.importedCount,
    required this.skippedDuplicates,
    required this.cancelledCount,
    required this.failedCount,
    this.details = const [],
  });
}

/// Parses Agoda iCal (.ics) feeds and Agoda YCS booking CSV exports and
/// imports non-duplicate bookings cleanly into the PMS calendar & front desk.
class OtaBookingImportService {
  static String? normalizeDate(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;

    // 1. iCal basic format YYYYMMDD or YYYYMMDDTHHMMSS(Z)
    final icsMatch = RegExp(r'^(\d{4})(\d{2})(\d{2})(?:T.*)?$').firstMatch(s);
    if (icsMatch != null) {
      return '${icsMatch.group(1)}-${icsMatch.group(2)}-${icsMatch.group(3)}';
    }

    // 2. ISO YYYY-MM-DD (optionally with timestamp)
    final isoMatch = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(s);
    if (isoMatch != null) {
      return '${isoMatch.group(1)}-${isoMatch.group(2)!.padLeft(2, '0')}-${isoMatch.group(3)!.padLeft(2, '0')}';
    }

    // 3. DD/MM/YYYY or DD-MM-YYYY
    final dmyMatch = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$').firstMatch(s);
    if (dmyMatch != null) {
      final a = int.parse(dmyMatch.group(1)!);
      final b = int.parse(dmyMatch.group(2)!);
      final y = int.parse(dmyMatch.group(3)!);
      // Assume DD/MM/YYYY unless second number > 12
      final day = b > 12 ? b : a;
      final month = b > 12 ? a : b;
      if (month >= 1 && month <= 12 && day >= 1 && day <= 31) {
        return '${y.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
      }
    }

    // 4. DD-MMM-YYYY or DD MMM YYYY (common in Agoda YCS exports, e.g. 20-Dec-2026)
    const months = {
      'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
      'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
    };
    final textDate = RegExp(r'^(\d{1,2})[\s-]+([A-Za-z]{3,})[\s-]+(\d{4})$').firstMatch(s);
    if (textDate != null) {
      final d = int.parse(textDate.group(1)!);
      final m = months[textDate.group(2)!.substring(0, 3).toLowerCase()];
      final y = int.parse(textDate.group(3)!);
      if (m != null && d >= 1 && d <= 31) {
        return '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
      }
    }

    return null;
  }

  static String _unescapeIcal(String raw) {
    return raw
        .replaceAll(r'\n', '\n')
        .replaceAll(r'\N', '\n')
        .replaceAll(r'\,', ',')
        .replaceAll(r'\;', ';')
        .replaceAll(r'\\', r'\')
        .trim();
  }

  static List<String> _unfoldIcalLines(String raw) {
    final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final rawLines = normalized.split('\n');
    final unfolded = <String>[];
    for (final line in rawLines) {
      if ((line.startsWith(' ') || line.startsWith('\t')) && unfolded.isNotEmpty) {
        unfolded[unfolded.length - 1] += line.substring(1);
      } else {
        unfolded.add(line);
      }
    }
    return unfolded;
  }

  /// Parses standard iCalendar (.ics) VEVENT entries from Agoda or any OTA feed.
  static List<ImportedOtaBooking> parseIcalEvents(
    String icsContent, {
    required List<Room> rooms,
    String? assignedRoomNumber,
    String channelCode = 'AGODA',
    String channelName = 'Agoda',
  }) {
    final lines = _unfoldIcalLines(icsContent);
    final events = <Map<String, String>>[];
    Map<String, String>? current;

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed == 'BEGIN:VEVENT') {
        current = <String, String>{};
      } else if (trimmed == 'END:VEVENT') {
        if (current != null) events.add(current);
        current = null;
      } else if (current != null) {
        final colonIdx = line.indexOf(':');
        if (colonIdx > 0) {
          final rawKey = line.substring(0, colonIdx).split(';').first.trim().toUpperCase();
          final val = _unescapeIcal(line.substring(colonIdx + 1));
          current[rawKey] = val;
        }
      }
    }

    final fallbackRoom = _pickFallbackRoom(rooms, assignedRoomNumber);
    final results = <ImportedOtaBooking>[];

    for (int i = 0; i < events.length; i++) {
      final ev = events[i];
      final checkIn = normalizeDate(ev['DTSTART'] ?? '');
      final checkOut = normalizeDate(ev['DTEND'] ?? '');
      if (checkIn == null || checkOut == null) continue;
      final inDt = DateTime.tryParse(checkIn);
      final outDt = DateTime.tryParse(checkOut);
      if (inDt == null || outDt == null || !outDt.isAfter(inDt)) continue;

      final nights = outDt.difference(inDt).inDays.clamp(1, 365);
      final rawSummary = (ev['SUMMARY'] ?? '').trim();
      final rawDesc = (ev['DESCRIPTION'] ?? '').trim();
      final rawStatus = (ev['STATUS'] ?? '').trim().toUpperCase();
      final combinedText = '$rawSummary\n$rawDesc';

      final isCancelled = rawStatus == 'CANCELLED' ||
          rawSummary.toLowerCase().contains('cancel');

      // Extract external Booking/Reservation ID from DESCRIPTION or UID
      String extId = '';
      final refMatch = RegExp(
        r'(?:Booking\s*(?:ID|Ref|#)|Reservation\s*(?:ID|#)|Confirmation)\s*[:#-]?\s*([A-Za-z0-9_-]{4,})',
        caseSensitive: false,
      ).firstMatch(combinedText);
      if (refMatch != null) {
        extId = refMatch.group(1)!.trim();
      } else if ((ev['UID'] ?? '').trim().isNotEmpty) {
        extId = ev['UID']!.trim();
      } else {
        extId = '${channelCode}_${checkIn}_$i';
      }

      // Extract optional Room number if mentioned in summary/description
      String resolvedRoom = (assignedRoomNumber ?? '').trim();
      if (resolvedRoom.isEmpty) {
        final roomMatch = RegExp(r'\bRoom\s*[:#-]?\s*(\d{3})\b', caseSensitive: false)
            .firstMatch(combinedText);
        if (roomMatch != null) {
          final cand = roomMatch.group(1)!;
          if (rooms.any((r) => r.roomNumber == cand)) {
            resolvedRoom = cand;
          }
        }
      }
      if (resolvedRoom.isEmpty) {
        resolvedRoom = fallbackRoom?.roomNumber ?? '';
      }

      final roomObj = rooms.firstWhere(
        (r) => r.roomNumber == resolvedRoom,
        orElse: () => fallbackRoom ??
            Room(
              id: 'r_agoda',
              roomNumber: resolvedRoom.isNotEmpty ? resolvedRoom : '101',
              floor: 1,
              status: 'CLEAN',
              roomTypeName: 'Deluxe AC Room',
              basePrice: 2000,
            ),
      );

      // Extract guest name cleanly from SUMMARY
      String guestName = rawSummary
          .replaceFirst(RegExp(r'^(Reserved|Booked|Booking|Agoda|Closed|Blocked)\s*[-–:]\s*', caseSensitive: false), '')
          .replaceAll(RegExp(r'\(Room\s*\d+\)', caseSensitive: false), '')
          .replaceAll(RegExp(r'Room\s*\d+\s*[-–:]?', caseSensitive: false), '')
          .trim();
      final lowerGuest = guestName.toLowerCase();
      if (guestName.isEmpty ||
          lowerGuest == 'reserved' ||
          lowerGuest == 'not available' ||
          lowerGuest == 'closed' ||
          lowerGuest == 'blocked' ||
          lowerGuest == 'agoda' ||
          lowerGuest == 'agoda.com') {
        guestName = '$channelName Booking';
      }

      // Optional phone/email inside description (some iCal feeds include them)
      final emailMatch = RegExp(r'[\w.+-]+@[\w.-]+\.[a-zA-Z]{2,}').firstMatch(rawDesc);
      final phoneMatch = RegExp(r'(?:Phone|Tel|Mobile)\s*[:#-]?\s*(\+?[0-9\-\s]{7,16})', caseSensitive: false)
          .firstMatch(rawDesc);

      final defaultNightlyGross = roomObj.basePrice * 1.05;
      results.add(
        ImportedOtaBooking(
          externalId: extId,
          guestName: guestName,
          guestEmail: emailMatch?.group(0) ?? '',
          guestPhone: phoneMatch?.group(1)?.trim(),
          checkInDate: checkIn,
          checkOutDate: checkOut,
          roomNumber: roomObj.roomNumber,
          roomTypeName: roomObj.roomTypeName,
          totalAmount: defaultNightlyGross * nights,
          status: isCancelled ? 'CANCELLED' : 'CONFIRMED',
          paymentStatus: 'PAID',
          channelCode: channelCode,
          channelName: channelName,
          notes: rawDesc.isNotEmpty ? rawDesc : 'Synced from $channelName iCal calendar',
        ),
      );
    }

    return results;
  }

  /// Parses an Agoda YCS Bookings CSV export into [ImportedOtaBooking] entries.
  static List<ImportedOtaBooking> parseAgodaCsv(
    String csvContent, {
    required List<Room> rooms,
    String? assignedRoomNumber,
    String channelCode = 'AGODA',
    String channelName = 'Agoda',
  }) {
    final rows = _parseCsvRows(csvContent);
    if (rows.length < 2) return const [];

    final headers = rows.first
        .map((h) => h
            .trim()
            .replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m.group(1)}_${m.group(2)}')
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
            .replaceAll(RegExp(r'^_+|_+$'), ''))
        .toList();

    int colIndex(List<String> candidates) {
      for (final cand in candidates) {
        final exact = headers.indexOf(cand);
        if (exact != -1) return exact;
      }
      for (final cand in candidates) {
        final partial = headers.indexWhere((h) => h.contains(cand));
        if (partial != -1) return partial;
      }
      return -1;
    }

    final idCol = colIndex(['booking_id', 'bookingid', 'reservation_id', 'reference', 'external_id', 'id']);
    final firstCol = colIndex(['customer_first_name', 'first_name', 'firstname']);
    final lastCol = colIndex(['customer_last_name', 'last_name', 'lastname']);
    final guestCol = colIndex(['guest_name', 'customer_name', 'full_name', 'guest']);
    final emailCol = colIndex(['email', 'customer_email', 'guest_email']);
    final phoneCol = colIndex(['phone', 'mobile', 'contact', 'telephone']);
    final inCol = colIndex(['arrival', 'check_in', 'checkin', 'check_in_date', 'from_date']);
    final outCol = colIndex(['departure', 'check_out', 'checkout', 'check_out_date', 'to_date']);
    final roomNumCol = colIndex(['room_number', 'room_no', 'unit']);
    final roomTypeCol = colIndex(['room_type', 'roomtype', 'category', 'room_name']);
    final adultsCol = colIndex(['adults', 'no_of_adults', 'pax']);
    final childCol = colIndex(['children', 'no_of_children']);
    final amountCol = colIndex(['total_amount', 'reference_sell_inclusive', 'total_rate', 'amount', 'total', 'net_rate']);
    final statusCol = colIndex(['status', 'booking_status']);

    if (inCol == -1 || outCol == -1) return const [];

    String cell(List<String> r, int idx) =>
        (idx >= 0 && idx < r.length) ? r[idx].trim() : '';

    final results = <ImportedOtaBooking>[];
    for (int i = 1; i < rows.length; i++) {
      final r = rows[i];
      if (r.every((c) => c.trim().isEmpty)) continue;

      final checkIn = normalizeDate(cell(r, inCol));
      final checkOut = normalizeDate(cell(r, outCol));
      if (checkIn == null || checkOut == null) continue;
      final inDt = DateTime.tryParse(checkIn);
      final outDt = DateTime.tryParse(checkOut);
      if (inDt == null || outDt == null || !outDt.isAfter(inDt)) continue;

      final nights = outDt.difference(inDt).inDays.clamp(1, 365);

      String guest = cell(r, guestCol);
      if (guest.isEmpty) {
        final fn = cell(r, firstCol);
        final ln = cell(r, lastCol);
        guest = '$fn $ln'.trim();
      }
      if (guest.isEmpty) guest = '$channelName Guest';

      final extId = cell(r, idCol).isNotEmpty
          ? cell(r, idCol)
          : '${channelCode}_CSV_${checkIn}_$i';

      final rawStatus = cell(r, statusCol).toUpperCase();
      final isCancelled = rawStatus.contains('CANCEL') || rawStatus.contains('NO_SHOW');

      final rawRoomNum = cell(r, roomNumCol);
      final rawRoomType = cell(r, roomTypeCol);
      final isNonAc = rawRoomType.toLowerCase().contains('non');
      final effectiveAssignedRoom = rawRoomNum.isNotEmpty
          ? rawRoomNum
          : (rawRoomType.isEmpty ? (assignedRoomNumber ?? '').trim() : '');
      final fallback = _pickFallbackRoom(
        rooms,
        effectiveAssignedRoom,
        preferNonAc: isNonAc && effectiveAssignedRoom.isEmpty,
        preferAc: rawRoomType.isNotEmpty && !isNonAc && effectiveAssignedRoom.isEmpty,
      );

      final roomNumber = fallback?.roomNumber ??
          (effectiveAssignedRoom.isNotEmpty ? effectiveAssignedRoom : '101');
      final roomType = fallback?.roomTypeName ??
          (isNonAc ? 'Deluxe Non-AC Room' : 'Deluxe AC Room');
      final defaultAmount = (fallback?.basePrice ?? (isNonAc ? 1700.0 : 2000.0)) * 1.05 * nights;
      final rawAmount = double.tryParse(
        cell(r, amountCol).replaceAll(RegExp(r'[^0-9.]'), ''),
      );

      results.add(
        ImportedOtaBooking(
          externalId: extId,
          guestName: guest,
          guestEmail: cell(r, emailCol),
          guestPhone: cell(r, phoneCol).isNotEmpty ? cell(r, phoneCol) : null,
          checkInDate: checkIn,
          checkOutDate: checkOut,
          roomNumber: roomNumber,
          roomTypeName: roomType,
          totalAmount: (rawAmount != null && rawAmount > 0) ? rawAmount : defaultAmount,
          adults: int.tryParse(cell(r, adultsCol))?.clamp(1, 20) ?? 2,
          children: int.tryParse(cell(r, childCol))?.clamp(0, 20) ?? 0,
          status: isCancelled ? 'CANCELLED' : 'CONFIRMED',
          paymentStatus: 'PAID',
          channelCode: channelCode,
          channelName: channelName,
          notes: 'Imported from $channelName CSV',
        ),
      );
    }

    return results;
  }

  static List<List<String>> _parseCsvRows(String input) {
    final normalized = input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final rows = <List<String>>[];
    var row = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;

    for (int i = 0; i < normalized.length; i++) {
      final ch = normalized[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < normalized.length && normalized[i + 1] == '"') {
          buf.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == ',' && !inQuotes) {
        row.add(buf.toString());
        buf.clear();
      } else if (ch == '\n' && !inQuotes) {
        row.add(buf.toString());
        rows.add(row);
        row = <String>[];
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    if (buf.isNotEmpty || row.isNotEmpty) {
      row.add(buf.toString());
      rows.add(row);
    }
    return rows;
  }

  static Room? _pickFallbackRoom(
    List<Room> rooms,
    String? preferredRoomNumber, {
    bool preferNonAc = false,
    bool preferAc = false,
  }) {
    if (rooms.isEmpty) return null;
    final pref = (preferredRoomNumber ?? '').trim();
    if (pref.isNotEmpty) {
      final idx = rooms.indexWhere((r) => r.roomNumber.trim() == pref);
      if (idx != -1) return rooms[idx];
    }
    if (preferNonAc) {
      final idx = rooms.indexWhere(
        (r) => r.roomTypeName.toLowerCase().contains('non'),
      );
      if (idx != -1) return rooms[idx];
    }
    if (preferAc) {
      final idx = rooms.indexWhere(
        (r) =>
            r.roomTypeName.toLowerCase().contains('ac') &&
            !r.roomTypeName.toLowerCase().contains('non'),
      );
      if (idx != -1) return rooms[idx];
    }
    final cleanIdx = rooms.indexWhere(
      (r) => r.status.toUpperCase() != 'MAINTENANCE' && r.status.toUpperCase() != 'DISABLED',
    );
    return cleanIdx != -1 ? rooms[cleanIdx] : rooms.first;
  }

  static String? _findAvailableRoom(
    List<Room> rooms,
    List<Reservation> existing,
    ImportedOtaBooking item,
  ) {
    bool isFree(String roomNum) {
      final inDt = DateTime.tryParse(item.checkInDate);
      final outDt = DateTime.tryParse(item.checkOutDate);
      return !existing.any((r) {
        final st = r.status.trim().toUpperCase();
        if (st == 'CANCELLED' || st == 'NO_SHOW' || st == 'CHECKED_OUT') return false;
        if (r.roomNumber.trim() != roomNum) return false;
        final rIn = DateTime.tryParse(r.checkInDate.trim());
        final rOut = DateTime.tryParse(r.checkOutDate.trim());
        if (inDt != null && outDt != null && rIn != null && rOut != null) {
          return inDt.isBefore(rOut) && outDt.isAfter(rIn);
        }
        return item.checkInDate.compareTo(r.checkOutDate) < 0 &&
            item.checkOutDate.compareTo(r.checkInDate) > 0;
      });
    }

    if (item.roomNumber.isNotEmpty && isFree(item.roomNumber)) {
      return item.roomNumber;
    }

    // Try matching category first, then any assignable room
    final preferNonAc = item.roomTypeName.toLowerCase().contains('non');
    final ordered = [
      ...rooms.where((r) =>
          r.status.toUpperCase() != 'DISABLED' &&
          r.status.toUpperCase() != 'MAINTENANCE' &&
          (r.roomTypeName.toLowerCase().contains('non') == preferNonAc)),
      ...rooms.where((r) =>
          r.status.toUpperCase() != 'DISABLED' &&
          r.status.toUpperCase() != 'MAINTENANCE' &&
          (r.roomTypeName.toLowerCase().contains('non') != preferNonAc)),
    ];
    for (final rm in ordered) {
      if (isFree(rm.roomNumber)) return rm.roomNumber;
    }
    return null;
  }

  /// Fetches an external .ics URL using the local Node bridge on localhost:5001
  /// (to avoid browser CORS blocks) or direct HTTP when CORS allows it.
  static Future<({bool ok, String? ics, String? error})> fetchIcalText(String url) async {
    final cleanUrl = url.trim();
    if (!cleanUrl.startsWith('http://') && !cleanUrl.startsWith('https://')) {
      return (ok: false, ics: null, error: 'URL must start with https:// or http://');
    }

    if (kIsWeb && ApiService.isLocalhost) {
      try {
        final resp = await http
            .post(
              Uri.parse('${Uri.base.origin}/api/ota/fetch-ical'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'url': cleanUrl}),
            )
            .timeout(const Duration(seconds: 15));
        final decoded = jsonDecode(resp.body);
        if (resp.statusCode == 200 && decoded['ok'] == true) {
          return (ok: true, ics: decoded['ics']?.toString(), error: null);
        }
        return (
          ok: false,
          ics: null,
          error: decoded['error']?.toString() ?? 'Failed to fetch iCal feed (${resp.statusCode})',
        );
      } catch (e) {
        return (ok: false, ics: null, error: 'Local iCal bridge error: $e');
      }
    }

    try {
      final resp = await http.get(Uri.parse(cleanUrl)).timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200 && resp.body.contains('BEGIN:VCALENDAR')) {
        return (ok: true, ics: resp.body, error: null);
      }
      return (
        ok: false,
        ics: null,
        error: 'Feed returned HTTP ${resp.statusCode} or invalid .ics data.',
      );
    } catch (_) {
      return (
        ok: false,
        ics: null,
        error: 'Browser security (CORS) blocked fetching that Agoda URL directly on live hosting. '
            'Download the .ics or YCS .csv file from Agoda and import it below, OR run Sync from localhost:5001.',
      );
    }
  }

  /// Imports parsed OTA bookings into Firebase RTDB/local PMS, deduplicating by
  /// [otaReservationId] or exact overlapping room+dates.
  static Future<OtaImportResult> importBookings(
    List<ImportedOtaBooking> items, {
    ApiService? apiService,
  }) async {
    final api = apiService ?? ApiService();
    final rooms = ConfigService().rooms.isNotEmpty
        ? ConfigService().rooms
        : await api.getRooms();
    final existing = List<Reservation>.from(await api.getReservations());

    int imported = 0;
    int skipped = 0;
    int cancelled = 0;
    int failed = 0;
    final details = <String>[];

    for (final item in items) {
      final existingIdx = existing.indexWhere((r) {
        if ((r.otaReservationId ?? '').trim().isNotEmpty &&
            r.otaReservationId!.trim() == item.externalId.trim() &&
            r.channelCode.toUpperCase() == item.channelCode.toUpperCase()) {
          return true;
        }
        return r.status.toUpperCase() != 'CANCELLED' &&
            r.roomNumber.trim() == item.roomNumber.trim() &&
            r.checkInDate.trim() == item.checkInDate.trim() &&
            r.checkOutDate.trim() == item.checkOutDate.trim() &&
            r.channelCode.toUpperCase() == item.channelCode.toUpperCase();
      });

      if (existingIdx != -1) {
        final match = existing[existingIdx];
        if (item.status == 'CANCELLED' && match.status.toUpperCase() != 'CANCELLED') {
          await api.cancelReservation(
            reservationId: match.id,
            reason: 'Cancelled via ${item.channelName} Calendar Sync',
          );
          cancelled++;
          details.add('Cancelled #${match.reservationNumber} (${match.guestName})');
        } else {
          skipped++;
        }
        continue;
      }

      if (item.status == 'CANCELLED') {
        skipped++;
        continue;
      }

      final assignedRoom = _findAvailableRoom(rooms, existing, item);
      if (assignedRoom == null) {
        failed++;
        details.add(
          'Skipped ${item.guestName} (${item.checkInDate} → ${item.checkOutDate}): no free room available',
        );
        continue;
      }

      final roomObj = rooms.firstWhere(
        (r) => r.roomNumber == assignedRoom,
        orElse: () => Room(
          id: 'rm_$assignedRoom',
          roomNumber: assignedRoom,
          floor: 1,
          status: 'CLEAN',
          roomTypeName: item.roomTypeName,
          basePrice: 2000,
        ),
      );

      final ts = DateTime.now().millisecondsSinceEpoch + imported;
      final resNum =
          'VP-${DateTime.now().year % 100}-${((ts + imported * 17) % 900000) + 100000}';
      final newRes = Reservation(
        id: 'res_ota_$ts',
        reservationNumber: resNum,
        guestName: item.guestName,
        guestEmail: item.guestEmail,
        guestPhone: item.guestPhone,
        adults: item.adults,
        children: item.children,
        checkInDate: item.checkInDate,
        checkOutDate: item.checkOutDate,
        status: 'CONFIRMED',
        totalAmount: item.totalAmount,
        paymentStatus: item.paymentStatus,
        otaReservationId: item.externalId,
        specialRequests: item.notes,
        roomNumber: assignedRoom,
        roomTypeName: roomObj.roomTypeName,
        channelName: item.channelName,
        channelCode: item.channelCode,
      );

      final ok = await api.createReservation(newRes);
      if (ok) {
        existing.add(newRes);
        imported++;
        details.add(
          'Imported ${item.guestName} → Room $assignedRoom (${item.checkInDate} → ${item.checkOutDate})',
        );
      } else {
        failed++;
        details.add(
          'Could not save ${item.guestName} on Room $assignedRoom (${item.checkInDate} → ${item.checkOutDate})',
        );
      }
    }

    if (imported > 0 || cancelled > 0) {
      final auth = AuthService();
      await AuditService().logEvent(
        actor: auth.isAuthenticated
            ? '${auth.currentUser.name} (${auth.currentUser.roleCode})'
            : 'OTA Channel Sync',
        action: 'AGODA_CALENDAR_IMPORT',
        entity: 'OTA Sync',
        desc:
            'Agoda calendar sync imported $imported booking(s), cancelled $cancelled, skipped $skipped duplicate(s).',
        category: 'OTA',
      );
    }

    return OtaImportResult(
      parsedCount: items.length,
      importedCount: imported,
      skippedDuplicates: skipped,
      cancelledCount: cancelled,
      failedCount: failed,
      details: details,
    );
  }
}
