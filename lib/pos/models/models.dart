enum UserRole { admin, manager, bartender, cashier, waiter, kitchen }

extension UserRoleExt on UserRole {
  String get label {
    switch (this) {
      case UserRole.admin:
        return 'Admin';
      case UserRole.manager:
        return 'Manager';
      case UserRole.bartender:
        return 'Bartender';
      case UserRole.cashier:
        return 'Cashier';
      case UserRole.waiter:
        return 'Waiter';
      case UserRole.kitchen:
        return 'Kitchen / KDS';
    }
  }

  bool get canManageInventory =>
      this == UserRole.admin || this == UserRole.manager;

  bool get canAccessBar => this != UserRole.kitchen;

  bool get canAccessRestaurant => true;

  bool get canSettleBills =>
      this == UserRole.admin ||
      this == UserRole.manager ||
      this == UserRole.bartender ||
      this == UserRole.cashier;

  bool get canManageDiscounts =>
      this == UserRole.admin ||
      this == UserRole.manager ||
      this == UserRole.bartender ||
      this == UserRole.cashier;

  bool get canViewStock =>
      this == UserRole.admin ||
      this == UserRole.manager ||
      this == UserRole.bartender ||
      this == UserRole.kitchen;

  bool get canViewAnalytics =>
      this == UserRole.admin || this == UserRole.manager;

  bool get canCancelOrders =>
      this == UserRole.admin || this == UserRole.manager;

  bool get canManageSettings => this == UserRole.admin;

  bool get canTakeOrders => this != UserRole.kitchen;
}

class AppUser {
  final String id;
  final String name;
  final String email;
  final UserRole role;
  final String pin;

  const AppUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.pin,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'email': email,
        'role': role.name,
        'pin': pin,
      };

  factory AppUser.fromMap(Map<String, dynamic> map) {
    return AppUser(
      id: map['id'] ?? '',
      name: map['name'] ?? 'Staff',
      email: map['email'] ?? '',
      role: UserRole.values.firstWhere(
        (r) => r.name == map['role'],
        orElse: () => UserRole.cashier,
      ),
      pin: map['pin'] ?? '0000',
    );
  }
}

class Product {
  final String id;
  final String name;
  final double price;
  final String category;
  final String section; // 'bar' | 'restaurant'
  final String type; // 'bar' | 'kitchen'
  final bool isVeg;
  int stockLeft;
  int maxStock;
  final String unit; // 'ml' | 'pcs'
  final int deductionPerUnit; // e.g. 30ml, 60ml, 1pc
  final int bottleVolumeMl; // standard bottle volume for sealed/open breakdown
  final int reorderThreshold; // 0 = auto 25% of maxStock
  final int totalSoldUnits;
  final List<String> options;
  final List<Map<String, dynamic>> recipeBom; // [{productId, qty, label}]
  final double costPrice;
  final bool isAvailable;
  final String imageUrl;
  final List<String> allergens;
  final List<Map<String, dynamic>> customModifiers; // [{label, price}]

  Product({
    required this.id,
    required this.name,
    required this.price,
    required this.category,
    this.section = 'bar',
    required this.type,
    this.isVeg = false,
    required this.stockLeft,
    required this.maxStock,
    required this.unit,
    this.deductionPerUnit = 1,
    this.bottleVolumeMl = 750,
    this.reorderThreshold = 0,
    this.totalSoldUnits = 0,
    this.options = const [],
    this.recipeBom = const [],
    this.costPrice = 0.0,
    this.isAvailable = true,
    this.imageUrl = '',
    this.allergens = const [],
    this.customModifiers = const [],
  });

  double get effectiveCostPrice =>
      costPrice > 0 ? costPrice : (price * (type == 'bar' ? 0.45 : 0.35));

  double get stockRatio {
    if (maxStock <= 0) return 0.0;
    return (stockLeft / maxStock).clamp(0.0, 1.0);
  }

  int get effectiveReorderThreshold =>
      reorderThreshold > 0 ? reorderThreshold : (maxStock * 0.25).round();

  bool get isOutOfStock => stockLeft <= 0;

  bool get isLowStock =>
      stockLeft <= 0 || stockLeft <= effectiveReorderThreshold;

  bool get isImminentLowStock =>
      !isLowStock &&
      effectiveReorderThreshold > 0 &&
      stockLeft <= (effectiveReorderThreshold * 1.35).round();

  int get closedBottlesCount =>
      unit == 'ml' && bottleVolumeMl > 0 ? stockLeft ~/ bottleVolumeMl : 0;

  int get openBottleMlRemaining =>
      unit == 'ml' && bottleVolumeMl > 0 ? stockLeft % bottleVolumeMl : 0;

  String get bottlePegSummary {
    if (unit == 'ml' && bottleVolumeMl > 0) {
      final closed = closedBottlesCount;
      final open = openBottleMlRemaining;
      final pegsLeft = deductionPerUnit > 0 ? stockLeft ~/ deductionPerUnit : 0;
      if (closed == 0 && open == 0) return '0 ml (0 pegs)';
      if (open == 0) return '$closed sealed (${bottleVolumeMl}ml) • $pegsLeft pegs';
      return '$closed sealed + ${open}ml open • $pegsLeft pegs';
    }
    return '$stockLeft $unit';
  }

