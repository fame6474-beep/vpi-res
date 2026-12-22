class Room {
  final String id;
  final String roomNumber;
  final int floor;
  final String status; // 'CLEAN', 'DIRTY', 'OCCUPIED', 'INSPECTED', 'MAINTENANCE'
  final String roomTypeId;
  final String roomTypeCode;
  final String roomTypeName;
  final double basePrice;
  final Map<String, String> otaMappings;

  Room({
    required this.id,
    required this.roomNumber,
    required this.floor,
    required this.status,
    this.roomTypeId = '',
    this.roomTypeCode = '',
    required this.roomTypeName,
    required this.basePrice,
    this.otaMappings = const {},
  });

  factory Room.fromJson(Map<String, dynamic> json) {
    final rt = json['roomType'] as Map<String, dynamic>?;
    final rawPrice = json['basePrice'] ?? rt?['basePrice'];
    final rawMappings = json['otaMappings'];
    final Map<String, String> parsedMappings = {};
    if (rawMappings is Map) {
      for (final entry in rawMappings.entries) {
        final k = entry.key.toString();
        final v = entry.value?.toString().trim() ?? '';
        if (v.isNotEmpty) parsedMappings[k] = v;
      }
    }
    return Room(
      id: json['id']?.toString() ?? '',
      roomNumber: json['roomNumber']?.toString() ?? '',
      floor: (json['floor'] as num?)?.toInt() ?? 1,
      status: json['status']?.toString() ?? 'CLEAN',
      roomTypeId: json['roomTypeId']?.toString() ?? rt?['id']?.toString() ?? '',
      roomTypeCode: json['roomTypeCode']?.toString() ?? rt?['code']?.toString() ?? '',
      roomTypeName: json['roomTypeName']?.toString() ?? rt?['name']?.toString() ?? 'Deluxe Room',
      basePrice: rawPrice != null
          ? (rawPrice as num).toDouble()
          : (json['roomTypeName']?.toString().toLowerCase().contains('non') == true ? 1700.0 : 2000.0),
      otaMappings: parsedMappings,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'roomNumber': roomNumber,
    'floor': floor,
    'status': status,
    'roomTypeId': roomTypeId,
    'roomTypeCode': roomTypeCode,
    'roomTypeName': roomTypeName,
    'basePrice': basePrice,
    if (otaMappings.isNotEmpty) 'otaMappings': otaMappings,
  };

  Room copyWith({
    String? id,
    String? roomNumber,
    int? floor,
    String? status,
    String? roomTypeId,
    String? roomTypeCode,
    String? roomTypeName,
    double? basePrice,
    Map<String, String>? otaMappings,
  }) {
    return Room(
      id: id ?? this.id,
      roomNumber: roomNumber ?? this.roomNumber,
      floor: floor ?? this.floor,
      status: status ?? this.status,
      roomTypeId: roomTypeId ?? this.roomTypeId,
      roomTypeCode: roomTypeCode ?? this.roomTypeCode,
      roomTypeName: roomTypeName ?? this.roomTypeName,
      basePrice: basePrice ?? this.basePrice,
      otaMappings: otaMappings ?? this.otaMappings,
    );
  }
}

class GuestIdProof {
  final String id;
  final String guestName;
  final String idType;
  final String idNumber;
  final String? frontUrl;
  final String? backUrl;

  const GuestIdProof({
    required this.id,
    required this.guestName,
    this.idType = 'Aadhaar Card',
    this.idNumber = '',
    this.frontUrl,
    this.backUrl,
  });

  factory GuestIdProof.fromJson(Map<String, dynamic> json) => GuestIdProof(
    id: json['id']?.toString() ?? '',
    guestName: json['guestName']?.toString() ?? json['name']?.toString() ?? '',
    idType: json['idType']?.toString() ?? json['idScanType']?.toString() ?? 'Aadhaar Card',
    idNumber: json['idNumber']?.toString() ?? json['idProofNumber']?.toString() ?? '',
    frontUrl: json['frontUrl']?.toString() ?? json['idScanUrl']?.toString(),
    backUrl: json['backUrl']?.toString() ?? json['idScanBackUrl']?.toString(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'guestName': guestName,
    'idType': idType,
    'idNumber': idNumber,
    if (frontUrl != null) 'frontUrl': frontUrl,
    if (backUrl != null) 'backUrl': backUrl,
  };

  GuestIdProof copyWith({
    String? id,
    String? guestName,
    String? idType,
    String? idNumber,
    String? frontUrl,
    String? backUrl,
  }) {
    return GuestIdProof(
      id: id ?? this.id,
      guestName: guestName ?? this.guestName,
      idType: idType ?? this.idType,
      idNumber: idNumber ?? this.idNumber,
      frontUrl: frontUrl ?? this.frontUrl,
      backUrl: backUrl ?? this.backUrl,
    );
  }
}

class Reservation {
  final String id;
  final String reservationNumber;
  final String guestName;
  final String guestEmail;
  final String? guestPhone;
  final int adults;
  final int children;
  final String checkInDate;
  final String checkOutDate;
  final String status; // 'CONFIRMED', 'CHECKED_IN', 'CHECKED_OUT', 'CANCELLED'
  final double totalAmount;
  final String paymentStatus; // 'PAID', 'PENDING', 'PARTIAL'
  final String? otaReservationId;
  final String? specialRequests;
  final String roomNumber;
  final String roomTypeName;
  final String channelName;
  final String channelCode;
  final String? idScanUrl;
  final String? idScanBackUrl;
  final String? idScanType;
  final String? idProofNumber;
  final bool idVerified;
  final String? invoiceNumber;
  final String? invoiceGuestName;
  final double paidAmount;
  final List<Map<String, dynamic>> paymentHistory;
  final String? checkoutPaymentMethod;
  final String? checkoutNotes;
  final String? photoUrl;
  final List<GuestIdProof> additionalGuests;
  final String? originalCheckOutDate;
  final double? originalTotalAmount;
  final String? lastExtendedAt;
  final String? groupId;

  String get effectiveInvoiceGuestName =>
      (invoiceGuestName != null && invoiceGuestName!.trim().isNotEmpty)
          ? invoiceGuestName!.trim()
          : guestName;

  int get stayDays {
    final inDt = DateTime.tryParse(checkInDate);
    final outDt = DateTime.tryParse(checkOutDate);
    if (inDt != null && outDt != null) {
      final diff = outDt.difference(inDt).inDays;
      return diff > 0 ? diff : 1;
    }
    return 1;
  }

  String get effectiveCheckoutPaymentMethod {
    if (checkoutPaymentMethod != null &&
        checkoutPaymentMethod!.trim().isNotEmpty) {
      return checkoutPaymentMethod!.trim();
    }
    if (checkoutNotes != null && checkoutNotes!.isNotEmpty) {
      final match = RegExp(
        r'\bvia\s+(UPI|Cash|Card|Bank Transfer|Pre-Paid)\b',
        caseSensitive: false,
      ).firstMatch(checkoutNotes!);
      if (match != null) {
        final raw = match.group(1)!.trim();
        switch (raw.toLowerCase()) {
          case 'upi':
            return 'UPI';
          case 'cash':
            return 'Cash';
          case 'card':
            return 'Card';
          case 'bank transfer':
            return 'Bank Transfer';
          case 'pre-paid':
            return 'Pre-Paid';
        }
        return raw;
      }
    }
    for (final c in extraCharges) {
      if (c['settled'] == true) {
        final cm = (c['collectedMethod'] ?? '').toString().trim();
        if (cm.isNotEmpty) return cm;
      }
    }
    if (paymentHistory.isNotEmpty) {
      final lastMethod = (paymentHistory.last['method'] ?? '').toString().trim();
      if (lastMethod.isNotEmpty) return lastMethod;
    }
    if (paymentStatus.trim().toUpperCase() == 'PAID') {
      return 'Pre-Paid';
    }
    if (paymentStatus.trim().toUpperCase() == 'PARTIAL') {
      return 'Partial';
    }
    return 'Pending';
  }

  /// Aggregates room occupancy counts & stay days by guest / group booking.
  static List<GuestOccupancySummary> summarizeOccupancy(
    List<Reservation> reservations,
  ) {
    final active = reservations
        .where((r) => r.status.trim().toUpperCase() != 'CANCELLED')
        .toList();
    final Map<String, List<Reservation>> grouped = {};
    for (final r in active) {
      final key = r.isMultiRoomOrGroup
          ? 'grp:${r.baseGroupNumber}'
          : 'gst:${r.guestName.trim().toLowerCase()}|${(r.guestPhone ?? '').trim()}';
      grouped.putIfAbsent(key, () => []).add(r);
    }

    final summaries = <GuestOccupancySummary>[];
    for (final entries in grouped.values) {
      final first = entries.first;
      final roomSet = <String>[];
      int totalRoomDays = 0;
      double totalBilling = 0;
      final payModes = <String>[];
      DateTime? minIn;
      DateTime? maxOut;

      for (final r in entries) {
        final rm = r.roomNumber.trim();
        if (rm.isNotEmpty && !roomSet.contains(rm)) {
          roomSet.add(rm);
        }
        totalRoomDays += r.stayDays;
        totalBilling += r.grandTotal;
        final mode = r.effectiveCheckoutPaymentMethod;
        if (!payModes.contains(mode)) {
          payModes.add(mode);
        }
        final inDt = DateTime.tryParse(r.checkInDate);
        final outDt = DateTime.tryParse(r.checkOutDate);
        if (inDt != null && (minIn == null || inDt.isBefore(minIn))) {
          minIn = inDt;
        }
        if (outDt != null && (maxOut == null || outDt.isAfter(maxOut))) {
          maxOut = outDt;
        }
      }

      roomSet.sort((a, b) {
        final ai = int.tryParse(a);
        final bi = int.tryParse(b);
        if (ai != null && bi != null) return ai.compareTo(bi);
        return a.compareTo(b);
      });

      final maxSingleStayDays = entries.fold<int>(
        1,
        (maxVal, r) => r.stayDays > maxVal ? r.stayDays : maxVal,
      );
      final dateLabel = entries.length == 1
          ? '${first.checkInDate} -> ${first.checkOutDate}'
          : '${minIn != null ? minIn.toIso8601String().split('T').first : first.checkInDate} -> ${maxOut != null ? maxOut.toIso8601String().split('T').first : first.checkOutDate}';

      summaries.add(
        GuestOccupancySummary(
          guestName: first.effectiveInvoiceGuestName,
          roomNumbers: roomSet,
          roomsOccupiedCount: roomSet.length,
          stayCount: entries.length,
          daysPerStay: maxSingleStayDays,
          totalRoomDays: totalRoomDays,
          dateRangeLabel: dateLabel,
          checkoutPaymentMode: payModes.join(' / '),
          totalBilling: totalBilling,
        ),
      );
    }

    summaries.sort((a, b) => b.totalRoomDays.compareTo(a.totalRoomDays));
    return summaries;
  }

  bool get isMultiRoomOrGroup {
    if (groupId != null && groupId!.isNotEmpty) return true;
    if (RegExp(r'-[A-Z]$').hasMatch(reservationNumber)) return true;
    if (specialRequests?.contains('Multi-Room Booking') ?? false) return true;
    return false;
  }

  String get baseGroupNumber {
    if (groupId != null && groupId!.isNotEmpty) return groupId!;
    final match = RegExp(r'^(VP-\d+-\d+)-[A-Z]$').firstMatch(reservationNumber);
    if (match != null) return match.group(1)!;
    return reservationNumber;
  }

  bool get isExtended {
    if (originalCheckOutDate != null && originalCheckOutDate!.isNotEmpty && originalCheckOutDate != checkOutDate) {
      return true;
    }
    return specialRequests?.contains('[Stay extended by') ?? false;
  }

  Map<String, dynamic>? get extensionDetails {
    if (originalCheckOutDate != null && originalCheckOutDate!.isNotEmpty && originalCheckOutDate != checkOutDate) {
      final currentOutDt = DateTime.tryParse(checkOutDate);
      final origOutDt = DateTime.tryParse(originalCheckOutDate!);
      int extraNights = 1;
      if (currentOutDt != null && origOutDt != null) {
        extraNights = currentOutDt.difference(origOutDt).inDays.clamp(1, 365);
      }
      final double origAmt = originalTotalAmount ?? totalAmount;
      return {
        'originalCheckOutDate': originalCheckOutDate!,
        'originalTotalAmount': origAmt,
        'extraNights': extraNights,
        'extraAmount': (totalAmount - origAmt).clamp(0.0, totalAmount),
      };
    }
    if (specialRequests != null && specialRequests!.contains('[Stay extended by')) {
      final match = RegExp(r'\[Stay extended by (\d+) night\(s\) to (\d{4}-\d{2}-\d{2}) \(\+₹([0-9.]+)\)').firstMatch(specialRequests!);
      if (match != null) {
        final extraNights = int.tryParse(match.group(1) ?? '1') ?? 1;
        final targetOut = match.group(2) ?? '';
        final extraAmt = double.tryParse(match.group(3) ?? '0') ?? 0.0;
        final currentOutDt = DateTime.tryParse(checkOutDate);
        if (currentOutDt != null && targetOut == checkOutDate) {
          final prevDt = currentOutDt.subtract(Duration(days: extraNights));
          final origOut = '${prevDt.year.toString().padLeft(4, '0')}-${prevDt.month.toString().padLeft(2, '0')}-${prevDt.day.toString().padLeft(2, '0')}';
          return {
            'originalCheckOutDate': origOut,
            'originalTotalAmount': (totalAmount - extraAmt).clamp(0.0, totalAmount),
            'extraNights': extraNights,
            'extraAmount': extraAmt,
          };
        }
      }
    }
    return null;
  }

  Reservation({
    required this.id,
    required this.reservationNumber,
    required this.guestName,
    required this.guestEmail,
    this.guestPhone,
    required this.adults,
    required this.children,
    required this.checkInDate,
    required this.checkOutDate,
    required this.status,
    required this.totalAmount,
    required this.paymentStatus,
    this.otaReservationId,
    this.specialRequests,
    required this.roomNumber,
    required this.roomTypeName,
    required this.channelName,
    required this.channelCode,
    this.idScanUrl,
    this.idScanBackUrl,
    this.idScanType,
    this.idProofNumber,
    this.idVerified = false,
    this.invoiceNumber,
    this.invoiceGuestName,
    this.paidAmount = 0.0,
    this.paymentHistory = const [],
    this.checkoutPaymentMethod,
    this.checkoutNotes,
    this.photoUrl,
    this.additionalGuests = const [],
    this.originalCheckOutDate,
    this.originalTotalAmount,
    this.lastExtendedAt,
    this.groupId,
    this.extraCharges = const [],
    this.additionalCharges = 0.0,
  });

  final List<Map<String, dynamic>> extraCharges;
  final double additionalCharges;

  double get extraChargesTotal => extraCharges.isNotEmpty
      ? extraCharges.fold<double>(
          0.0, (s, c) => s + ((c['amount'] as num?)?.toDouble() ?? 0.0))
      : additionalCharges;

  double get unpaidExtraChargesTotal => extraCharges.isNotEmpty
      ? extraCharges.fold<double>(
          0.0,
          (s, c) =>
              s +
              ((c['settled'] == false ||
                      (c['settled'] == null && status != 'CHECKED_OUT'))
                  ? ((c['amount'] as num?)?.toDouble() ?? 0.0)
                  : 0.0))
      : (status == 'CHECKED_OUT' && paymentStatus == 'PAID'
          ? 0.0
          : additionalCharges);

  bool get isPaid => paymentStatus.trim().toUpperCase() == 'PAID';

  bool get isPartial =>
      !isPaid &&
      (paymentStatus.trim().toUpperCase() == 'PARTIAL' ||
          paidAmount > 0.01 ||
          settledExtraChargesTotal > 0.01);

  double get settledExtraChargesTotal => extraCharges.isNotEmpty
      ? extraCharges.fold<double>(
          0.0,
          (s, c) =>
              s +
              (c['settled'] == true
                  ? ((c['amount'] as num?)?.toDouble() ?? 0.0)
                  : 0.0),
        )
      : (status == 'CHECKED_OUT' && isPaid ? additionalCharges : 0.0);

  double get effectiveRoomPaidAmount =>
      isPaid ? totalAmount : paidAmount.clamp(0.0, totalAmount);

  double get unpaidRoomAmount {
    final rem = totalAmount - effectiveRoomPaidAmount;
    return rem <= 0.01 ? 0.0 : rem;
  }

  double get partialExtrasCredit =>
      paidAmount > totalAmount ? (paidAmount - totalAmount).clamp(0.0, unpaidExtraChargesTotal) : 0.0;

  double get effectivePaidTotal {
    if (isPaid) {
      return (totalAmount + settledExtraChargesTotal + partialExtrasCredit)
          .clamp(0.0, grandTotal);
    }
    return (paidAmount + settledExtraChargesTotal).clamp(0.0, grandTotal);
  }

  bool get hasUnpaidExtras => (unpaidExtraChargesTotal - partialExtrasCredit) > 0.01;

  double get unpaidBalanceTotal {
    final remaining = grandTotal - effectivePaidTotal;
    return remaining <= 0.01 ? 0.0 : remaining;
  }

  double get grandTotal => totalAmount + extraChargesTotal;

  factory Reservation.fromJson(Map<String, dynamic> json) {
    final rawRoom = json['room'];
    final rawRoomType = json['roomType'];
    final rawChannel = json['channel'];

    final rNum = json['roomNumber']?.toString() ??
        (rawRoom is Map ? rawRoom['roomNumber']?.toString() : null) ??
        '101';
    final rtName = json['roomTypeName']?.toString() ??
        (rawRoomType is Map ? rawRoomType['name']?.toString() : null) ??
        'Deluxe Room';
    final chName = json['channelName']?.toString() ??
        (rawChannel is Map ? rawChannel['name']?.toString() : null) ??
        'Direct Portal';
    final chCode = json['channelCode']?.toString() ??
        (rawChannel is Map ? rawChannel['code']?.toString() : null) ??
        'DIRECT';

    return Reservation(
      id: json['id']?.toString() ?? '',
      reservationNumber: json['reservationNumber']?.toString() ?? 'VP-001',
      guestName: json['guestName']?.toString() ?? 'Guest',
      guestEmail: json['guestEmail']?.toString() ?? '',
      guestPhone: json['guestPhone']?.toString(),
      adults: (json['adults'] as num?)?.toInt() ?? 1,
      children: (json['children'] as num?)?.toInt() ?? 0,
      checkInDate: json['checkInDate']?.toString() ?? '',
      checkOutDate: json['checkOutDate']?.toString() ?? '',
      status: json['status']?.toString() ?? 'CONFIRMED',
      totalAmount: (json['totalAmount'] as num?)?.toDouble() ?? 0.0,
      paymentStatus: json['paymentStatus']?.toString() ?? 'PENDING',
      otaReservationId: json['otaReservationId']?.toString(),
      specialRequests: json['specialRequests']?.toString(),
      roomNumber: rNum,
      roomTypeName: rtName,
      channelName: chName,
      channelCode: chCode,
      idScanUrl: json['idScanUrl']?.toString(),
      idScanBackUrl: json['idScanBackUrl']?.toString(),
      idScanType: json['idScanType']?.toString(),
      idProofNumber: json['idProofNumber']?.toString(),
      idVerified: json['idVerified'] == true || (json['idScanUrl'] != null && json['idScanUrl'].toString().isNotEmpty) || (json['idScanBackUrl'] != null && json['idScanBackUrl'].toString().isNotEmpty),
      invoiceNumber: json['invoiceNumber']?.toString(),
      invoiceGuestName: json['invoiceGuestName']?.toString(),
      paidAmount: (json['paidAmount'] as num?)?.toDouble() ?? 0.0,
      paymentHistory: (json['paymentHistory'] is List)
          ? (json['paymentHistory'] as List)
              .whereType<Map>()
              .map((p) => Map<String, dynamic>.from(p))
              .toList()
          : const [],
      checkoutPaymentMethod: json['checkoutPaymentMethod']?.toString(),
      checkoutNotes: json['checkoutNotes']?.toString(),
      photoUrl: json['photoUrl']?.toString(),
      additionalGuests: (json['additionalGuests'] is List)
          ? (json['additionalGuests'] as List)
              .whereType<Map>()
              .map((g) => GuestIdProof.fromJson(Map<String, dynamic>.from(g)))
              .toList()
          : const [],
      originalCheckOutDate: json['originalCheckOutDate']?.toString(),
      originalTotalAmount: (json['originalTotalAmount'] as num?)?.toDouble(),
      lastExtendedAt: json['lastExtendedAt']?.toString(),
      groupId: json['groupId']?.toString(),
      extraCharges: (json['extraCharges'] is List)
          ? (json['extraCharges'] as List)
              .whereType<Map>()
              .map((c) => Map<String, dynamic>.from(c))
              .toList()
          : const [],
      additionalCharges: (json['additionalCharges'] as num?)?.toDouble() ?? 0.0,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'reservationNumber': reservationNumber,
    'guestName': guestName,
    'guestEmail': guestEmail,
    'guestPhone': guestPhone,
    'adults': adults,
    'children': children,
    'checkInDate': checkInDate,
    'checkOutDate': checkOutDate,
    'status': status,
    'totalAmount': totalAmount,
    'paymentStatus': paymentStatus,
    'otaReservationId': otaReservationId,
    'specialRequests': specialRequests,
    'roomNumber': roomNumber,
    'roomTypeName': roomTypeName,
    'channelName': channelName,
    'channelCode': channelCode,
    'idScanUrl': idScanUrl,
    'idScanBackUrl': idScanBackUrl,
    'idScanType': idScanType,
    'idProofNumber': idProofNumber,
    'idVerified': idVerified,
    'invoiceNumber': invoiceNumber,
    if (invoiceGuestName != null && invoiceGuestName!.trim().isNotEmpty)
      'invoiceGuestName': invoiceGuestName!.trim(),
    if (paidAmount > 0) 'paidAmount': paidAmount,
    if (paymentHistory.isNotEmpty) 'paymentHistory': paymentHistory,
    if (checkoutPaymentMethod != null &&
        checkoutPaymentMethod!.trim().isNotEmpty)
      'checkoutPaymentMethod': checkoutPaymentMethod!.trim(),
    if (checkoutNotes != null && checkoutNotes!.trim().isNotEmpty)
      'checkoutNotes': checkoutNotes!.trim(),
    'photoUrl': photoUrl,
    'additionalGuests': additionalGuests.map((g) => g.toJson()).toList(),
    if (originalCheckOutDate != null) 'originalCheckOutDate': originalCheckOutDate,
    if (originalTotalAmount != null) 'originalTotalAmount': originalTotalAmount,
    if (lastExtendedAt != null) 'lastExtendedAt': lastExtendedAt,
    if (groupId != null) 'groupId': groupId,
    if (extraCharges.isNotEmpty) 'extraCharges': extraCharges,
    if (additionalCharges > 0) 'additionalCharges': additionalCharges,
  };

  Reservation copyWith({
    String? id,
    String? reservationNumber,
    String? guestName,
    String? guestEmail,
    String? guestPhone,
    int? adults,
    int? children,
    String? checkInDate,
    String? checkOutDate,
    String? status,
    double? totalAmount,
    String? paymentStatus,
    String? otaReservationId,
    String? specialRequests,
    String? roomNumber,
    String? roomTypeName,
    String? channelName,
    String? channelCode,
    String? idScanUrl,
    String? idScanBackUrl,
    String? idScanType,
    String? idProofNumber,
    bool? idVerified,
    String? invoiceNumber,
    bool clearInvoiceNumber = false,
    String? invoiceGuestName,
    bool clearInvoiceGuestName = false,
    double? paidAmount,
    List<Map<String, dynamic>>? paymentHistory,
    String? checkoutPaymentMethod,
    String? checkoutNotes,
    String? photoUrl,
    List<GuestIdProof>? additionalGuests,
    String? originalCheckOutDate,
    double? originalTotalAmount,
    String? lastExtendedAt,
    String? groupId,
    List<Map<String, dynamic>>? extraCharges,
    double? additionalCharges,
    bool clearExtension = false,
  }) {
    return Reservation(
      id: id ?? this.id,
      reservationNumber: reservationNumber ?? this.reservationNumber,
      guestName: guestName ?? this.guestName,
      guestEmail: guestEmail ?? this.guestEmail,
      guestPhone: guestPhone ?? this.guestPhone,
      adults: adults ?? this.adults,
      children: children ?? this.children,
      checkInDate: checkInDate ?? this.checkInDate,
      checkOutDate: checkOutDate ?? this.checkOutDate,
      status: status ?? this.status,
      totalAmount: totalAmount ?? this.totalAmount,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      otaReservationId: otaReservationId ?? this.otaReservationId,
      specialRequests: specialRequests ?? this.specialRequests,
      roomNumber: roomNumber ?? this.roomNumber,
      roomTypeName: roomTypeName ?? this.roomTypeName,
      channelName: channelName ?? this.channelName,
      channelCode: channelCode ?? this.channelCode,
      idScanUrl: idScanUrl ?? this.idScanUrl,
      idScanBackUrl: idScanBackUrl ?? this.idScanBackUrl,
      idScanType: idScanType ?? this.idScanType,
      idProofNumber: idProofNumber ?? this.idProofNumber,
      idVerified: idVerified ?? this.idVerified,
      invoiceNumber: clearInvoiceNumber
          ? null
          : (invoiceNumber ?? this.invoiceNumber),
      invoiceGuestName: clearInvoiceGuestName
          ? null
          : (invoiceGuestName ?? this.invoiceGuestName),
      paidAmount: paidAmount ?? this.paidAmount,
      paymentHistory: paymentHistory ?? this.paymentHistory,
      checkoutPaymentMethod:
          checkoutPaymentMethod ?? this.checkoutPaymentMethod,
      checkoutNotes: checkoutNotes ?? this.checkoutNotes,
      photoUrl: photoUrl ?? this.photoUrl,
      additionalGuests: additionalGuests ?? this.additionalGuests,
      originalCheckOutDate: clearExtension ? null : (originalCheckOutDate ?? this.originalCheckOutDate),
      originalTotalAmount: clearExtension ? null : (originalTotalAmount ?? this.originalTotalAmount),
      lastExtendedAt: clearExtension ? null : (lastExtendedAt ?? this.lastExtendedAt),
      groupId: groupId ?? this.groupId,
      extraCharges: extraCharges ?? this.extraCharges,
      additionalCharges: additionalCharges ?? this.additionalCharges,
    );
  }

  List<GuestIdProof> get allGuestIds {
    final list = <GuestIdProof>[];
    if ((idScanUrl != null && idScanUrl!.isNotEmpty) ||
        (idScanBackUrl != null && idScanBackUrl!.isNotEmpty) ||
        (idProofNumber != null && idProofNumber!.isNotEmpty)) {
      list.add(GuestIdProof(
        id: 'primary',
        guestName: guestName.isNotEmpty ? guestName : 'Primary Guest',
        idType: idScanType ?? 'Aadhaar Card',
        idNumber: idProofNumber ?? '',
        frontUrl: idScanUrl,
        backUrl: idScanBackUrl,
      ));
    }
    list.addAll(additionalGuests);
    return list;
  }
}

class GuestOccupancySummary {
  final String guestName;
  final List<String> roomNumbers;
  final int roomsOccupiedCount;
  final int stayCount;
  final int daysPerStay;
  final int totalRoomDays;
  final String dateRangeLabel;
  final String checkoutPaymentMode;
  final double totalBilling;

  const GuestOccupancySummary({
    required this.guestName,
    required this.roomNumbers,
    required this.roomsOccupiedCount,
    required this.stayCount,
    required this.daysPerStay,
    required this.totalRoomDays,
    required this.dateRangeLabel,
    required this.checkoutPaymentMode,
    required this.totalBilling,
  });
}

class RoomCatalogItem {
  final String id;
  final String code;
  final String name;
  final String description;
  final double price;
  final int maxOccupancy;
  final int totalUnits;
  final String imageUrl;
  final List<String> amenities;

  RoomCatalogItem({
    this.id = '',
    required this.code,
    required this.name,
    required this.description,
    required this.price,
    required this.maxOccupancy,
    this.totalUnits = 3,
    required this.imageUrl,
    required this.amenities,
  });

  factory RoomCatalogItem.fromJson(Map<String, dynamic> json) {
    List<String> parsedAmenities = [];
    final rawAmenities = json['amenities'];
    if (rawAmenities is List) {
      parsedAmenities = rawAmenities.map((e) => e.toString()).toList();
    } else if (rawAmenities is String && rawAmenities.isNotEmpty) {
      // Simple bracket parser without pulling extra deps
      final cleaned = rawAmenities.replaceAll('[', '').replaceAll(']', '').replaceAll('"', '');
      if (cleaned.trim().isNotEmpty) {
        parsedAmenities = cleaned.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      }
    }
    return RoomCatalogItem(
      id: json['id']?.toString() ?? '',
      code: json['code']?.toString() ?? 'STD',
      name: json['name']?.toString() ?? 'Resort Room',
      description: json['description']?.toString() ?? '',
      price: (json['basePrice'] as num?)?.toDouble() ??
          (json['price'] as num?)?.toDouble() ??
          (json['name']?.toString().toLowerCase().contains('non') == true ? 1700.0 : 2000.0),
      maxOccupancy: (json['maxOccupancy'] as num?)?.toInt() ?? 2,
      totalUnits: (json['totalUnits'] as num?)?.toInt() ?? 1,
      imageUrl: json['imageUrl']?.toString() ??
          'https://images.unsplash.com/photo-1582719478250-c89cae4dc85b?auto=format&fit=crop&w=800&q=80',
      amenities: parsedAmenities.isNotEmpty ? parsedAmenities : ['High-Speed Wi-Fi', 'Housekeeping'],
    );
  }

  RoomCatalogItem copyWith({
    String? id,
    String? code,
    String? name,
    String? description,
    double? price,
    int? maxOccupancy,
    int? totalUnits,
    String? imageUrl,
    List<String>? amenities,
  }) {
    return RoomCatalogItem(
      id: id ?? this.id,
      code: code ?? this.code,
      name: name ?? this.name,
      description: description ?? this.description,
      price: price ?? this.price,
      maxOccupancy: maxOccupancy ?? this.maxOccupancy,
      totalUnits: totalUnits ?? this.totalUnits,
      imageUrl: imageUrl ?? this.imageUrl,
      amenities: amenities ?? this.amenities,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'code': code,
      'name': name,
      'description': description,
      'basePrice': price,
      'price': price,
      'maxOccupancy': maxOccupancy,
      'totalUnits': totalUnits,
      'imageUrl': imageUrl,
      'amenities': amenities,
    };
  }
}

class PropertySettings {
  final String id;
  final String name;
  final String code;
  final String address;
  final String city;
  final String country;
  final String phone;
  final String email;
  final String currency;
  final double gstPercent;
  final bool gstInclusive;
  final String gstNumber;
  final int nextInvoiceSequence;
  final String invoicePrefix;
  final double monthlyRevenueTarget;
  final String wifiSsid;
  final String wifiPassword;
  final String checkInTime;
  final String checkOutTime;
  final bool allowRateReduction;
  final bool allowManagerDashboard;
  final bool allowManagerReports;
  final bool allowManagerPriceEdit;
  final bool allowManagerOtaSync;
  final bool allowManagerStaffManagement;
  final bool allowManagerSettingsEdit;
  final bool allowManagerHousekeeping;
  final bool allowManagerGuestDirectory;
  final bool allowManagerFrontDesk;
  final bool allowManagerPosAccess;
  final bool allowReceptionPosAccess;
  final bool calendarEnabled;
  final bool frontDeskEnabled;
  final bool guestDirectoryEnabled;
  final bool housekeepingEnabled;
  final bool reportsFinanceEnabled;
  final bool otaConnectionsEnabled;
  final bool bookingPortalEnabled;

  const PropertySettings({
    this.id = '',
    this.name = 'Hotel Varkala Park International',
    this.code = 'VARKALA-PARK',
    this.address = 'Station Road, Varkala - 695 141',
    this.city = 'Varkala',
    this.country = 'India',
    this.phone = '+91-470 2605958',
    this.email = 'varkalapark@gmail.com',
    this.currency = 'INR',
    this.gstPercent = 5.0,
    this.gstInclusive = false,
    this.gstNumber = '32AXTPS9216Q1ZF',
    this.nextInvoiceSequence = 224,
    this.invoicePrefix = 'VP-INV-',
    this.monthlyRevenueTarget = 300000.0,
    this.wifiSsid = 'VarkalaPark_Guest',
    this.wifiPassword = 'cliffview2026',
    this.checkInTime = '14:00',
    this.checkOutTime = '11:00',
    this.allowRateReduction = false,
    this.allowManagerDashboard = false,
    this.allowManagerReports = false,
    this.allowManagerPriceEdit = false,
    this.allowManagerOtaSync = false,
    this.allowManagerStaffManagement = false,
    this.allowManagerSettingsEdit = false,
    this.allowManagerHousekeeping = true,
    this.allowManagerGuestDirectory = true,
    this.allowManagerFrontDesk = true,
    this.allowManagerPosAccess = false,
    this.allowReceptionPosAccess = false,
    this.calendarEnabled = true,
    this.frontDeskEnabled = true,
    this.guestDirectoryEnabled = true,
    this.housekeepingEnabled = true,
    this.reportsFinanceEnabled = true,
    this.otaConnectionsEnabled = true,
    this.bookingPortalEnabled = true,
  });

  factory PropertySettings.fromJson(Map<String, dynamic> json) {
    return PropertySettings(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Hotel Varkala Park International',
      code: json['code']?.toString() ?? 'VARKALA-PARK',
      address: json['address']?.toString() ?? 'Station Road, Varkala - 695 141',
      city: json['city']?.toString() ?? 'Varkala',
      country: json['country']?.toString() ?? 'India',
      phone: json['phone']?.toString() ?? '+91-470 2605958',
      email: json['email']?.toString() ?? 'varkalapark@gmail.com',
      currency: json['currency']?.toString() ?? 'INR',
      gstPercent: (json['gstPercent'] as num?)?.toDouble() ?? 5.0,
      gstInclusive: json['gstInclusive'] == true,
      gstNumber: json['gstNumber']?.toString() ?? '32AXTPS9216Q1ZF',
      nextInvoiceSequence: (json['nextInvoiceSequence'] as num?)?.toInt() ?? 224,
      invoicePrefix: json['invoicePrefix']?.toString() ?? 'VP-INV-',
      monthlyRevenueTarget: (json['monthlyRevenueTarget'] as num?)?.toDouble() ?? 300000.0,
      wifiSsid: json['wifiSsid']?.toString() ?? 'VarkalaPark_Guest',
      wifiPassword: json['wifiPassword']?.toString() ?? 'cliffview2026',
      checkInTime: json['checkInTime']?.toString() ?? '14:00',
      checkOutTime: json['checkOutTime']?.toString() ?? '11:00',
      allowRateReduction: json['allowRateReduction'] == true,
      allowManagerDashboard: json['allowManagerDashboard'] == true,
      allowManagerReports: json['allowManagerReports'] == true,
      allowManagerPriceEdit: json['allowManagerPriceEdit'] == true,
      allowManagerOtaSync: json['allowManagerOtaSync'] == true,
      allowManagerStaffManagement: json['allowManagerStaffManagement'] == true,
      allowManagerSettingsEdit: json['allowManagerSettingsEdit'] == true,
      allowManagerHousekeeping: json['allowManagerHousekeeping'] != false,
      allowManagerGuestDirectory: json['allowManagerGuestDirectory'] != false,
      allowManagerFrontDesk: json['allowManagerFrontDesk'] != false,
      allowManagerPosAccess: json['allowManagerPosAccess'] == true,
      allowReceptionPosAccess: json['allowReceptionPosAccess'] == true,
      calendarEnabled: json['calendarEnabled'] != false,
      frontDeskEnabled: json['frontDeskEnabled'] != false,
      guestDirectoryEnabled: json['guestDirectoryEnabled'] != false,
      housekeepingEnabled: json['housekeepingEnabled'] != false,
      reportsFinanceEnabled: json['reportsFinanceEnabled'] != false,
      otaConnectionsEnabled: json['otaConnectionsEnabled'] != false,
      bookingPortalEnabled: json['bookingPortalEnabled'] != false,
    );
  }

  PropertySettings copyWith({
    String? id,
    String? name,
    String? code,
    String? address,
    String? city,
    String? country,
    String? phone,
    String? email,
    String? currency,
    double? gstPercent,
    bool? gstInclusive,
    String? gstNumber,
    int? nextInvoiceSequence,
    String? invoicePrefix,
    double? monthlyRevenueTarget,
    String? wifiSsid,
    String? wifiPassword,
    String? checkInTime,
    String? checkOutTime,
    bool? allowRateReduction,
    bool? allowManagerDashboard,
    bool? allowManagerReports,
    bool? allowManagerPriceEdit,
    bool? allowManagerOtaSync,
    bool? allowManagerStaffManagement,
    bool? allowManagerSettingsEdit,
    bool? allowManagerHousekeeping,
    bool? allowManagerGuestDirectory,
    bool? allowManagerFrontDesk,
    bool? allowManagerPosAccess,
    bool? allowReceptionPosAccess,
    bool? calendarEnabled,
    bool? frontDeskEnabled,
    bool? guestDirectoryEnabled,
    bool? housekeepingEnabled,
    bool? reportsFinanceEnabled,
    bool? otaConnectionsEnabled,
    bool? bookingPortalEnabled,
  }) {
    return PropertySettings(
      id: id ?? this.id,
      name: name ?? this.name,
      code: code ?? this.code,
      address: address ?? this.address,
      city: city ?? this.city,
      country: country ?? this.country,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      currency: currency ?? this.currency,
      gstPercent: gstPercent ?? this.gstPercent,
      gstInclusive: gstInclusive ?? this.gstInclusive,
      gstNumber: gstNumber ?? this.gstNumber,
      nextInvoiceSequence: nextInvoiceSequence ?? this.nextInvoiceSequence,
      invoicePrefix: invoicePrefix ?? this.invoicePrefix,
      monthlyRevenueTarget: monthlyRevenueTarget ?? this.monthlyRevenueTarget,
      wifiSsid: wifiSsid ?? this.wifiSsid,
      wifiPassword: wifiPassword ?? this.wifiPassword,
      checkInTime: checkInTime ?? this.checkInTime,
      checkOutTime: checkOutTime ?? this.checkOutTime,
      allowRateReduction: allowRateReduction ?? this.allowRateReduction,
      allowManagerDashboard: allowManagerDashboard ?? this.allowManagerDashboard,
      allowManagerReports: allowManagerReports ?? this.allowManagerReports,
      allowManagerPriceEdit: allowManagerPriceEdit ?? this.allowManagerPriceEdit,
      allowManagerOtaSync: allowManagerOtaSync ?? this.allowManagerOtaSync,
      allowManagerStaffManagement: allowManagerStaffManagement ?? this.allowManagerStaffManagement,
      allowManagerSettingsEdit: allowManagerSettingsEdit ?? this.allowManagerSettingsEdit,
      allowManagerHousekeeping: allowManagerHousekeeping ?? this.allowManagerHousekeeping,
      allowManagerGuestDirectory: allowManagerGuestDirectory ?? this.allowManagerGuestDirectory,
      allowManagerFrontDesk: allowManagerFrontDesk ?? this.allowManagerFrontDesk,
      allowManagerPosAccess: allowManagerPosAccess ?? this.allowManagerPosAccess,
      allowReceptionPosAccess: allowReceptionPosAccess ?? this.allowReceptionPosAccess,
      calendarEnabled: calendarEnabled ?? this.calendarEnabled,
      frontDeskEnabled: frontDeskEnabled ?? this.frontDeskEnabled,
      guestDirectoryEnabled: guestDirectoryEnabled ?? this.guestDirectoryEnabled,
      housekeepingEnabled: housekeepingEnabled ?? this.housekeepingEnabled,
      reportsFinanceEnabled: reportsFinanceEnabled ?? this.reportsFinanceEnabled,
      otaConnectionsEnabled: otaConnectionsEnabled ?? this.otaConnectionsEnabled,
      bookingPortalEnabled: bookingPortalEnabled ?? this.bookingPortalEnabled,
    );
  }

  PropertySettings copyWithMap(Map<String, dynamic> updates) {
    return PropertySettings(
      id: updates['id']?.toString() ?? id,
      name: updates['name']?.toString() ?? name,
      code: updates['code']?.toString() ?? code,
      address: updates['address']?.toString() ?? address,
      city: updates['city']?.toString() ?? city,
      country: updates['country']?.toString() ?? country,
      phone: updates['phone']?.toString() ?? phone,
      email: updates['email']?.toString() ?? email,
      currency: updates['currency']?.toString() ?? currency,
      gstPercent: updates.containsKey('gstPercent')
          ? ((updates['gstPercent'] as num?)?.toDouble() ?? gstPercent)
          : gstPercent,
      gstInclusive: updates.containsKey('gstInclusive')
          ? (updates['gstInclusive'] == true)
          : gstInclusive,
      gstNumber: updates['gstNumber']?.toString() ?? gstNumber,
      nextInvoiceSequence: updates.containsKey('nextInvoiceSequence')
          ? ((updates['nextInvoiceSequence'] as num?)?.toInt() ?? nextInvoiceSequence)
          : nextInvoiceSequence,
      invoicePrefix: updates['invoicePrefix']?.toString() ?? invoicePrefix,
      monthlyRevenueTarget: updates.containsKey('monthlyRevenueTarget')
          ? ((updates['monthlyRevenueTarget'] as num?)?.toDouble() ?? monthlyRevenueTarget)
          : monthlyRevenueTarget,
      wifiSsid: updates['wifiSsid']?.toString() ?? wifiSsid,
      wifiPassword: updates['wifiPassword']?.toString() ?? wifiPassword,
      checkInTime: updates['checkInTime']?.toString() ?? checkInTime,
      checkOutTime: updates['checkOutTime']?.toString() ?? checkOutTime,
      allowRateReduction: updates.containsKey('allowRateReduction')
          ? (updates['allowRateReduction'] == true)
          : allowRateReduction,
      allowManagerDashboard: updates.containsKey('allowManagerDashboard')
          ? (updates['allowManagerDashboard'] == true)
          : allowManagerDashboard,
      allowManagerReports: updates.containsKey('allowManagerReports')
          ? (updates['allowManagerReports'] == true)
          : allowManagerReports,
      allowManagerPriceEdit: updates.containsKey('allowManagerPriceEdit')
          ? (updates['allowManagerPriceEdit'] == true)
          : allowManagerPriceEdit,
      allowManagerOtaSync: updates.containsKey('allowManagerOtaSync')
          ? (updates['allowManagerOtaSync'] == true)
          : allowManagerOtaSync,
      allowManagerStaffManagement: updates.containsKey('allowManagerStaffManagement')
          ? (updates['allowManagerStaffManagement'] == true)
          : allowManagerStaffManagement,
      allowManagerSettingsEdit: updates.containsKey('allowManagerSettingsEdit')
          ? (updates['allowManagerSettingsEdit'] == true)
          : allowManagerSettingsEdit,
      allowManagerHousekeeping: updates.containsKey('allowManagerHousekeeping')
          ? (updates['allowManagerHousekeeping'] != false)
          : allowManagerHousekeeping,
      allowManagerGuestDirectory: updates.containsKey('allowManagerGuestDirectory')
          ? (updates['allowManagerGuestDirectory'] != false)
          : allowManagerGuestDirectory,
      allowManagerFrontDesk: updates.containsKey('allowManagerFrontDesk')
          ? (updates['allowManagerFrontDesk'] != false)
          : allowManagerFrontDesk,
      allowManagerPosAccess: updates.containsKey('allowManagerPosAccess')
          ? (updates['allowManagerPosAccess'] == true)
          : allowManagerPosAccess,
      allowReceptionPosAccess: updates.containsKey('allowReceptionPosAccess')
          ? (updates['allowReceptionPosAccess'] == true)
          : allowReceptionPosAccess,
      calendarEnabled: updates.containsKey('calendarEnabled')
          ? (updates['calendarEnabled'] != false)
          : calendarEnabled,
      frontDeskEnabled: updates.containsKey('frontDeskEnabled')
          ? (updates['frontDeskEnabled'] != false)
          : frontDeskEnabled,
      guestDirectoryEnabled: updates.containsKey('guestDirectoryEnabled')
          ? (updates['guestDirectoryEnabled'] != false)
          : guestDirectoryEnabled,
      housekeepingEnabled: updates.containsKey('housekeepingEnabled')
          ? (updates['housekeepingEnabled'] != false)
          : housekeepingEnabled,
      reportsFinanceEnabled: updates.containsKey('reportsFinanceEnabled')
          ? (updates['reportsFinanceEnabled'] != false)
          : reportsFinanceEnabled,
      otaConnectionsEnabled: updates.containsKey('otaConnectionsEnabled')
          ? (updates['otaConnectionsEnabled'] != false)
          : otaConnectionsEnabled,
      bookingPortalEnabled: updates.containsKey('bookingPortalEnabled')
          ? (updates['bookingPortalEnabled'] != false)
          : bookingPortalEnabled,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'code': code,
      'address': address,
      'city': city,
      'country': country,
      'phone': phone,
      'email': email,
      'currency': currency,
      'gstPercent': gstPercent,
      'gstInclusive': gstInclusive,
      'gstNumber': gstNumber,
      'nextInvoiceSequence': nextInvoiceSequence,
      'invoicePrefix': invoicePrefix,
      'monthlyRevenueTarget': monthlyRevenueTarget,
      'wifiSsid': wifiSsid,
      'wifiPassword': wifiPassword,
      'checkInTime': checkInTime,
      'checkOutTime': checkOutTime,
      'allowRateReduction': allowRateReduction,
      'allowManagerDashboard': allowManagerDashboard,
      'allowManagerReports': allowManagerReports,
      'allowManagerPriceEdit': allowManagerPriceEdit,
      'allowManagerOtaSync': allowManagerOtaSync,
      'allowManagerStaffManagement': allowManagerStaffManagement,
      'allowManagerSettingsEdit': allowManagerSettingsEdit,
      'allowManagerHousekeeping': allowManagerHousekeeping,
      'allowManagerGuestDirectory': allowManagerGuestDirectory,
      'allowManagerFrontDesk': allowManagerFrontDesk,
      'allowManagerPosAccess': allowManagerPosAccess,
      'allowReceptionPosAccess': allowReceptionPosAccess,
      'calendarEnabled': calendarEnabled,
      'frontDeskEnabled': frontDeskEnabled,
      'guestDirectoryEnabled': guestDirectoryEnabled,
      'housekeepingEnabled': housekeepingEnabled,
      'reportsFinanceEnabled': reportsFinanceEnabled,
      'otaConnectionsEnabled': otaConnectionsEnabled,
      'bookingPortalEnabled': bookingPortalEnabled,
    };
  }

  String formatInvoiceNumber(int seq) {
    return '$invoicePrefix${seq.toString().padLeft(4, '0')}';
  }
}

class OtaChannel {
  final String id;
  final String code;
  final String name;
  final double commissionRate;
  final bool isActive;
  final String color;
  final String? hotelId;
  final String? clientId;
  final String? clientSecretMasked;
  final String? apiKeyMasked;
  final String? apiEndpoint;
  final String environment;
  final int syncIntervalMinutes;
  final bool autoSyncInventory;
  final bool autoSyncRates;
  final double markupPercent;
  final String syncStatus;
  final int lastPingLatency;
  final String? icalExportUrl;
  final String? icalImportUrl;
  final String? lastSyncAt;
  final int totalReservations;

  const OtaChannel({
    required this.id,
    required this.code,
    required this.name,
    required this.commissionRate,
    this.isActive = true,
    this.color = '#2563EB',
    this.hotelId,
    this.clientId,
    this.clientSecretMasked,
    this.apiKeyMasked,
    this.apiEndpoint,
    this.environment = 'PRODUCTION',
    this.syncIntervalMinutes = 15,
    this.autoSyncInventory = true,
    this.autoSyncRates = true,
    this.markupPercent = 0.0,
    this.syncStatus = 'CONNECTED',
    this.lastPingLatency = 42,
    this.icalExportUrl,
    this.icalImportUrl,
    this.lastSyncAt,
    this.totalReservations = 0,
  });

  factory OtaChannel.fromJson(Map<String, dynamic> json) {
    return OtaChannel(
      id: json['id']?.toString() ?? '',
      code: json['code']?.toString() ?? 'DIRECT',
      name: json['name']?.toString() ?? 'Direct',
      commissionRate: (json['commissionRate'] as num?)?.toDouble() ?? 0.0,
      isActive: json['isActive'] != false,
      color: json['color']?.toString() ?? '#2563EB',
      hotelId: json['hotelId']?.toString(),
      clientId: json['clientId']?.toString(),
      clientSecretMasked: json['clientSecretMasked']?.toString(),
      apiKeyMasked: json['apiKeyMasked']?.toString(),
      apiEndpoint: json['apiEndpoint']?.toString(),
      environment: json['environment']?.toString() ?? 'PRODUCTION',
      syncIntervalMinutes: (json['syncIntervalMinutes'] as num?)?.toInt() ?? 15,
      autoSyncInventory: json['autoSyncInventory'] != false,
      autoSyncRates: json['autoSyncRates'] != false,
      markupPercent: (json['markupPercent'] as num?)?.toDouble() ?? 0.0,
      syncStatus: json['syncStatus']?.toString() ?? 'CONNECTED',
      lastPingLatency: (json['lastPingLatency'] as num?)?.toInt() ?? 42,
      icalExportUrl: json['icalExportUrl']?.toString(),
      icalImportUrl: json['icalImportUrl']?.toString(),
      lastSyncAt: json['lastSyncAt']?.toString(),
      totalReservations: (json['totalReservations'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'name': name,
        'commissionRate': commissionRate,
        'isActive': isActive,
        'color': color,
        'hotelId': hotelId,
        'clientId': clientId,
        'clientSecretMasked': clientSecretMasked,
        'apiKeyMasked': apiKeyMasked,
        'apiEndpoint': apiEndpoint,
        'environment': environment,
        'syncIntervalMinutes': syncIntervalMinutes,
        'autoSyncInventory': autoSyncInventory,
        'autoSyncRates': autoSyncRates,
        'markupPercent': markupPercent,
        'syncStatus': syncStatus,
        'lastPingLatency': lastPingLatency,
        'icalExportUrl': icalExportUrl,
        'icalImportUrl': icalImportUrl,
        'lastSyncAt': lastSyncAt,
        'totalReservations': totalReservations,
      };

  OtaChannel copyWith({
    String? id,
    String? code,
    String? name,
    double? commissionRate,
    bool? isActive,
    String? color,
    String? hotelId,
    String? clientId,
    String? clientSecretMasked,
    String? apiKeyMasked,
    String? apiEndpoint,
    String? environment,
    int? syncIntervalMinutes,
    bool? autoSyncInventory,
    bool? autoSyncRates,
    double? markupPercent,
    String? syncStatus,
    int? lastPingLatency,
    String? icalExportUrl,
    String? icalImportUrl,
    String? lastSyncAt,
    int? totalReservations,
  }) {
    return OtaChannel(
      id: id ?? this.id,
      code: code ?? this.code,
      name: name ?? this.name,
      commissionRate: commissionRate ?? this.commissionRate,
      isActive: isActive ?? this.isActive,
      color: color ?? this.color,
      hotelId: hotelId ?? this.hotelId,
      clientId: clientId ?? this.clientId,
      clientSecretMasked: clientSecretMasked ?? this.clientSecretMasked,
      apiKeyMasked: apiKeyMasked ?? this.apiKeyMasked,
      apiEndpoint: apiEndpoint ?? this.apiEndpoint,
      environment: environment ?? this.environment,
      syncIntervalMinutes: syncIntervalMinutes ?? this.syncIntervalMinutes,
      autoSyncInventory: autoSyncInventory ?? this.autoSyncInventory,
      autoSyncRates: autoSyncRates ?? this.autoSyncRates,
      markupPercent: markupPercent ?? this.markupPercent,
      syncStatus: syncStatus ?? this.syncStatus,
      lastPingLatency: lastPingLatency ?? this.lastPingLatency,
      icalExportUrl: icalExportUrl ?? this.icalExportUrl,
      icalImportUrl: icalImportUrl ?? this.icalImportUrl,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      totalReservations: totalReservations ?? this.totalReservations,
    );
  }
}

class GuestKycDocument {
  final String id;
  final String? reservationId;
  final String? guestName;
  final String? guestEmail;
  final String docType;
  final String fileName;
  final String provider;
  final String url;
  final String createdAt;

  const GuestKycDocument({
    required this.id,
    this.reservationId,
    this.guestName,
    this.guestEmail,
    required this.docType,
    required this.fileName,
    required this.provider,
    required this.url,
    required this.createdAt,
  });

  factory GuestKycDocument.fromJson(Map<String, dynamic> json) {
    return GuestKycDocument(
      id: json['id']?.toString() ?? '',
      reservationId: json['reservationId']?.toString(),
      guestName: json['guestName']?.toString(),
      guestEmail: json['guestEmail']?.toString(),
      docType: json['docType']?.toString() ?? 'ID_SCAN',
      fileName: json['fileName']?.toString() ?? 'document',
      provider: json['provider']?.toString() ?? 'LOCAL',
      url: json['url']?.toString() ?? '',
      createdAt: json['createdAt']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'reservationId': reservationId,
    if (guestName != null) 'guestName': guestName,
    if (guestEmail != null) 'guestEmail': guestEmail,
    'docType': docType,
    'fileName': fileName,
    'provider': provider,
    'url': url,
    'createdAt': createdAt,
  };
}

class PastStay {
  final String reservationNumber;
  final String checkInDate;
  final String checkOutDate;
  final String roomNumber;
  final String roomTypeName;
  final String channel;
  final double roomTariff;
  final double miscCharges;
  final double gstAmount;
  final double totalAmount;
  final String paymentStatus;
  final String status; // 'CHECKED_OUT', 'CHECKED_IN', 'CONFIRMED'
  final String? staffNotes;

  PastStay({
    required this.reservationNumber,
    required this.checkInDate,
    required this.checkOutDate,
    required this.roomNumber,
    required this.roomTypeName,
    required this.channel,
    required this.roomTariff,
    this.miscCharges = 0.0,
    required this.gstAmount,
    required this.totalAmount,
    required this.paymentStatus,
    required this.status,
    this.staffNotes,
  });

  factory PastStay.fromJson(Map<String, dynamic> json) {
    return PastStay(
      reservationNumber: json['reservationNumber']?.toString() ?? '',
      checkInDate: json['checkInDate']?.toString() ?? '',
      checkOutDate: json['checkOutDate']?.toString() ?? '',
      roomNumber: json['roomNumber']?.toString() ?? '',
      roomTypeName: json['roomTypeName']?.toString() ?? '',
      channel: json['channel']?.toString() ?? 'Direct',
      roomTariff: (json['roomTariff'] as num?)?.toDouble() ?? 0.0,
      miscCharges: (json['miscCharges'] as num?)?.toDouble() ?? 0.0,
      gstAmount: (json['gstAmount'] as num?)?.toDouble() ?? 0.0,
      totalAmount: (json['totalAmount'] as num?)?.toDouble() ?? 0.0,
      paymentStatus: json['paymentStatus']?.toString() ?? 'PENDING',
      status: json['status']?.toString() ?? 'CONFIRMED',
      staffNotes: json['staffNotes']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'reservationNumber': reservationNumber,
    'checkInDate': checkInDate,
    'checkOutDate': checkOutDate,
    'roomNumber': roomNumber,
    'roomTypeName': roomTypeName,
    'channel': channel,
    'roomTariff': roomTariff,
    'miscCharges': miscCharges,
    'gstAmount': gstAmount,
    'totalAmount': totalAmount,
    'paymentStatus': paymentStatus,
    'status': status,
    'staffNotes': staffNotes,
  };
}

class GuestProfile {
  final String id;
  final String name;
  final String phone;
  final String email;
  final String city;
  final String country;
  final String idProofType;
  final String idProofNumber;
  final String vipTier; // 'Standard', 'Silver Returnee', 'Gold VIP'
  final int totalStays;
  final int totalNights;
  final double lifetimeSpend;
  final String currentStatus; // 'PAST_GUEST', 'IN_HOUSE', 'CONFIRMED'
  final String lastStayDates;
  final String lastRoom;
  final String preferredChannel;
  final String preferences;
  final List<PastStay> stayHistory;
  final List<GuestKycDocument> kycDocuments;
  final String? photoUrl;

  GuestProfile({
    required this.id,
    required this.name,
    required this.phone,
    required this.email,
    required this.city,
    required this.country,
    required this.idProofType,
    required this.idProofNumber,
    required this.vipTier,
    required this.totalStays,
    required this.totalNights,
    required this.lifetimeSpend,
    required this.currentStatus,
    required this.lastStayDates,
    required this.lastRoom,
    required this.preferredChannel,
    required this.preferences,
    required this.stayHistory,
    this.kycDocuments = const [],
    this.photoUrl,
  });

  factory GuestProfile.fromJson(Map<String, dynamic> json) {
    final rawStays = json['stayHistory'] is List ? json['stayHistory'] as List : const [];
    final rawDocs = json['kycDocuments'] is List ? json['kycDocuments'] as List : const [];
    return GuestProfile(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Guest',
      phone: json['phone']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      city: json['city']?.toString() ?? '',
      country: json['country']?.toString() ?? 'India',
      idProofType: json['idProofType']?.toString() ?? 'ID Proof',
      idProofNumber: json['idProofNumber']?.toString() ?? '',
      vipTier: json['vipTier']?.toString() ?? 'Standard',
      totalStays: (json['totalStays'] as num?)?.toInt() ?? 0,
      totalNights: (json['totalNights'] as num?)?.toInt() ?? 0,
      lifetimeSpend: (json['lifetimeSpend'] as num?)?.toDouble() ?? 0.0,
      currentStatus: json['currentStatus']?.toString() ?? 'PAST_GUEST',
      lastStayDates: json['lastStayDates']?.toString() ?? '',
      lastRoom: json['lastRoom']?.toString() ?? '',
      preferredChannel: json['preferredChannel']?.toString() ?? 'Direct',
      preferences: json['preferences']?.toString() ?? '',
      stayHistory: rawStays.map((s) => PastStay.fromJson(Map<String, dynamic>.from(s as Map))).toList(),
      kycDocuments: rawDocs.map((d) => GuestKycDocument.fromJson(Map<String, dynamic>.from(d as Map))).toList(),
      photoUrl: json['photoUrl']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'phone': phone,
    'email': email,
    'city': city,
    'country': country,
    'idProofType': idProofType,
    'idProofNumber': idProofNumber,
    'vipTier': vipTier,
    'totalStays': totalStays,
    'totalNights': totalNights,
    'lifetimeSpend': lifetimeSpend,
    'currentStatus': currentStatus,
    'lastStayDates': lastStayDates,
    'lastRoom': lastRoom,
    'preferredChannel': preferredChannel,
    'preferences': preferences,
    'stayHistory': stayHistory.map((s) => s.toJson()).toList(),
    'kycDocuments': kycDocuments.map((d) => d.toJson()).toList(),
    'photoUrl': photoUrl,
  };

  GuestProfile copyWith({
    String? id,
    String? name,
    String? phone,
    String? email,
    String? city,
    String? country,
    String? idProofType,
    String? idProofNumber,
    String? vipTier,
    int? totalStays,
    int? totalNights,
    double? lifetimeSpend,
    String? currentStatus,
    String? lastStayDates,
    String? lastRoom,
    String? preferredChannel,
    String? preferences,
    List<PastStay>? stayHistory,
    List<GuestKycDocument>? kycDocuments,
    String? photoUrl,
  }) {
    return GuestProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      city: city ?? this.city,
      country: country ?? this.country,
      idProofType: idProofType ?? this.idProofType,
      idProofNumber: idProofNumber ?? this.idProofNumber,
      vipTier: vipTier ?? this.vipTier,
      totalStays: totalStays ?? this.totalStays,
      totalNights: totalNights ?? this.totalNights,
      lifetimeSpend: lifetimeSpend ?? this.lifetimeSpend,
      currentStatus: currentStatus ?? this.currentStatus,
      lastStayDates: lastStayDates ?? this.lastStayDates,
      lastRoom: lastRoom ?? this.lastRoom,
      preferredChannel: preferredChannel ?? this.preferredChannel,
      preferences: preferences ?? this.preferences,
      stayHistory: stayHistory ?? this.stayHistory,
      kycDocuments: kycDocuments ?? this.kycDocuments,
      photoUrl: photoUrl ?? this.photoUrl,
    );
  }
}