  Product copyWith({
    String? name,
    double? price,
    String? category,
    String? section,
    String? type,
    bool? isVeg,
    int? stockLeft,
    int? maxStock,
    String? unit,
    int? deductionPerUnit,
    int? bottleVolumeMl,
    int? reorderThreshold,
    int? totalSoldUnits,
    List<String>? options,
    List<Map<String, dynamic>>? recipeBom,
    double? costPrice,
    bool? isAvailable,
    String? imageUrl,
    List<String>? allergens,
    List<Map<String, dynamic>>? customModifiers,
  }) {
    return Product(
      id: id,
      name: name ?? this.name,
      price: price ?? this.price,
      category: category ?? this.category,
      section: section ?? this.section,
      type: type ?? this.type,
      isVeg: isVeg ?? this.isVeg,
      stockLeft: stockLeft ?? this.stockLeft,
      maxStock: maxStock ?? this.maxStock,
      unit: unit ?? this.unit,
      deductionPerUnit: deductionPerUnit ?? this.deductionPerUnit,
      bottleVolumeMl: bottleVolumeMl ?? this.bottleVolumeMl,
      reorderThreshold: reorderThreshold ?? this.reorderThreshold,
      totalSoldUnits: totalSoldUnits ?? this.totalSoldUnits,
      options: options ?? this.options,
      recipeBom: recipeBom ?? this.recipeBom,
      costPrice: costPrice ?? this.costPrice,
      isAvailable: isAvailable ?? this.isAvailable,
      imageUrl: imageUrl ?? this.imageUrl,
      allergens: allergens ?? this.allergens,
      customModifiers: customModifiers ?? this.customModifiers,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'price': price,
        'category': category,
        'section': section,
        'type': type,
        'isVeg': isVeg,
        'stockLeft': stockLeft,
        'maxStock': maxStock,
        'unit': unit,
        'deductionPerUnit': deductionPerUnit,
        'bottleVolumeMl': bottleVolumeMl,
        'reorderThreshold': reorderThreshold,
        'totalSoldUnits': totalSoldUnits,
        'options': options,
        'recipeBom': recipeBom,
        if (costPrice > 0) 'costPrice': costPrice,
        if (!isAvailable) 'isAvailable': isAvailable,
        if (imageUrl.isNotEmpty) 'imageUrl': imageUrl,
        if (allergens.isNotEmpty) 'allergens': allergens,
        if (customModifiers.isNotEmpty) 'customModifiers': customModifiers,
      };

  factory Product.fromMap(Map<String, dynamic> map) {
    return Product(
      id: map['id'].toString(),
      name: map['name'] ?? '',
      price: (map['price'] as num?)?.toDouble() ?? 0.0,
      category: map['category'] ?? 'Spirits',
      section: map['section'] ??
          (map['type'] == 'kitchen' ? 'restaurant' : 'bar'),
      type: map['type'] ?? 'bar',
      isVeg: map['isVeg'] ?? false,
      stockLeft: (map['stockLeft'] as num?)?.toInt() ?? 0,
      maxStock: (map['maxStock'] as num?)?.toInt() ?? 100,
      unit: map['unit'] ?? 'pcs',
      deductionPerUnit: (map['deductionPerUnit'] as num?)?.toInt() ?? 1,
      bottleVolumeMl: (map['bottleVolumeMl'] as num?)?.toInt() ?? 750,
      reorderThreshold: (map['reorderThreshold'] as num?)?.toInt() ?? 0,
      totalSoldUnits: (map['totalSoldUnits'] as num?)?.toInt() ?? 0,
      options: (map['options'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      recipeBom: (map['recipeBom'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      costPrice: (map['costPrice'] as num?)?.toDouble() ?? 0.0,
      isAvailable: map['isAvailable'] != false,
      imageUrl: map['imageUrl']?.toString() ?? '',
      allergens: (map['allergens'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      customModifiers: (map['customModifiers'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
    );
  }
}

class StockMovement {
  final String id;
  final String productId;
  final String productName;
  final String movementType; // PURCHASE, ADJUST, WASTAGE, SPILLAGE, BREAKAGE, COMP_POUR
  final int deltaAmount;
  final String unit;
  final String reason;
  final String invoiceNo;
  final String actor;
  final DateTime createdAt;

  const StockMovement({
    required this.id,
    required this.productId,
    required this.productName,
    required this.movementType,
    required this.deltaAmount,
    required this.unit,
    this.reason = '',
    this.invoiceNo = '',
    required this.actor,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'productId': productId,
        'productName': productName,
        'movementType': movementType,
        'deltaAmount': deltaAmount,
        'unit': unit,
        'reason': reason,
        'invoiceNo': invoiceNo,
        'actor': actor,
        'createdAt': createdAt.toIso8601String(),
      };

  factory StockMovement.fromMap(Map<String, dynamic> map) => StockMovement(
        id: map['id']?.toString() ?? '',
        productId: map['productId']?.toString() ?? '',
        productName: map['productName']?.toString() ?? '',
        movementType: map['movementType']?.toString() ?? 'ADJUST',
        deltaAmount: (map['deltaAmount'] as num?)?.toInt() ?? 0,
        unit: map['unit']?.toString() ?? 'pcs',
        reason: map['reason']?.toString() ?? '',
        invoiceNo: map['invoiceNo']?.toString() ?? '',
        actor: map['actor']?.toString() ?? 'Staff',
        createdAt: DateTime.tryParse(map['createdAt']?.toString() ?? '') ??
            DateTime.now(),
      );
}

class CartItem {
  final Product product;
  int quantity;
  String note;
  String selectedOption;
  double priceOverride;

  CartItem({
    required this.product,
    this.quantity = 1,
    this.note = '',
    this.selectedOption = '',
    double? priceOverride,
  }) : priceOverride = priceOverride ?? product.price;

  String get displayName {
    final opt = selectedOption.isNotEmpty ? ' ($selectedOption)' : '';
    if (product.unit == 'ml' &&
        selectedOption.isNotEmpty &&
        product.name.endsWith(' 30ml')) {
      final base = product.name.substring(0, product.name.length - 5).trimRight();
      return '$base$opt';
    }
    return '${product.name}$opt';
  }

  int get effectiveDeductionPerUnit {
    if (product.unit == 'ml') {
      final lower = selectedOption.toLowerCase();
      if (lower.contains('750ml') || lower.contains('full bottle')) return 750;
      if (lower.contains('90ml')) return 90;
      if (lower.contains('60ml')) return 60;
    }
    return product.deductionPerUnit;
  }

  bool get isAlcoholTaxExempt =>
      product.section == 'bar' &&
      product.type == 'bar' &&
      (product.category == 'Spirits' ||
          product.category == 'Beers' ||
          product.category == 'Cocktails');

  String get cartKey => '${product.id}::$selectedOption::$note';

  Map<String, dynamic> toMap() => {
        'productId': product.id,
        'name': displayName,
        'price': priceOverride,
        'type': product.type,
        'section': product.section,
        'category': product.category,
        'isVeg': product.isVeg,
        'isAlcohol': isAlcoholTaxExempt,
        'unit': product.unit,
        'deductionPerUnit': effectiveDeductionPerUnit,
        'quantity': quantity,
        'note': note,
        'selectedOption': selectedOption,
      };
}

enum KOTStatus { pending, preparing, ready, served, cancelled }

extension KOTStatusExt on KOTStatus {
  String get label {
    switch (this) {
      case KOTStatus.pending:
        return 'PENDING';
      case KOTStatus.preparing:
        return 'PREPARING';
      case KOTStatus.ready:
        return 'READY';
      case KOTStatus.served:
        return 'SERVED';
      case KOTStatus.cancelled:
        return 'CANCELLED';
    }
  }

  KOTStatus? get next {
    switch (this) {
      case KOTStatus.pending:
        return KOTStatus.preparing;
      case KOTStatus.preparing:
        return KOTStatus.ready;
      case KOTStatus.ready:
        return KOTStatus.served;
      case KOTStatus.served:
      case KOTStatus.cancelled:
        return null;
    }
  }
}

class KOTItem {
  final String name;
  final int quantity;
  final String unitNote;
  final bool isReady;
  final String course;

  KOTItem({
    required this.name,
    required this.quantity,
    this.unitNote = '',
    this.isReady = false,
    this.course = 'Main',
  });

  KOTItem copyWith({
    String? name,
    int? quantity,
    String? unitNote,
    bool? isReady,
    String? course,
  }) =>
      KOTItem(
        name: name ?? this.name,
        quantity: quantity ?? this.quantity,
        unitNote: unitNote ?? this.unitNote,
        isReady: isReady ?? this.isReady,
        course: course ?? this.course,
      );

  Map<String, dynamic> toMap() => {
        'name': name,
        'quantity': quantity,
        'unitNote': unitNote,
        if (isReady) 'isReady': isReady,
        if (course != 'Main') 'course': course,
      };

  factory KOTItem.fromMap(Map<String, dynamic> map) => KOTItem(
        name: map['name'] ?? '',
        quantity: (map['quantity'] as num?)?.toInt() ?? 1,
        unitNote: map['unitNote'] ?? '',
        isReady: map['isReady'] == true,
        course: map['course']?.toString() ?? 'Main',
      );
}

class KOTTicket {
  final String id;
  final String orderId;
  final String tableNumber;
  final String destination; // 'BAR' | 'KITCHEN'
  final List<KOTItem> items;
  KOTStatus status;
  final String ticketType; // 'NEW' | 'ADD' | 'CANCEL'
  final String course; // 'All' | 'Starter' | 'Main' | 'Drinks'
  final bool isFired;
  final DateTime createdAt;

  KOTTicket({
    required this.id,
    required this.orderId,
    required this.tableNumber,
    required this.destination,
    required this.items,
    this.status = KOTStatus.pending,
    this.ticketType = 'NEW',
    this.course = 'All',
    this.isFired = true,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'orderId': orderId,
        'tableNumber': tableNumber,
        'destination': destination,
        'items': items.map((e) => e.toMap()).toList(),
        'status': status.name,
        if (ticketType != 'NEW') 'ticketType': ticketType,
        if (course != 'All') 'course': course,
        if (!isFired) 'isFired': isFired,
        'createdAt': createdAt.toIso8601String(),
      };

  factory KOTTicket.fromMap(Map<String, dynamic> map) => KOTTicket(
        id: map['id'] ?? '',
        orderId: map['orderId'] ?? '',
        tableNumber: map['tableNumber'] ?? 'T1',
        destination: map['destination'] ?? 'BAR',
        items: (map['items'] as List<dynamic>? ?? [])
            .map((e) => KOTItem.fromMap(Map<String, dynamic>.from(e)))
            .toList(),
        status: KOTStatus.values.firstWhere(
          (s) => s.name == map['status'],
          orElse: () => KOTStatus.pending,
        ),
        ticketType: map['ticketType']?.toString() ?? 'NEW',
        course: map['course']?.toString() ?? 'All',
        isFired: map['isFired'] != false,
        createdAt: DateTime.tryParse(map['createdAt'] ?? '') ?? DateTime.now(),
      );
}

class BillOrder {
  final String id;
  final String section; // 'bar' | 'restaurant'
  final String venueId; // 'local_bar' | 'restaurant_1' | 'restaurant_2'
  final String venueName;
  final String tableNumber;
  final String roomNumber;
  final List<Map<String, dynamic>> items;
  final double subtotal;
  final double discount;
  final double couponDiscount;
  final double adHocDiscount;
  final String couponCode;
  final double cgst;
  final double sgst;
  final double liquorTax;
  final double roundOff;
  final double serviceCharge;
  final double total;
  final String paymentMethod; // 'Cash' | 'UPI' | 'Card' | 'Split' | 'Open'
  final String splitSummary;
  final Map<String, double> paymentSplits;
  final double cashTendered;
  final double changeDue;
  final String discountReason;
  final String cashierName;
  final String guestName;
  final String guestPhone;
  final String status; // 'open' | 'paid' | 'cancelled'
  final String cancelledBy;
  final String cancelReason;
  final DateTime? cancelledAt;
  final double refundedAmount;
  final List<Map<String, dynamic>> refundHistory;
  final int reprintCount;
  final DateTime createdAt;
  bool syncedToFirebase;

  BillOrder({
    required this.id,
    this.section = 'bar',
    this.venueId = 'local_bar',
    this.venueName = 'Local Bar',
    required this.tableNumber,
    this.roomNumber = '',
    required this.items,
    required this.subtotal,
    this.discount = 0.0,
    this.couponDiscount = 0.0,
    this.adHocDiscount = 0.0,
    this.couponCode = '',
    required this.cgst,
    required this.sgst,
    this.liquorTax = 0.0,
    this.roundOff = 0.0,
    required this.serviceCharge,
    required this.total,
    required this.paymentMethod,
    this.splitSummary = 'Full Bill',
    this.paymentSplits = const {},
    this.cashTendered = 0.0,
    this.changeDue = 0.0,
    this.discountReason = '',
    required this.cashierName,
    this.guestName = '',
    this.guestPhone = '',
    this.status = 'paid',
    this.cancelledBy = '',
    this.cancelReason = '',
    this.cancelledAt,
    this.refundedAmount = 0.0,
    this.refundHistory = const [],
    this.reprintCount = 0,
    required this.createdAt,
    this.syncedToFirebase = false,
  });

  bool get isOpen => status == 'open';
  bool get isCancelled => status == 'cancelled';
  bool get isPaid => status == 'paid';

  double get alcoholSubtotal {
    return items.fold(0.0, (sum, i) {
      if (i['alcoholAmount'] != null) {
        return sum + ((i['alcoholAmount'] as num).toDouble());
      }
      final isAlc = i['isAlcohol'] == true ||
          (i['section'] == 'bar' &&
              i['type'] == 'bar' &&
              (i['category'] == 'Spirits' ||
                  i['category'] == 'Beers' ||
                  i['category'] == 'Cocktails'));
      if (!isAlc) return sum;
      final p = (i['price'] as num?)?.toDouble() ?? 0.0;
      final q = (i['quantity'] as num?)?.toInt() ?? 1;
      return sum + (p * q);
    });
  }

  double get foodMixersSubtotal => (subtotal - alcoholSubtotal).clamp(0.0, subtotal);

  Map<String, dynamic> toMap() => {
        'id': id,
        'section': section,
        'venueId': venueId,
        'venueName': venueName,
        'tableNumber': tableNumber,
        'roomNumber': roomNumber,
        'items': items,
        'subtotal': subtotal,
        'discount': discount,
        if (couponDiscount > 0) 'couponDiscount': couponDiscount,
        if (adHocDiscount > 0) 'adHocDiscount': adHocDiscount,
        'couponCode': couponCode,
        'cgst': cgst,
        'sgst': sgst,
        'liquorTax': liquorTax,
        'roundOff': roundOff,
        'serviceCharge': serviceCharge,
        'total': total,
        'paymentMethod': paymentMethod,
        'splitSummary': splitSummary,
        if (paymentSplits.isNotEmpty) 'paymentSplits': paymentSplits,
        if (cashTendered > 0) 'cashTendered': cashTendered,
        if (changeDue > 0) 'changeDue': changeDue,
        if (discountReason.isNotEmpty) 'discountReason': discountReason,
        'cashierName': cashierName,
        'guestName': guestName,
        'guestPhone': guestPhone,
        'status': status,
        if (cancelledBy.isNotEmpty) 'cancelledBy': cancelledBy,
        if (cancelReason.isNotEmpty) 'cancelReason': cancelReason,
        if (cancelledAt != null) 'cancelledAt': cancelledAt!.toIso8601String(),
        if (refundedAmount > 0) 'refundedAmount': refundedAmount,
        if (refundHistory.isNotEmpty) 'refundHistory': refundHistory,
        if (reprintCount > 0) 'reprintCount': reprintCount,
        'createdAt': createdAt.toIso8601String(),
        'syncedToFirebase': syncedToFirebase,
      };

  factory BillOrder.fromMap(Map<String, dynamic> map) {
        final rawSec = map['section']?.toString() ?? 'bar';
        final rawTable = map['tableNumber']?.toString() ?? 'T1';
        final inferredVenueId = map['venueId']?.toString() ??
            (rawSec == 'restaurant'
                ? (rawTable.toLowerCase().contains('rooftop') ||
                        rawTable.toLowerCase().contains('poolside') ||
                        rawTable.toLowerCase().contains('garden')
                    ? 'restaurant_2'
                    : 'restaurant_1')
                : 'local_bar');
        final inferredVenueName = map['venueName']?.toString() ??
            (inferredVenueId == 'restaurant_2'
                ? 'Restaurant 2'
                : (inferredVenueId == 'restaurant_1'
                    ? 'Restaurant 1'
                    : 'Local Bar'));
        return BillOrder(
        id: map['id'] ?? '',
        section: rawSec,
        venueId: inferredVenueId,
        venueName: inferredVenueName,
        tableNumber: rawTable,
        roomNumber: map['roomNumber'] ?? '',
        items: (map['items'] as List<dynamic>? ?? [])
            .map((e) => Map<String, dynamic>.from(e))
            .toList(),
        subtotal: (map['subtotal'] as num?)?.toDouble() ?? 0.0,
        discount: (map['discount'] as num?)?.toDouble() ?? 0.0,
        couponDiscount: (map['couponDiscount'] as num?)?.toDouble() ?? 0.0,
        adHocDiscount: (map['adHocDiscount'] as num?)?.toDouble() ?? 0.0,
        couponCode: map['couponCode'] ?? '',
        cgst: (map['cgst'] as num?)?.toDouble() ?? 0.0,
        sgst: (map['sgst'] as num?)?.toDouble() ?? 0.0,
        liquorTax: (map['liquorTax'] as num?)?.toDouble() ?? 0.0,
        roundOff: (map['roundOff'] as num?)?.toDouble() ?? 0.0,
        serviceCharge: (map['serviceCharge'] as num?)?.toDouble() ?? 0.0,
        total: (map['total'] as num?)?.toDouble() ?? 0.0,
        paymentMethod: map['paymentMethod'] ?? 'Cash',
        splitSummary: map['splitSummary'] ?? 'Full Bill',
        paymentSplits: (map['paymentSplits'] as Map<dynamic, dynamic>? ?? {})
            .map((k, v) => MapEntry(k.toString(), (v as num?)?.toDouble() ?? 0.0)),
        cashTendered: (map['cashTendered'] as num?)?.toDouble() ?? 0.0,
        changeDue: (map['changeDue'] as num?)?.toDouble() ?? 0.0,
        discountReason: map['discountReason']?.toString() ?? '',
        cashierName: map['cashierName'] ?? 'Staff',
        guestName: map['guestName'] ?? '',
        guestPhone: map['guestPhone'] ?? '',
        status: map['status'] ?? 'paid',
        cancelledBy: map['cancelledBy'] ?? '',
        cancelReason: map['cancelReason'] ?? '',
        cancelledAt: map['cancelledAt'] != null
            ? DateTime.tryParse(map['cancelledAt'].toString())
            : null,
        refundedAmount: (map['refundedAmount'] as num?)?.toDouble() ?? 0.0,
        refundHistory: (map['refundHistory'] as List<dynamic>? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList(),
        reprintCount: (map['reprintCount'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.tryParse(map['createdAt'] ?? '') ?? DateTime.now(),
        syncedToFirebase: map['syncedToFirebase'] ?? false,
      );
  }
}

class AppNotification {
  final String id;
  final String title;
  final String body;
  final String type; // 'low_stock' | 'ai_reorder' | 'kot' | 'sync'
  final DateTime createdAt;
  bool isRead;

  AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.type,
    required this.createdAt,
    this.isRead = false,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'body': body,
        'type': type,
        'createdAt': createdAt.toIso8601String(),
        'isRead': isRead,
      };

  factory AppNotification.fromMap(Map<String, dynamic> map) => AppNotification(
        id: map['id'] ?? '',
        title: map['title'] ?? '',
        body: map['body'] ?? '',
        type: map['type'] ?? 'low_stock',
        createdAt: DateTime.tryParse(map['createdAt'] ?? '') ?? DateTime.now(),
        isRead: map['isRead'] ?? false,
      );
}

class DailyExpenseItem {
  final String title;
  final String voucherNo;
  final double amount;

  DailyExpenseItem({
    required this.title,
    required this.voucherNo,
    required this.amount,
  });

  Map<String, dynamic> toMap() => {
        'title': title,
        'voucherNo': voucherNo,
        'amount': amount,
      };

  factory DailyExpenseItem.fromMap(Map<String, dynamic> map) => DailyExpenseItem(
        title: map['title'] ?? '',
        voucherNo: map['voucherNo'] ?? '',
        amount: (map['amount'] as num?)?.toDouble() ?? 0.0,
      );
}

class DailySettlementSheet {
  final DateTime date;
  final double openingBalance;
  final double imflSales;
  final double foodSales;
  final double sodaSoftDrinksSales;
  final double nutsSales;
  final double advanceRoomRent;
  final double cardReceived;
  final double gpayReceived;
  final double pinLabReceived;
  final double bijliPayReceived;
  final double complimentaryNC;
  final double roomChargeReceived;
  final List<DailyExpenseItem> expenses;

  DailySettlementSheet({
    required this.date,
    this.openingBalance = 149072.50,
    required this.imflSales,
    required this.foodSales,
    required this.sodaSoftDrinksSales,
    required this.nutsSales,
    this.advanceRoomRent = 3885.00,
    required this.cardReceived,
    required this.gpayReceived,
    this.pinLabReceived = 610.00,
    this.bijliPayReceived = 0.00,
    this.complimentaryNC = 145.00,
    this.roomChargeReceived = 0.00,
    required this.expenses,
  });

  double get totalRevenue =>
      imflSales + foodSales + sodaSoftDrinksSales + nutsSales + advanceRoomRent;

  double get totalNonCash =>
      cardReceived +
      gpayReceived +
      pinLabReceived +
      bijliPayReceived +
      complimentaryNC +
      roomChargeReceived;

  double get totalExpenses =>
      expenses.fold(0.0, (sum, e) => sum + e.amount);

  double get netCashCollected => (totalRevenue - totalNonCash).clamp(0, double.infinity);

  double get closingBalance =>
      openingBalance + netCashCollected - totalExpenses;
}

class ReorderSuggestion {
  final Product product;
  final double estimatedDaysLeft;
  final int suggestedReorderAmount;
  final String urgency; // 'CRITICAL' | 'LOW' | 'WATCH'
  final String reason;

  ReorderSuggestion({
    required this.product,
    required this.estimatedDaysLeft,
    required this.suggestedReorderAmount,
    required this.urgency,
    required this.reason,
  });
}

class CustomerProfile {
  final String id;
  String name;
  String phone;
  int visits;
  double totalSpend;
  int loyaltyPoints;

  CustomerProfile({
    required this.id,
    required this.name,
    required this.phone,
    this.visits = 1,
    this.totalSpend = 0.0,
    this.loyaltyPoints = 0,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'phone': phone,
        'visits': visits,
        'totalSpend': totalSpend,
        'loyaltyPoints': loyaltyPoints,
      };

  factory CustomerProfile.fromMap(Map<String, dynamic> map) => CustomerProfile(
        id: map['id'] ?? '',
        name: map['name'] ?? '',
        phone: map['phone'] ?? '',
        visits: (map['visits'] as num?)?.toInt() ?? 1,
        totalSpend: (map['totalSpend'] as num?)?.toDouble() ?? 0.0,
        loyaltyPoints: (map['loyaltyPoints'] as num?)?.toInt() ?? 0,
      );
}

class PromoCoupon {
  final String id;
  final String code;
  final String type; // 'percent' | 'flat'
  final double value;
  final double minOrder;
  final DateTime? expiresAt;
  final int? maxUses;
  int usedCount;
  final double? maxDiscountCap;
  final bool excludeLiquor;
  bool isActive;

  PromoCoupon({
    required this.id,
    required this.code,
    required this.type,
    required this.value,
    this.minOrder = 0.0,
    this.expiresAt,
    this.maxUses,
    this.usedCount = 0,
    this.maxDiscountCap,
    this.excludeLiquor = false,
    this.isActive = true,
  });

  bool get isExpired {
    if (expiresAt == null) return false;
    final endOfDay = DateTime(
        expiresAt!.year, expiresAt!.month, expiresAt!.day, 23, 59, 59);
    return DateTime.now().isAfter(endOfDay);
  }

  bool get isUsageExhausted =>
      maxUses != null && maxUses! > 0 && usedCount >= maxUses!;

  double calculateDiscount(double eligibleSubtotal) {
    if (!isActive || isExpired || isUsageExhausted || eligibleSubtotal < minOrder) {
      return 0.0;
    }
    double disc = type == 'percent'
        ? (eligibleSubtotal * (value / 100.0))
        : value;
    if (maxDiscountCap != null && maxDiscountCap! > 0 && disc > maxDiscountCap!) {
      disc = maxDiscountCap!;
    }
    return disc.clamp(0.0, eligibleSubtotal);
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'code': code,
        'type': type,
        'value': value,
        'minOrder': minOrder,
        'expiresAt': expiresAt?.toIso8601String(),
        'maxUses': maxUses,
        'usedCount': usedCount,
        'maxDiscountCap': maxDiscountCap,
        'excludeLiquor': excludeLiquor,
        'isActive': isActive,
      };

  factory PromoCoupon.fromMap(Map<String, dynamic> map) => PromoCoupon(
        id: map['id'] ?? '',
        code: map['code'] ?? '',
        type: map['type'] ?? 'percent',
        value: (map['value'] as num?)?.toDouble() ?? 0.0,
        minOrder: (map['minOrder'] as num?)?.toDouble() ?? 0.0,
        expiresAt: map['expiresAt'] != null
            ? DateTime.tryParse(map['expiresAt'].toString())
            : null,
        maxUses: (map['maxUses'] as num?)?.toInt(),
        usedCount: (map['usedCount'] as num?)?.toInt() ?? 0,
        maxDiscountCap: (map['maxDiscountCap'] as num?)?.toDouble(),
        excludeLiquor: map['excludeLiquor'] ?? false,
        isActive: map['isActive'] ?? true,
      );
}

class TableReservation {
  final String id;
  final String guestName;
  final String phone;
  final int partySize;
  final String tableNumber;
  final String reservationDate; // yyyy-MM-dd
  final String timeSlot;
  final int durationMinutes;
  final String assignedWaiter;
  final String notes;
  String status; // 'Waiting' | 'Confirmed' | 'Seated' | 'No-Show' | 'Cancelled'

  TableReservation({
    required this.id,
    required this.guestName,
    required this.phone,
    required this.partySize,
    required this.tableNumber,
    this.reservationDate = '',
    required this.timeSlot,
    this.durationMinutes = 90,
    this.assignedWaiter = '',
    this.notes = '',
    this.status = 'Waiting',
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'guestName': guestName,
        'phone': phone,
        'partySize': partySize,
        'tableNumber': tableNumber,
        'reservationDate': reservationDate,
        'timeSlot': timeSlot,
        'durationMinutes': durationMinutes,
        if (assignedWaiter.isNotEmpty) 'assignedWaiter': assignedWaiter,
        if (notes.isNotEmpty) 'notes': notes,
        'status': status,
      };

  factory TableReservation.fromMap(Map<String, dynamic> map) => TableReservation(
        id: map['id'] ?? '',
        guestName: map['guestName'] ?? '',
        phone: map['phone'] ?? '',
        partySize: (map['partySize'] as num?)?.toInt() ?? 2,
        tableNumber: map['tableNumber'] ?? 'Table D1',
        reservationDate: map['reservationDate']?.toString() ?? '',
        timeSlot: map['timeSlot'] ?? '07:30 PM',
        durationMinutes: (map['durationMinutes'] as num?)?.toInt() ?? 90,
        assignedWaiter: map['assignedWaiter']?.toString() ?? '',
        notes: map['notes']?.toString() ?? '',
        status: map['status'] ?? 'Waiting',
      );
}

class RawMaterial {
  final String id;
  final String name;
  final String unit; // 'kg' | 'L' | 'pcs'
  double currentStock;
  double reorderThreshold;
  double avgUnitCost;

  RawMaterial({
    required this.id,
    required this.name,
    required this.unit,
    required this.currentStock,
    required this.reorderThreshold,
    required this.avgUnitCost,
  });

  bool get isLow => currentStock <= reorderThreshold;

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'unit': unit,
        'currentStock': currentStock,
        'reorderThreshold': reorderThreshold,
        'avgUnitCost': avgUnitCost,
      };

  factory RawMaterial.fromMap(Map<String, dynamic> map) => RawMaterial(
        id: map['id'] ?? '',
        name: map['name'] ?? '',
        unit: map['unit'] ?? 'kg',
        currentStock: (map['currentStock'] as num?)?.toDouble() ?? 0.0,
        reorderThreshold: (map['reorderThreshold'] as num?)?.toDouble() ?? 5.0,
        avgUnitCost: (map['avgUnitCost'] as num?)?.toDouble() ?? 0.0,
      );
}

class Vendor {
  final String id;
  final String name;
  final String category;
  final String phone;
  final String gstin;

  Vendor({
    required this.id,
    required this.name,
    required this.category,
    required this.phone,
    this.gstin = '',
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'category': category,
        'phone': phone,
        'gstin': gstin,
      };

  factory Vendor.fromMap(Map<String, dynamic> map) => Vendor(
        id: map['id'] ?? '',
        name: map['name'] ?? '',
        category: map['category'] ?? 'Kitchen & Provision',
        phone: map['phone'] ?? '',
        gstin: map['gstin'] ?? '',
      );
}

class PurchaseOrder {
  final String id;
  final String vendorId;
  final String vendorName;
  final String itemSummary;
  final double totalAmount;
  final DateTime createdAt;
  String status; // 'Ordered' | 'Received'
  final List<Map<String, dynamic>> lineItems; // [{'productId','name','qty','unit'}]

  PurchaseOrder({
    required this.id,
    required this.vendorId,
    required this.vendorName,
    required this.itemSummary,
    required this.totalAmount,
    required this.createdAt,
    this.status = 'Received',
    this.lineItems = const [],
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'vendorId': vendorId,
        'vendorName': vendorName,
        'itemSummary': itemSummary,
        'totalAmount': totalAmount,
        'createdAt': createdAt.toIso8601String(),
        'status': status,
        if (lineItems.isNotEmpty) 'lineItems': lineItems,
      };

  factory PurchaseOrder.fromMap(Map<String, dynamic> map) => PurchaseOrder(
        id: map['id'] ?? '',
        vendorId: map['vendorId'] ?? '',
        vendorName: map['vendorName'] ?? '',
        itemSummary: map['itemSummary'] ?? '',
        totalAmount: (map['totalAmount'] as num?)?.toDouble() ?? 0.0,
        createdAt: DateTime.tryParse(map['createdAt'] ?? '') ?? DateTime.now(),
        status: map['status'] ?? 'Received',
        lineItems: (map['lineItems'] as List<dynamic>? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList(),
      );
}

class StoreProfile {
  String hotelName;
  String tagline;
  String address;
  String phone;
  String gstin;
  String licenseNo;
  String upiId;
  double liquorTaxPercent;
  String liquorTaxLabel;
  double foodGstPercent;
  double serviceChargePercent;
  bool autoApplyServiceCharge;
  String receiptFooter;
  String barPrinterName;
  String kitchenPrinterName;
  bool happyHourScheduleEnabled;
  int happyHourStartHour;
  int happyHourEndHour;
  double happyHourDiscountPercent;
  bool kitchenBillingEnabled;
  bool barBillingEnabled;
  bool roomChargeEnabled;
  bool takeawayEnabled;
  bool kdsEnabled;
  bool discountsEnabled;
  bool happyHourOverrideEnabled;
  bool tableServiceEnabled;
  bool billingHistoryEnabled;
  bool inventoryEnabled;
  bool suppliersPoEnabled;
  bool reservationsCrmEnabled;
  bool cashDrawerEnabled;
  bool posReportsEnabled;
  bool refundsEnabled;
  bool receiptSharingEnabled;
  bool aiStockScanEnabled;
  List<String> disabledCategories;
  String geminiApiKey;
  String localBarName;
  String restaurant1Name;
  String restaurant2Name;
  double restaurantAlcoholSurcharge;
  bool instantPrintOnPay;

  StoreProfile({
    this.hotelName = 'Hotel Varkala Park International',
    this.tagline = 'Luxury Bar, Lounge & Kerala Fine Dining',
    this.address = 'Station Road, Varkala - 695 141, Kerala',
    this.phone = '+91-470 2605958',
    this.gstin = '32AXTPS9216Q1ZF',
    this.licenseNo = 'FL3-24/2026-2027/TVPM',
    this.upiId = 'varkalapark@upi',
    this.liquorTaxPercent = 0.0,
    this.liquorTaxLabel = 'Liquor VAT / Excise',
    this.foodGstPercent = 5.0,
    this.serviceChargePercent = 5.0,
    this.autoApplyServiceCharge = false,
    this.receiptFooter = 'Thank you! Visit Again.',
    this.barPrinterName = 'Bar Thermal Printer (80mm)',
    this.kitchenPrinterName = 'Kitchen Thermal Printer (80mm)',
    this.happyHourScheduleEnabled = false,
    this.happyHourStartHour = 17,
    this.happyHourEndHour = 20,
    this.happyHourDiscountPercent = 20.0,
    this.kitchenBillingEnabled = true,
    this.barBillingEnabled = true,
    this.roomChargeEnabled = true,
    this.takeawayEnabled = true,
    this.kdsEnabled = true,
    this.discountsEnabled = true,
    this.happyHourOverrideEnabled = true,
    this.tableServiceEnabled = true,
    this.billingHistoryEnabled = true,
    this.inventoryEnabled = true,
    this.suppliersPoEnabled = true,
    this.reservationsCrmEnabled = true,
    this.cashDrawerEnabled = true,
    this.posReportsEnabled = true,
    this.refundsEnabled = true,
    this.receiptSharingEnabled = true,
    this.aiStockScanEnabled = true,
    this.disabledCategories = const [],
    this.geminiApiKey = '',
    this.localBarName = 'Regular Bar',
    this.restaurant1Name = 'Executive Bar',
    this.restaurant2Name = 'Restaurant',
    this.restaurantAlcoholSurcharge = 20.0,
    this.instantPrintOnPay = true,
  });

  StoreProfile copyWith({
    String? hotelName,
    String? tagline,
    String? address,
    String? phone,
    String? gstin,
    String? licenseNo,
    String? upiId,
    double? liquorTaxPercent,
    String? liquorTaxLabel,
    double? foodGstPercent,
    double? serviceChargePercent,
    bool? autoApplyServiceCharge,
    String? receiptFooter,
    String? barPrinterName,
    String? kitchenPrinterName,
    bool? happyHourScheduleEnabled,
    int? happyHourStartHour,
    int? happyHourEndHour,
    double? happyHourDiscountPercent,
    bool? kitchenBillingEnabled,
    bool? barBillingEnabled,
    bool? roomChargeEnabled,
    bool? takeawayEnabled,
    bool? kdsEnabled,
    bool? discountsEnabled,
    bool? happyHourOverrideEnabled,
    bool? tableServiceEnabled,
    bool? billingHistoryEnabled,
    bool? inventoryEnabled,
    bool? suppliersPoEnabled,
    bool? reservationsCrmEnabled,
    bool? cashDrawerEnabled,
    bool? posReportsEnabled,
    bool? refundsEnabled,
    bool? receiptSharingEnabled,
    bool? aiStockScanEnabled,
    List<String>? disabledCategories,
    String? geminiApiKey,
    String? localBarName,
    String? restaurant1Name,
    String? restaurant2Name,
    double? restaurantAlcoholSurcharge,
    bool? instantPrintOnPay,
  }) =>
      StoreProfile(
        hotelName: hotelName ?? this.hotelName,
        tagline: tagline ?? this.tagline,
        address: address ?? this.address,
        phone: phone ?? this.phone,
        gstin: gstin ?? this.gstin,
        licenseNo: licenseNo ?? this.licenseNo,
        upiId: upiId ?? this.upiId,
        liquorTaxPercent: liquorTaxPercent ?? this.liquorTaxPercent,
        liquorTaxLabel: liquorTaxLabel ?? this.liquorTaxLabel,
        foodGstPercent: foodGstPercent ?? this.foodGstPercent,
        serviceChargePercent: serviceChargePercent ?? this.serviceChargePercent,
        autoApplyServiceCharge:
            autoApplyServiceCharge ?? this.autoApplyServiceCharge,
        receiptFooter: receiptFooter ?? this.receiptFooter,
        barPrinterName: barPrinterName ?? this.barPrinterName,
        kitchenPrinterName: kitchenPrinterName ?? this.kitchenPrinterName,
        happyHourScheduleEnabled:
            happyHourScheduleEnabled ?? this.happyHourScheduleEnabled,
        happyHourStartHour: happyHourStartHour ?? this.happyHourStartHour,
        happyHourEndHour: happyHourEndHour ?? this.happyHourEndHour,
        happyHourDiscountPercent:
            happyHourDiscountPercent ?? this.happyHourDiscountPercent,
        kitchenBillingEnabled:
            kitchenBillingEnabled ?? this.kitchenBillingEnabled,
        barBillingEnabled: barBillingEnabled ?? this.barBillingEnabled,
        roomChargeEnabled: roomChargeEnabled ?? this.roomChargeEnabled,
        takeawayEnabled: takeawayEnabled ?? this.takeawayEnabled,
        kdsEnabled: kdsEnabled ?? this.kdsEnabled,
        discountsEnabled: discountsEnabled ?? this.discountsEnabled,
        happyHourOverrideEnabled:
            happyHourOverrideEnabled ?? this.happyHourOverrideEnabled,
        tableServiceEnabled: tableServiceEnabled ?? this.tableServiceEnabled,
        billingHistoryEnabled:
            billingHistoryEnabled ?? this.billingHistoryEnabled,
        inventoryEnabled: inventoryEnabled ?? this.inventoryEnabled,
        suppliersPoEnabled: suppliersPoEnabled ?? this.suppliersPoEnabled,
        reservationsCrmEnabled:
            reservationsCrmEnabled ?? this.reservationsCrmEnabled,
        cashDrawerEnabled: cashDrawerEnabled ?? this.cashDrawerEnabled,
        posReportsEnabled: posReportsEnabled ?? this.posReportsEnabled,
        refundsEnabled: refundsEnabled ?? this.refundsEnabled,
        receiptSharingEnabled:
            receiptSharingEnabled ?? this.receiptSharingEnabled,
        aiStockScanEnabled: aiStockScanEnabled ?? this.aiStockScanEnabled,
        disabledCategories: disabledCategories ?? this.disabledCategories,
        geminiApiKey: geminiApiKey ?? this.geminiApiKey,
        localBarName: localBarName ?? this.localBarName,
        restaurant1Name: restaurant1Name ?? this.restaurant1Name,
        restaurant2Name: restaurant2Name ?? this.restaurant2Name,
        restaurantAlcoholSurcharge:
            restaurantAlcoholSurcharge ?? this.restaurantAlcoholSurcharge,
        instantPrintOnPay: instantPrintOnPay ?? this.instantPrintOnPay,
      );

  bool isRestaurantVenue(String venueId) =>
      venueId == 'restaurant_1' || venueId == 'restaurant_2';

  static String _migrateOutletName(
    String? raw, {
    required String legacyDefault,
    required String modernDefault,
  }) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty || trimmed == legacyDefault) return modernDefault;
    return trimmed;
  }

  String venueLabel(String venueId) {
    switch (venueId) {
      case 'restaurant_1':
        return restaurant1Name;
      case 'restaurant_2':
        return restaurant2Name;
      default:
        return localBarName;
    }
  }

  bool isCategoryEnabled(String section, String category) =>
      category == 'All' || !disabledCategories.contains('$section:$category');

  Map<String, dynamic> toMap() => {
        'hotelName': hotelName,
        'tagline': tagline,
        'address': address,
        'phone': phone,
        'gstin': gstin,
        'licenseNo': licenseNo,
        'upiId': upiId,
        'liquorTaxPercent': liquorTaxPercent,
        'liquorTaxLabel': liquorTaxLabel,
        'foodGstPercent': foodGstPercent,
        'serviceChargePercent': serviceChargePercent,
        'autoApplyServiceCharge': autoApplyServiceCharge,
        'receiptFooter': receiptFooter,
        'barPrinterName': barPrinterName,
        'kitchenPrinterName': kitchenPrinterName,
        'happyHourScheduleEnabled': happyHourScheduleEnabled,
        'happyHourStartHour': happyHourStartHour,
        'happyHourEndHour': happyHourEndHour,
        'happyHourDiscountPercent': happyHourDiscountPercent,
        'kitchenBillingEnabled': kitchenBillingEnabled,
        'barBillingEnabled': barBillingEnabled,
        'roomChargeEnabled': roomChargeEnabled,
        'takeawayEnabled': takeawayEnabled,
        'kdsEnabled': kdsEnabled,
        'discountsEnabled': discountsEnabled,
        'happyHourOverrideEnabled': happyHourOverrideEnabled,
        'tableServiceEnabled': tableServiceEnabled,
        'billingHistoryEnabled': billingHistoryEnabled,
        'inventoryEnabled': inventoryEnabled,
        'suppliersPoEnabled': suppliersPoEnabled,
        'reservationsCrmEnabled': reservationsCrmEnabled,
        'cashDrawerEnabled': cashDrawerEnabled,
        'posReportsEnabled': posReportsEnabled,
        'refundsEnabled': refundsEnabled,
        'receiptSharingEnabled': receiptSharingEnabled,
        'aiStockScanEnabled': aiStockScanEnabled,
        'disabledCategories': disabledCategories,
        'localBarName': localBarName,
        'restaurant1Name': restaurant1Name,
        'restaurant2Name': restaurant2Name,
        'restaurantAlcoholSurcharge': restaurantAlcoholSurcharge,
        'instantPrintOnPay': instantPrintOnPay,
      };

  factory StoreProfile.fromMap(Map<String, dynamic> map) => StoreProfile(
        hotelName: map['hotelName'] ?? 'Hotel Varkala Park International',
        tagline: map['tagline'] ?? 'Luxury Bar, Lounge & Kerala Fine Dining',
        address: map['address'] ?? 'Station Road, Varkala - 695 141, Kerala',
        phone: map['phone'] ?? '+91-470 2605958',
        gstin: map['gstin'] ?? '32AXTPS9216Q1ZF',
        licenseNo: map['licenseNo'] ?? 'FL3-24/2026-2027/TVPM',
        upiId: map['upiId'] ?? 'varkalapark@upi',
        liquorTaxPercent:
            (map['liquorTaxPercent'] as num?)?.toDouble() ?? 0.0,
        liquorTaxLabel:
            map['liquorTaxLabel']?.toString() ?? 'Liquor VAT / Excise',
        foodGstPercent:
            (map['foodGstPercent'] as num?)?.toDouble() ?? 5.0,
        serviceChargePercent:
            (map['serviceChargePercent'] as num?)?.toDouble() ?? 5.0,
        autoApplyServiceCharge: map['autoApplyServiceCharge'] == true,
        receiptFooter:
            map['receiptFooter']?.toString() ?? 'Thank you! Visit Again.',
        barPrinterName:
            map['barPrinterName']?.toString() ?? 'Bar Thermal Printer (80mm)',
        kitchenPrinterName: map['kitchenPrinterName']?.toString() ??
            'Kitchen Thermal Printer (80mm)',
        happyHourScheduleEnabled:
            map['happyHourScheduleEnabled'] == true,
        happyHourStartHour:
            (map['happyHourStartHour'] as num?)?.toInt() ?? 17,
        happyHourEndHour:
            (map['happyHourEndHour'] as num?)?.toInt() ?? 20,
        happyHourDiscountPercent:
            (map['happyHourDiscountPercent'] as num?)?.toDouble() ?? 20.0,
        kitchenBillingEnabled: map['kitchenBillingEnabled'] != false,
        barBillingEnabled: map['barBillingEnabled'] != false,
        roomChargeEnabled: map['roomChargeEnabled'] != false,
        takeawayEnabled: map['takeawayEnabled'] != false,
        kdsEnabled: map['kdsEnabled'] != false,
        discountsEnabled: map['discountsEnabled'] != false,
        happyHourOverrideEnabled: map['happyHourOverrideEnabled'] != false,
        tableServiceEnabled: map['tableServiceEnabled'] != false,
        billingHistoryEnabled: map['billingHistoryEnabled'] != false,
        inventoryEnabled: map['inventoryEnabled'] != false,
        suppliersPoEnabled: map['suppliersPoEnabled'] != false,
        reservationsCrmEnabled: map['reservationsCrmEnabled'] != false,
        cashDrawerEnabled: map['cashDrawerEnabled'] != false,
        posReportsEnabled: map['posReportsEnabled'] != false,
        refundsEnabled: map['refundsEnabled'] != false,
        receiptSharingEnabled: map['receiptSharingEnabled'] != false,
        aiStockScanEnabled: map['aiStockScanEnabled'] != false,
        disabledCategories: (map['disabledCategories'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        geminiApiKey: map['geminiApiKey']?.toString() ?? '',
        localBarName: _migrateOutletName(
          map['localBarName']?.toString(),
          legacyDefault: 'Local Bar',
          modernDefault: 'Regular Bar',
        ),
        restaurant1Name: _migrateOutletName(
          map['restaurant1Name']?.toString(),
          legacyDefault: 'Restaurant 1',
          modernDefault: 'Executive Bar',
        ),
        restaurant2Name: _migrateOutletName(
          map['restaurant2Name']?.toString(),
          legacyDefault: 'Restaurant 2',
          modernDefault: 'Restaurant',
        ),
        restaurantAlcoholSurcharge:
            (map['restaurantAlcoholSurcharge'] as num?)?.toDouble() ?? 20.0,
        instantPrintOnPay: map['instantPrintOnPay'] != false,
      );
}

class ShiftRecord {
  final String id;
  final String openedBy;
  final String closedBy;
  final DateTime openedAt;
  final DateTime? closedAt;
  final double openingFloat;
  final double cashSales;
  final double upiSales;
  final double cardSales;
  final double roomChargeSales;
  final double cashDrops;
  final List<Map<String, dynamic>> dropHistory;
  final double expectedCash;
  final double countedCash;
  final double variance;
  final String notes;
  final String status; // 'open' | 'closed'

  const ShiftRecord({
    required this.id,
    required this.openedBy,
    this.closedBy = '',
    required this.openedAt,
    this.closedAt,
    required this.openingFloat,
    this.cashSales = 0.0,
    this.upiSales = 0.0,
    this.cardSales = 0.0,
    this.roomChargeSales = 0.0,
    this.cashDrops = 0.0,
    this.dropHistory = const [],
    this.expectedCash = 0.0,
    this.countedCash = 0.0,
    this.variance = 0.0,
    this.notes = '',
    this.status = 'open',
  });

  bool get isOpen => status == 'open';

  Map<String, dynamic> toMap() => {
        'id': id,
        'openedBy': openedBy,
        'closedBy': closedBy,
        'openedAt': openedAt.toIso8601String(),
        if (closedAt != null) 'closedAt': closedAt!.toIso8601String(),
        'openingFloat': openingFloat,
        'cashSales': cashSales,
        'upiSales': upiSales,
        'cardSales': cardSales,
        'roomChargeSales': roomChargeSales,
        'cashDrops': cashDrops,
        if (dropHistory.isNotEmpty) 'dropHistory': dropHistory,
        'expectedCash': expectedCash,
        'countedCash': countedCash,
        'variance': variance,
        if (notes.isNotEmpty) 'notes': notes,
        'status': status,
      };

  factory ShiftRecord.fromMap(Map<String, dynamic> map) => ShiftRecord(
        id: map['id']?.toString() ?? '',
        openedBy: map['openedBy']?.toString() ?? 'Staff',
        closedBy: map['closedBy']?.toString() ?? '',
        openedAt: DateTime.tryParse(map['openedAt']?.toString() ?? '') ??
            DateTime.now(),
        closedAt: map['closedAt'] != null
            ? DateTime.tryParse(map['closedAt'].toString())
            : null,
        openingFloat: (map['openingFloat'] as num?)?.toDouble() ?? 0.0,
        cashSales: (map['cashSales'] as num?)?.toDouble() ?? 0.0,
        upiSales: (map['upiSales'] as num?)?.toDouble() ?? 0.0,
        cardSales: (map['cardSales'] as num?)?.toDouble() ?? 0.0,
        roomChargeSales: (map['roomChargeSales'] as num?)?.toDouble() ?? 0.0,
        cashDrops: (map['cashDrops'] as num?)?.toDouble() ?? 0.0,
        dropHistory: (map['dropHistory'] as List<dynamic>? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList(),
        expectedCash: (map['expectedCash'] as num?)?.toDouble() ?? 0.0,
        countedCash: (map['countedCash'] as num?)?.toDouble() ?? 0.0,
        variance: (map['variance'] as num?)?.toDouble() ?? 0.0,
        notes: map['notes']?.toString() ?? '',
        status: map['status']?.toString() ?? 'open',
      );
}

