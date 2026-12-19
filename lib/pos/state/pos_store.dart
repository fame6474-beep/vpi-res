import 'dart:async';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../../models/models.dart' as hotel_models;
import '../../services/api_service.dart';
import '../../services/audit_service.dart';
import '../../services/auth_service.dart' as hotel_auth;
import '../../services/config_service.dart';
import '../../services/security_service.dart';
import '../models/models.dart';
import '../services/ai_inventory_service.dart';
import '../services/download_helper.dart' as dl;
import '../services/firebase_service.dart';
import '../services/gemini_stock_service.dart';
import '../services/history_api_service.dart';
import '../services/offline_sync_service.dart';

enum PosOrderType { table, room, takeaway }

class POSStore extends ChangeNotifier {
  final FirebaseService firebase = FirebaseService();
  final OfflineSyncService offlineSync = OfflineSyncService();
  final HistoryApiService historyApi = HistoryApiService();
  final _uuid = const Uuid();

  bool isInitialized = false;
  bool isSyncing = false;
  bool _disposed = false;
  String? lastSyncError;
  VoidCallback? onSnapshotCommit;
  int navIndex = 0;
  String activeNavKey = 'bar';

  // Active section: 'bar' | 'restaurant'
  String activeSection = 'bar';
  // Active dining/bar outlet: 'local_bar' | 'restaurant_1' | 'restaurant_2'
  String activeVenue = 'local_bar';
  // Show both Bar Drinks & Food Menu together inside any venue
  bool showAllSectionsInMenu = false;
  // Quick pour size locked on card tap (30 | 60 | 90 | 750)
  int quickPourMl = 30;

  // Auth / RBAC
  AppUser? currentUser;
  final Set<String> _rotatedPasswordIds = {};
  List<AppUser> staffAccounts = [
    const AppUser(
      id: 'u1',
      name: 'Owner / Admin',
      email: 'admin@varkalapark.in',
      role: UserRole.admin,
      pin: '1111',
    ),
    const AppUser(
      id: 'u2',
      name: 'Floor Manager',
      email: 'manager@varkalapark.in',
      role: UserRole.manager,
      pin: '2222',
    ),
    const AppUser(
      id: 'u3',
      name: 'Head Bartender',
      email: 'bar@varkalapark.in',
      role: UserRole.bartender,
      pin: '3333',
    ),
    const AppUser(
      id: 'u4',
      name: 'Billing Cashier (Restaurant)',
      email: 'billing@varkalapark.in',
      role: UserRole.cashier,
      pin: '4444',
    ),
    const AppUser(
      id: 'u5',
      name: 'Waiter 1',
      email: 'waiter1@varkalapark.in',
      role: UserRole.waiter,
      pin: '5551',
    ),
    const AppUser(
      id: 'u7',
      name: 'Waiter 2',
      email: 'waiter2@varkalapark.in',
      role: UserRole.waiter,
      pin: '5552',
    ),
    const AppUser(
      id: 'u8',
      name: 'Waiter 3',
      email: 'waiter3@varkalapark.in',
      role: UserRole.waiter,
      pin: '5553',
    ),
    const AppUser(
      id: 'u9',
      name: 'Waiter 4',
      email: 'waiter4@varkalapark.in',
      role: UserRole.waiter,
      pin: '5554',
    ),
    const AppUser(
      id: 'u10',
      name: 'Waiter 5',
      email: 'waiter5@varkalapark.in',
      role: UserRole.waiter,
      pin: '5555',
    ),
    const AppUser(
      id: 'u11',
      name: 'Waiter 6',
      email: 'waiter6@varkalapark.in',
      role: UserRole.waiter,
      pin: '5556',
    ),
    const AppUser(
      id: 'u6',
      name: 'Kitchen User (Chef KDS)',
      email: 'kitchen@varkalapark.in',
      role: UserRole.kitchen,
      pin: '6666',
    ),
  ];

  StoreProfile storeProfile = StoreProfile();

  // Catalog & Filters
  List<Product> _products = [];

  List<String> barCategories = [
    'All',
    'Spirits',
    'Beers',
    'Cocktails',
    'Mixers & Snacks',
  ];

  List<String> restaurantCategories = [
    'All',
    'Biriyani',
    'Fried Rice',
    'Breads',
    'Chicken',
    'Beef',
    'Pork',
    'Egg',
    'Fish',
    'Juice Menu',
  ];

  String _selectedBarCategory = 'All';
  String _selectedRestaurantCategory = 'All';
  String _selectedAllCategory = 'All';
  String _searchQuery = '';
  String restaurantDietaryFilter = 'All'; // 'All' | 'Veg' | 'Non-Veg'

  // Tables: Regular Bar (16), Executive Bar (8), Restaurant (8)
  List<String> barTables = [
    'RB-1', 'RB-2', 'RB-3', 'RB-4', 'RB-5', 'RB-6', 'RB-7', 'RB-8',
    'RB-9', 'RB-10', 'RB-11', 'RB-12', 'RB-13', 'RB-14', 'RB-15', 'RB-16',
    'EB-1', 'EB-2', 'EB-3', 'EB-4', 'EB-5', 'EB-6', 'EB-7', 'EB-8',
  ];

  List<String> restaurantTables = [
    'Table 1', 'Table 2', 'Table 3', 'Table 4',
    'Table 5', 'Table 6', 'Table 7', 'Table 8',
  ];

  List<String> tablesForVenue(String venueId) {
    switch (venueId) {
      case 'restaurant_1':
        final eb = barTables
            .where((t) =>
                t.toUpperCase().startsWith('EB-') ||
                t.toLowerCase().contains('exec'))
            .toList();
        return eb.isNotEmpty ? eb : barTables;
      case 'restaurant_2':
        return physicalRestaurantTables;
      default:
        final rb = barTables
            .where((t) =>
                !t.toUpperCase().startsWith('EB-') &&
                !t.toLowerCase().contains('exec') &&
                !t.toLowerCase().contains('poolside'))
            .toList();
        return rb.isNotEmpty ? rb : barTables;
    }
  }

  List<String> get activeVenueTables => tablesForVenue(activeVenue);

  String venueForTable(String table) {
    final lower = table.toLowerCase();
    if (lower.startsWith('eb-') || lower.contains('exec')) {
      return 'restaurant_1';
    }
    if (lower.startsWith('rb-') ||
        lower.startsWith('bar-') ||
        lower.contains('lounge')) {
      return 'local_bar';
    }
    if (physicalRestaurantTables.contains(table) ||
        lower.contains('table') ||
        lower.contains('family') ||
        lower.contains('rooftop') ||
        lower.contains('poolside') ||
        lower.contains('garden')) {
      return 'restaurant_2';
    }
    return activeVenue;
  }

  Map<String, String> tableWaiters = {};
  final Set<String> _advancingKotIds = {};

  int tableCapacity(String table) {
    final lower = table.toLowerCase();
    if (lower.startsWith('rb-') || lower.startsWith('bar-')) return 2;
    if (lower.contains('family')) return 6;
    return 4;
  }

  String tableSectionZone(String table) {
    final lower = table.toLowerCase();
    if (lower.startsWith('eb-') || lower.contains('exec')) {
      return storeProfile.restaurant1Name;
    }
    if (barTables.contains(table) ||
        lower.startsWith('rb-') ||
        lower.startsWith('bar-') ||
        lower.contains('lounge')) {
      return storeProfile.localBarName;
    }
    return storeProfile.restaurant2Name;
  }

  bool get hideRoomOccupantName => currentUser?.role == UserRole.waiter;

  String formatRoomLabelForStaff(
    hotel_models.Reservation res, {
    bool includeTag = false,
  }) {
    final tag = res.status.trim().toUpperCase() == 'CHECKED_IN'
        ? 'In-House'
        : res.checkInDate;
    final base = hideRoomOccupantName
        ? 'Room ${res.roomNumber}'
        : 'Room ${res.roomNumber} • ${res.guestName}';
    return includeTag ? '$base ($tag)' : base;
  }

  String assignedWaiterForTable(String table) => tableWaiters[table] ?? '';

  Future<void> assignTableWaiter(String table, String waiterName) async {
    if (waiterName.trim().isEmpty) {
      tableWaiters.remove(table);
    } else {
      tableWaiters[table] = waiterName.trim();
    }
    await offlineSync.saveStringMap('table_waiters', tableWaiters);
    notifyListeners();
  }

  PosOrderType orderType = PosOrderType.table;
  String _activeTable = 'RB-1';
  String roomNumber = '';
  List<hotel_models.Reservation> inHouseRooms = [];
  hotel_models.Reservation? selectedInHouseRoom;
  bool loadingRooms = false;
  bool happyHourActive = false;
  bool waiterFloorMode = false;
  String floorOutletFilter = 'All';
  String? targetOpenOrderId;
  bool forceNewCustomerOrder = false;

  // Cart, CRM & Promo
  final List<CartItem> _cart = [];
  bool includeServiceCharge = false;
  bool cartCourseHold = false;
  CustomerProfile? selectedGuest;
  PromoCoupon? appliedCoupon;
  double adHocDiscountValue = 0.0;
  bool adHocDiscountIsPercent = false;
  bool isCompBill = false;
  String adHocDiscountReason = '';

  // KOTs, Orders, Notifications, CRM, Stock/Vendors, Expenses
  List<KOTTicket> _kots = [];
  List<BillOrder> _orders = [];
  List<AppNotification> _notifications = [];
  List<CustomerProfile> _customers = [];
  List<PromoCoupon> _coupons = [];
  List<TableReservation> _reservations = [];
  List<RawMaterial> _rawMaterials = [];
  List<Vendor> _vendors = [];
  List<PurchaseOrder> _purchaseOrders = [];
  List<DailyExpenseItem> _expenses = [];
  List<StockMovement> _stockMovements = [];
  List<ShiftRecord> _shifts = [];
  String? lastStockWarning;

  StreamSubscription<List<Product>>? _prodSub;
  StreamSubscription<List<KOTTicket>>? _kotSub;
  StreamSubscription<List<BillOrder>>? _ordersSub;

  List<Product> get allProducts => _products;
  List<CartItem> get cart => _cart;
  List<KOTTicket> get kots => _kots;
  int get activeKotsCount => _kots
      .where((k) =>
          k.status != KOTStatus.served && k.status != KOTStatus.cancelled)
      .length;
  List<BillOrder> get orders => _orders;
  List<BillOrder> get openOrders => _orders.where((o) => o.isOpen).toList();
  List<BillOrder> get settledOrders => _orders.where((o) => o.isPaid).toList();
  List<BillOrder> get cancelledOrders =>
      _orders.where((o) => o.isCancelled).toList();
  List<AppNotification> get notifications => _notifications;
  List<CustomerProfile> get customers => _customers;
  List<PromoCoupon> get coupons => _coupons;
  List<TableReservation> get reservations => _reservations;
  List<RawMaterial> get rawMaterials => _rawMaterials;
  List<Vendor> get vendors => _vendors;
  List<PurchaseOrder> get purchaseOrders => _purchaseOrders;
  List<DailyExpenseItem> get expenses => _expenses;
  List<StockMovement> get stockMovements => _stockMovements;
  List<ShiftRecord> get shifts => _shifts;
  ShiftRecord? get activeShift {
    for (final s in _shifts) {
      if (s.isOpen) return s;
    }
    return null;
  }

  List<ShiftRecord> get closedShifts =>
      _shifts.where((s) => !s.isOpen).toList();
  int get unreadNotifications => _notifications.where((n) => !n.isRead).length;

  void _auditPosEvent(
    String action,
    String entity,
    String desc, {
    String category = 'POS',
  }) {
    AuditService().logEvent(
      actor:
          '${currentUser?.name ?? 'POS Staff'} (${currentUser?.role.label ?? 'POS'})',
      action: action,
      entity: entity,
      desc: desc,
      category: category,
    );
  }

  List<String> get currentTables =>
      activeSection == 'bar' ? barTables : physicalRestaurantTables;

  List<String> get physicalRestaurantTables => restaurantTables
      .where((t) =>
          !t.toLowerCase().startsWith('room') &&
          !t.toLowerCase().startsWith('takeaway'))
      .toList();

  List<String> get allTables {
    final merged = <String>{...barTables, ...physicalRestaurantTables};
    return merged.toList();
  }

  static String baseTableName(String table) =>
      table.replaceFirst(RegExp(r'\s*\(Guest #\d+\)$'), '').trim();

  List<BillOrder> openOrdersForTable(String table) {
    final clean = baseTableName(table);
    return _orders
        .where((o) => o.isOpen && baseTableName(o.tableNumber) == clean)
        .toList();
  }

  BillOrder? openOrderForTable(String table) {
    final exact = _orders.where((o) => o.isOpen && o.tableNumber == table);
    if (exact.isNotEmpty) return exact.first;
    final matches = openOrdersForTable(table);
    return matches.isEmpty ? null : matches.first;
  }

  BillOrder? get activeTargetOpenOrder {
    if (orderType == PosOrderType.takeaway || forceNewCustomerOrder) {
      return null;
    }
    if (targetOpenOrderId != null) {
      return _orders
          .where((o) => o.isOpen && o.id == targetOpenOrderId)
          .firstOrNull;
    }
    return openOrderForTable(_activeTable);
  }

  String get activeTable => _activeTable;

  List<String> get currentCategories {
    if (showAllSectionsInMenu) {
      return <String>{
        'All',
        if (storeProfile.barBillingEnabled)
          ...barCategories.where(
              (c) => c != 'All' && storeProfile.isCategoryEnabled('bar', c)),
        if (storeProfile.kitchenBillingEnabled)
          ...restaurantCategories.where((c) =>
              c != 'All' && storeProfile.isCategoryEnabled('restaurant', c)),
      }.toList();
    }
    final base = activeSection == 'bar' ? barCategories : restaurantCategories;
    return base
        .where((c) => c == 'All' || storeProfile.isCategoryEnabled(activeSection, c))
        .toList();
  }

  String get selectedCategory {
    if (showAllSectionsInMenu) {
      return currentCategories.contains(_selectedAllCategory)
          ? _selectedAllCategory
          : 'All';
    }
    final cat = activeSection == 'bar'
        ? _selectedBarCategory
        : _selectedRestaurantCategory;
    return storeProfile.isCategoryEnabled(activeSection, cat) ? cat : 'All';
  }

  // Products filtered by Section / All-in-Venue, Category, Search, & Dietary
  List<Product> get products {
    var list = _products.where((p) {
      if (!p.isAvailable) return false;
      if (!storeProfile.isCategoryEnabled(p.section, p.category)) return false;
      if (showAllSectionsInMenu) {
        if (p.section == 'bar' && !storeProfile.barBillingEnabled) return false;
        if (p.section == 'restaurant' && !storeProfile.kitchenBillingEnabled) {
          return false;
        }
        return true;
      }
      return p.section == activeSection;
    }).toList();

    final cat = selectedCategory;
    if (cat != 'All') {
      list = list.where((p) => p.category == cat).toList();
    }

    if ((activeSection == 'restaurant' || showAllSectionsInMenu) &&
        restaurantDietaryFilter != 'All') {
      if (restaurantDietaryFilter == 'Veg') {
        list = list.where((p) => p.isVeg).toList();
      } else if (restaurantDietaryFilter == 'Non-Veg') {
        list = list.where((p) => !p.isVeg).toList();
      }
    }

    if (_searchQuery.isNotEmpty) {
      list = list
          .where((p) => p.name.toLowerCase().contains(_searchQuery.toLowerCase()))
          .toList();
    }
    if (activeSection == 'bar' && !showAllSectionsInMenu) {
      list.sort((a, b) {
        final cmp = a.price.compareTo(b.price);
        return cmp != 0 ? cmp : a.name.compareTo(b.name);
      });
    } else if (showAllSectionsInMenu) {
      list.sort((a, b) {
        if (a.section != b.section) return a.section == 'bar' ? -1 : 1;
        if (a.section == 'bar') {
          final cmp = a.price.compareTo(b.price);
          return cmp != 0 ? cmp : a.name.compareTo(b.name);
        }
        return a.name.compareTo(b.name);
      });
    }
    return list;
  }

  List<ReorderSuggestion> get aiReorderSuggestions =>
      AIInventoryService.generateReorderSuggestions(_products, _orders);

  List<Product> get outOfStockProducts =>
      _products.where((p) => p.isAvailable && p.isOutOfStock).toList();

  List<Product> get lowStockProducts =>
      _products.where((p) => p.isAvailable && p.isLowStock && !p.isOutOfStock).toList();

  List<Product> get approachingLowStockProducts =>
      _products.where((p) => p.isAvailable && p.isImminentLowStock).toList();

  List<RawMaterial> get lowRawMaterials => _rawMaterials
      .where((r) => r.currentStock <= (r.reorderThreshold * 1.2))
      .toList();

  int get urgentStockAlertCount =>
      outOfStockProducts.length +
      lowStockProducts.length +
      approachingLowStockProducts.length +
      lowRawMaterials.length;

  double _r2(double v) => (v * 100).roundToDouble() / 100.0;

  static bool _isNonAlcoholBarCategory(String cat) {
    final lower = cat.trim().toLowerCase();
    return lower == 'mixers & snacks' ||
        lower == 'mixers' ||
        lower == 'snacks' ||
        lower == 'soft drinks' ||
        lower == 'water' ||
        lower == 'soda' ||
        lower == 'juice' ||
        lower == 'juice menu' ||
        lower == 'food';
  }

  bool _isPureAlcoholProduct(Product p) =>
      p.section == 'bar' &&
      p.type == 'bar' &&
      !_isNonAlcoholBarCategory(p.category);

  double _productAlcoholFraction(Product p) {
    if (p.recipeBom.isNotEmpty) {
      double alcVal = 0.0;
      double totalVal = 0.0;
      for (final b in p.recipeBom) {
        final pid = b['productId']?.toString() ?? '';
        final bQty = (b['qty'] as num?)?.toDouble() ?? 0.0;
        if (pid.isEmpty || bQty <= 0) continue;
        final ing = _products.where((pr) => pr.id == pid).firstOrNull;
        if (ing == null) continue;
        final unitDiv =
            ing.deductionPerUnit > 0 ? ing.deductionPerUnit.toDouble() : 1.0;
        final val = (bQty / unitDiv) * ing.price;
        totalVal += val;
        if (_isPureAlcoholProduct(ing)) alcVal += val;
      }
      if (totalVal > 0 && alcVal > 0 && alcVal < totalVal) {
        return (alcVal / totalVal).clamp(0.0, 1.0);
      }
      if (alcVal > 0) return 1.0;
    }
    return _isPureAlcoholProduct(p) ? 1.0 : 0.0;
  }

  double _cartItemAlcoholAmount(CartItem item) =>
      _r2(item.priceOverride * item.quantity * _productAlcoholFraction(item.product));

  double _mapAlcoholAmount(Map<String, dynamic> m) {
    final price = (m['price'] as num?)?.toDouble() ?? 0.0;
    final qty = (m['quantity'] as num?)?.toInt() ?? 1;
    final pid = m['productId']?.toString() ?? '';
    if (pid.isNotEmpty) {
      final prod = _products.where((p) => p.id == pid).firstOrNull;
      if (prod != null) {
        return _r2(price * qty * _productAlcoholFraction(prod));
      }
    }
    if (m['alcoholAmount'] != null && _isAlcoholItemMap(m)) {
      return _r2(price * qty);
    }
    if (m['alcoholAmount'] != null) {
      return (m['alcoholAmount'] as num).toDouble();
    }
    return _isAlcoholItemMap(m) ? _r2(price * qty) : 0.0;
  }

  int _findProductIndexByLine({String? productId, required String itemName}) {
    final cleanPid = productId?.trim() ?? '';
    if (cleanPid.isNotEmpty) {
      final byId = _products.indexWhere((p) => p.id == cleanPid);
      if (byId >= 0) return byId;
    }
    final cleanName = itemName.replaceAll(RegExp(r'\s+\[CANCELLED[^\]]*\]$'), '').trim();
    return _products.indexWhere((p) {
      if (cleanName == p.name || cleanName.startsWith('${p.name} (')) return true;
      final stripped = p.name.replaceAll(RegExp(r'\s+30ml$', caseSensitive: false), '').trimRight();
      return stripped != p.name &&
          (cleanName == stripped || cleanName.startsWith('$stripped ('));
    });
  }

  int _resolveDeductionPerUnit(Product p, String itemName, {int? lineDeduction}) {
    if (p.unit == 'ml') {
      final lower = itemName.toLowerCase();
      if (lower.contains('750ml') || lower.contains('full bottle')) return 750;
      if (lower.contains('90ml')) return 90;
      if (lower.contains('60ml')) return 60;
      if (lineDeduction != null && lineDeduction > 1) return lineDeduction;
      return p.deductionPerUnit;
    }
    if (lineDeduction != null && lineDeduction > 1) return lineDeduction;
    return p.deductionPerUnit;
  }

  String _formatTargetLabel(String target) {
    final t = target.trim();
    if (t.isEmpty) return 'Counter';
    final lower = t.toLowerCase();
    if (lower.startsWith('room') ||
        lower.startsWith('table') ||
        lower.startsWith('takeaway')) {
      return t;
    }
    return 'Table $t';
  }

  bool _isAlcoholItemMap(Map<String, dynamic> m) {
    if (m['isAlcohol'] == true) return true;
    return m['section'] == 'bar' &&
        m['type'] == 'bar' &&
        !_isNonAlcoholBarCategory(m['category']?.toString() ?? '');
  }

  bool _isBarRevenueItem(Map<String, dynamic> m, String fallbackSection) {
    final sec = m['section']?.toString();
    if (sec == 'bar' || sec == 'restaurant') return sec == 'bar';
    final typ = m['type']?.toString();
    if (typ == 'bar') return true;
    if (typ == 'kitchen') return false;
    final name = (m['name']?.toString() ?? '').toLowerCase();
    for (final p in _products) {
      final pName = p.name.toLowerCase();
      if (name == pName || name.startsWith('$pName (')) {
        return p.section == 'bar';
      }
    }
    return fallbackSection == 'bar';
  }

  bool isBarOrderItem(Map<String, dynamic> m, String fallbackSection) =>
      _isBarRevenueItem(m, fallbackSection);

  ({double barTotal, double kitchenTotal}) computeSectionRevenue(
      BillOrder order) {
    final full = computeSectionBreakdown(order);
    return (barTotal: full.barTotal, kitchenTotal: full.kitchenTotal);
  }

  ({double barTotal, double barTax, double kitchenTotal, double kitchenTax})
      computeSectionBreakdown(BillOrder order) {
    final double netOrderTotal =
        (order.total - order.refundedAmount).clamp(0.0, order.total);
    final double netRatio =
        order.total > 0 ? (netOrderTotal / order.total) : 1.0;
    double barAlcRaw = 0.0;
    double barTaxableRaw = 0.0;
    double restRaw = 0.0;
    for (final item in order.items) {
      final line = (((item['price'] as num?)?.toDouble() ?? 0.0) *
          ((item['quantity'] as num?)?.toInt() ?? 1));
      final alcAmt = _mapAlcoholAmount(item).clamp(0.0, line);
      if (_isBarRevenueItem(item, order.section)) {
        barAlcRaw += alcAmt;
        barTaxableRaw += (line - alcAmt);
      } else {
        restRaw += line;
      }
    }
    final double barRaw = barAlcRaw + barTaxableRaw;
    final double rawSum = barRaw + restRaw;
    final double gstTotal = _r2((order.cgst + order.sgst) * netRatio);
    final double liqTotal = _r2(order.liquorTax * netRatio);
    final double totalTax = _r2(gstTotal + liqTotal);
    if (rawSum <= 0) {
      return order.section == 'bar'
          ? (
              barTotal: _r2(netOrderTotal),
              barTax: totalTax,
              kitchenTotal: 0.0,
              kitchenTax: 0.0,
            )
          : (
              barTotal: 0.0,
              barTax: 0.0,
              kitchenTotal: _r2(netOrderTotal),
              kitchenTax: totalTax,
            );
    }
    final double taxableSum = barTaxableRaw + restRaw;
    final double barGst = (taxableSum > 0 && gstTotal > 0)
        ? _r2(gstTotal * (barTaxableRaw / taxableSum))
        : (restRaw <= 0 ? gstTotal : 0.0);
    final double barTax = _r2(barGst + liqTotal);
    final double kitchenTax = _r2((totalTax - barTax).clamp(0.0, totalTax));
    // Allocate non-tax order value (subtotal - discount + svc + roundOff) proportionally,
    // giving Round-Off only to taxable side when mixed with GST-exempt liquor so liquor stays exact.
    final double netNonTax = _r2((netOrderTotal - totalTax).clamp(0.0, netOrderTotal));
    final double roundOffNet = _r2(order.roundOff * netRatio);
    final double netBaseWithoutRound = _r2((netNonTax - roundOffNet).clamp(0.0, netNonTax));
    final double barRound = (taxableSum > 0 && restRaw > 0 && barAlcRaw > 0)
        ? _r2(roundOffNet * (barTaxableRaw / taxableSum))
        : (rawSum > 0 ? _r2(roundOffNet * (barRaw / rawSum)) : 0.0);
    final double barPreTax = _r2((netBaseWithoutRound * (barRaw / rawSum)) + barRound);
    final double barTotal = _r2((barPreTax + barTax).clamp(0.0, netOrderTotal));
    final double restTotal = _r2((netOrderTotal - barTotal).clamp(0.0, netOrderTotal));
    return (
      barTotal: barTotal,
      barTax: barTax,
      kitchenTotal: restTotal,
      kitchenTax: kitchenTax,
    );
  }

  ({
    double cgst,
    double sgst,
    double liquorTax,
    double roundOff,
    double total,
  }) _computeOrderTotals({
    required double subtotal,
    required double alcoholSubtotal,
    required double discount,
    required double serviceCharge,
    double foodOnlyDiscount = 0.0,
  }) {
    final clampedDisc = discount.clamp(0.0, subtotal);
    final foodGross = (subtotal - alcoholSubtotal).clamp(0.0, subtotal);
    final alcGross = alcoholSubtotal.clamp(0.0, subtotal);
    final clampedFoodOnly = foodOnlyDiscount.clamp(0.0, foodGross).clamp(0.0, clampedDisc);
    final proratedDisc = (clampedDisc - clampedFoodOnly).clamp(0.0, clampedDisc);
    final netTotal = _r2((subtotal - clampedDisc).clamp(0.0, double.infinity));
    final remFood = (foodGross - clampedFoodOnly).clamp(0.0, subtotal);
    final remSubtotal = remFood + alcGross;
    final foodShare = remSubtotal <= 0 ? 0.0 : (remFood / remSubtotal);
    final alcShare = remSubtotal <= 0 ? 0.0 : (alcGross / remSubtotal);
    final halfGstFrac = (storeProfile.foodGstPercent / 100.0) / 2.0;
    final gstBase = _r2(
        (remFood - (proratedDisc * foodShare)).clamp(0.0, subtotal));
    final alcBase =
        _r2((alcGross - (proratedDisc * alcShare)).clamp(0.0, subtotal));
    final cgst = _r2(gstBase * halfGstFrac);
    final sgst = _r2(gstBase * halfGstFrac);
    final liquorTax = _r2(alcBase * (storeProfile.liquorTaxPercent / 100.0));
    final rawTotal = _r2(netTotal + cgst + sgst + liquorTax + serviceCharge);
    final rounded = rawTotal.roundToDouble();
    final roundOff = _r2(rounded - rawTotal);
    return (
      cgst: cgst,
      sgst: sgst,
      liquorTax: liquorTax,
      roundOff: roundOff,
      total: rounded,
    );
  }

  double get cartSubtotal => _r2(_cart.fold(
      0.0, (sum, item) => sum + (item.priceOverride * item.quantity)));
  double get cartAlcoholSubtotal =>
      _r2(_cart.fold(0.0, (sum, item) => sum + _cartItemAlcoholAmount(item)));
  double get cartCouponDiscount {
    if (isCompBill || appliedCoupon == null) return 0.0;
    final double eligible = (appliedCoupon!.excludeLiquor)
        ? (cartSubtotal - cartAlcoholSubtotal).clamp(0.0, double.infinity)
        : cartSubtotal;
    return _r2(appliedCoupon!.calculateDiscount(eligible).clamp(0.0, eligible));
  }
  double get cartAdHocDiscount {
    if (isCompBill) {
      return _r2((cartSubtotal - cartCouponDiscount).clamp(0.0, cartSubtotal));
    }
    final remaining = (cartSubtotal - cartCouponDiscount).clamp(0.0, cartSubtotal);
    final raw = adHocDiscountIsPercent
        ? (cartSubtotal * (adHocDiscountValue / 100.0))
        : adHocDiscountValue;
    return _r2(raw.clamp(0.0, remaining));
  }
  double get cartFoodOnlyDiscount =>
      (appliedCoupon?.excludeLiquor == true) ? cartCouponDiscount : 0.0;
  double get cartDiscount =>
      _r2((cartCouponDiscount + cartAdHocDiscount).clamp(0.0, cartSubtotal));

  double get cartTaxable =>
      _r2((cartSubtotal - cartDiscount).clamp(0.0, double.infinity));
  double get cartCGST => _computeOrderTotals(
        subtotal: cartSubtotal,
        alcoholSubtotal: cartAlcoholSubtotal,
        discount: cartDiscount,
        serviceCharge: cartServiceCharge,
        foodOnlyDiscount: cartFoodOnlyDiscount,
      ).cgst;
  double get cartSGST => _computeOrderTotals(
        subtotal: cartSubtotal,
        alcoholSubtotal: cartAlcoholSubtotal,
        discount: cartDiscount,
        serviceCharge: cartServiceCharge,
        foodOnlyDiscount: cartFoodOnlyDiscount,
      ).sgst;
  double get cartLiquorTax => _computeOrderTotals(
        subtotal: cartSubtotal,
        alcoholSubtotal: cartAlcoholSubtotal,
        discount: cartDiscount,
        serviceCharge: cartServiceCharge,
        foodOnlyDiscount: cartFoodOnlyDiscount,
      ).liquorTax;
  double get cartRoundOff => _computeOrderTotals(
        subtotal: cartSubtotal,
        alcoholSubtotal: cartAlcoholSubtotal,
        discount: cartDiscount,
        serviceCharge: cartServiceCharge,
        foodOnlyDiscount: cartFoodOnlyDiscount,
      ).roundOff;
  double get cartServiceCharge => includeServiceCharge
      ? _r2(cartTaxable * (storeProfile.serviceChargePercent / 100.0))
      : 0.0;
  double get cartGrandTotal => _computeOrderTotals(
        subtotal: cartSubtotal,
        alcoholSubtotal: cartAlcoholSubtotal,
        discount: cartDiscount,
        serviceCharge: cartServiceCharge,
        foodOnlyDiscount: cartFoodOnlyDiscount,
      ).total;

  double get todayRevenue {
    final now = DateTime.now();
    return _orders
        .where((o) =>
            o.isPaid &&
            o.createdAt.year == now.year &&
            o.createdAt.month == now.month &&
            o.createdAt.day == now.day)
        .fold(0.0, (sum, o) => sum + (o.total - o.refundedAmount).clamp(0.0, o.total));
  }

  // Daily Ledger metrics matching the Hotel Varkala Park accounts sheet
  DailySettlementSheet get dailySettlement => settlementFor();

  DailySettlementSheet settlementFor({
    String range = 'Today',
    String sectionFilter = 'all',
  }) {
    final now = DateTime.now();
    double imfl = 0.0;
    double food = 0.0;
    double soda = 0.0;
    double nuts = 0.0;
    double card = 0.0;
    double gpay = 0.0;
    double roomCharge = 0.0;

    bool inRange(DateTime dt) {
      if (range == 'Today') {
        return dt.year == now.year && dt.month == now.month && dt.day == now.day;
      }
      if (range == '7 Days') {
        return now.difference(dt).inDays <= 7;
      }
      if (range == 'Month') {
        return dt.year == now.year && dt.month == now.month;
      }
      return true;
    }

    for (final o in _orders) {
      if (o.isCancelled || o.isOpen) continue;
      if (o.refundedAmount >= o.total - 0.01) continue;
      if (!inRange(o.createdAt)) continue;

      final double netOrderTotal =
          (o.total - o.refundedAmount).clamp(0.0, o.total);
      if (netOrderTotal <= 0.005) continue;
      final double netRatio = o.total > 0 ? (netOrderTotal / o.total) : 1.0;

      // Exact tax-aware category attribution (do not prorate food GST onto GST-exempt liquor)
      double imflRaw = 0.0;
      double sodaRaw = 0.0;
      double nutsRaw = 0.0;
      double foodRaw = 0.0;
      for (final item in o.items) {
        final bool isBarItem = isBarOrderItem(item, o.section);
        if (sectionFilter == 'bar' && !isBarItem) continue;
        if (sectionFilter == 'restaurant' && isBarItem) continue;

        final double rawLine = (((item['price'] as num?)?.toDouble() ?? 0.0) *
            ((item['quantity'] as num?)?.toInt() ?? 1));
        final String name = (item['name'] ?? '').toString().toLowerCase();
        final String type = (item['type'] ?? '').toString();
        final double alcPart = _mapAlcoholAmount(item).clamp(0.0, rawLine);
        final double nonAlcPart = (rawLine - alcPart).clamp(0.0, rawLine);

        if (alcPart > 0 && type != 'kitchen') {
          imflRaw += alcPart;
          if (nonAlcPart > 0) {
            if (name.contains('cashew') || name.contains('peanut') || name.contains('nuts')) {
              nutsRaw += nonAlcPart;
            } else if (name.contains('soda') || name.contains('cola') || name.contains('water')) {
              sodaRaw += nonAlcPart;
            } else {
              foodRaw += nonAlcPart;
            }
          }
        } else if (name.contains('soda') || name.contains('cola') || name.contains('water')) {
          sodaRaw += rawLine;
        } else if (name.contains('cashew') || name.contains('peanut') || name.contains('nuts')) {
          nutsRaw += rawLine;
        } else if (type == 'kitchen' ||
            name.contains('tikka') ||
            name.contains('biriyani') ||
            name.contains('biryani') ||
            name.contains('porotta') ||
            name.contains('curry') ||
            name.contains('fry')) {
          foodRaw += rawLine;
        } else {
          imflRaw += rawLine;
        }
      }

      final double sectionRawSum = imflRaw + sodaRaw + nutsRaw + foodRaw;
      if (sectionRawSum <= 0.005) continue;

      final fullRawSum = o.items.fold<double>(
        0.0,
        (s, i) =>
            s +
            (((i['price'] as num?)?.toDouble() ?? 0.0) *
                ((i['quantity'] as num?)?.toInt() ?? 1)),
      );
      final double discFrac = fullRawSum > 0
          ? ((fullRawSum - (o.discount * netRatio)).clamp(0.0, fullRawSum) / fullRawSum)
          : 1.0;

      final double imflAfterDisc = _r2(imflRaw * netRatio * discFrac);
      final double sodaAfterDisc = _r2(sodaRaw * netRatio * discFrac);
      final double nutsAfterDisc = _r2(nutsRaw * netRatio * discFrac);
      final double foodAfterDisc = _r2(foodRaw * netRatio * discFrac);

      final split = computeSectionBreakdown(o);
      final double sectionTargetTotal = sectionFilter == 'all'
          ? netOrderTotal
          : (sectionFilter == 'bar' ? split.barTotal : split.kitchenTotal);
      final double sectionLiqTax =
          (sectionFilter == 'restaurant') ? 0.0 : _r2(o.liquorTax * netRatio);
      final double sectionBaseNet = imflAfterDisc + sodaAfterDisc + nutsAfterDisc + foodAfterDisc;
      final double sectionTaxAndExtras =
          (sectionTargetTotal - sectionBaseNet - sectionLiqTax);

      final double imflFinal = _r2(imflAfterDisc + sectionLiqTax);
      final double taxableSum = sodaAfterDisc + nutsAfterDisc + foodAfterDisc;
      double sodaFinal = sodaAfterDisc;
      double nutsFinal = nutsAfterDisc;
      double foodFinal = foodAfterDisc;
      if (taxableSum > 0) {
        sodaFinal = _r2(sodaAfterDisc + sectionTaxAndExtras * (sodaAfterDisc / taxableSum));
        nutsFinal = _r2(nutsAfterDisc + sectionTaxAndExtras * (nutsAfterDisc / taxableSum));
        foodFinal = _r2(sectionTargetTotal - imflFinal - sodaFinal - nutsFinal);
      } else {
        imfl += _r2(sectionTaxAndExtras);
      }

      imfl += imflFinal;
      soda += sodaFinal;
      nuts += nutsFinal;
      food += foodFinal;

      final double payScale =
          netOrderTotal > 0 ? (sectionTargetTotal / netOrderTotal) : 1.0;
      if (o.paymentSplits.isNotEmpty) {
        card += (o.paymentSplits['Card'] ?? 0.0) * netRatio * payScale;
        gpay += (o.paymentSplits['UPI'] ?? 0.0) * netRatio * payScale;
        roomCharge += (o.paymentSplits['Room Charge'] ?? 0.0) * netRatio * payScale;
      } else if (o.paymentMethod == 'Room Charge') {
        roomCharge += sectionTargetTotal;
      } else if (o.paymentMethod.contains('Card')) {
        card += sectionTargetTotal;
      } else if (o.paymentMethod.contains('UPI')) {
        gpay += sectionTargetTotal;
      }
    }

    return DailySettlementSheet(
      date: DateTime.now(),
      openingBalance: 0.0,
      imflSales: _r2(imfl),
      foodSales: _r2(food),
      sodaSoftDrinksSales: _r2(soda),
      nutsSales: _r2(nuts),
      advanceRoomRent: 0.0,
      cardReceived: _r2(card),
      gpayReceived: _r2(gpay),
      roomChargeReceived: _r2(roomCharge),
      pinLabReceived: 0.0,
      bijliPayReceived: 0.0,
      complimentaryNC: 0.0,
      expenses: range == 'Today' || range == 'All Time' ? _expenses : const [],
    );
  }

  Future<void> initialize() async {
    if (isInitialized) return;

    await offlineSync.init();

    await firebase.init(
      onForegroundMessage: (title, body) {
        addNotification(title, body, 'kot');
      },
    );

    // Load cached data locally on startup; defer remote RTDB/API sync until authenticated.
    storeProfile = offlineSync.loadStoreProfile();
    includeServiceCharge = storeProfile.autoApplyServiceCharge;
    _enforceModuleConstraints();
    tableWaiters = offlineSync.loadStringMap('table_waiters');
    final defaultsStaff = staffAccounts;
    final savedStaff = offlineSync.loadStaff();
    if (savedStaff.isNotEmpty) {
      final mergedStaff = List<AppUser>.from(savedStaff);
      for (final d in defaultsStaff) {
        if (!mergedStaff.any((u) => u.id == d.id)) {
          mergedStaff.add(d);
        }
      }
      staffAccounts = mergedStaff.map((u) {
        final sec = SecurityService();
        String pinVal = u.pin;
        if (!sec.isHashed(pinVal) && pinVal.isNotEmpty) {
          pinVal = sec.hashSecret(pinVal);
        }
        if (u.id == 'u4' &&
            (u.name == 'Restaurant / POS Cashier' ||
                u.email == 'cashier@varkalapark.in')) {
          return AppUser(
            id: u.id,
            name: 'Billing Cashier (Restaurant)',
            email: 'billing@varkalapark.in',
            role: u.role,
            pin: pinVal,
          );
        }
        if (u.id == 'u5' &&
            (u.name == 'Dining Waiter' ||
                u.email == 'waiter@varkalapark.in')) {
          return AppUser(
            id: u.id,
            name: 'Waiter 1',
            email: 'waiter1@varkalapark.in',
            role: u.role,
            pin: pinVal,
          );
        }
        if (u.id == 'u6' && u.name == 'Kitchen / Bar Display') {
          return AppUser(
            id: u.id,
            name: 'Kitchen User (Chef KDS)',
            email: u.email,
            role: u.role,
            pin: pinVal,
          );
        }
        if (pinVal != u.pin) {
          return AppUser(
            id: u.id,
            name: u.name,
            email: u.email,
            role: u.role,
            pin: pinVal,
          );
        }
        return u;
      }).toList();
      await offlineSync.saveStaff(staffAccounts);
    } else {
      final sec = SecurityService();
      staffAccounts = staffAccounts
          .map((u) => sec.isHashed(u.pin)
              ? u
              : AppUser(
                  id: u.id,
                  name: u.name,
                  email: u.email,
                  role: u.role,
                  pin: sec.hashSecret(u.pin),
                ))
          .toList();
      await offlineSync.saveStaff(staffAccounts);
    }
    _rotatedPasswordIds
      ..clear()
      ..addAll(offlineSync.loadStringList('pos_rotated_pw_ids') ?? const []);

    final tablesMigrated =
        offlineSync.loadStringList('sections_tables_v3') ?? const [];
    if (!tablesMigrated.contains('16_8_8')) {
      await offlineSync.saveStringList('bar_tables', barTables);
      await offlineSync.saveStringList('restaurant_tables', restaurantTables);
      await offlineSync.saveStringList('sections_tables_v3', ['16_8_8']);
    } else {
      barTables = offlineSync.loadStringList('bar_tables') ?? barTables;
      restaurantTables =
          offlineSync.loadStringList('restaurant_tables') ?? restaurantTables;
    }
    if (activeVenue == 'local_bar' &&
        !barTables.contains(_activeTable) &&
        barTables.isNotEmpty) {
      _activeTable = tablesForVenue('local_bar').first;
    }
    barCategories =
        offlineSync.loadStringList('bar_categories') ?? barCategories;
    restaurantCategories =
        offlineSync.loadStringList('restaurant_categories') ??
            restaurantCategories;

    _products = offlineSync.loadProducts();
    final defaultsProducts = _defaultProducts();
    final menuV2Applied =
        offlineSync.loadStringList('restaurant_menu_v2_applied') ?? const [];
    final barMenuApplied =
        offlineSync.loadStringList('bar_menu_v2_applied') ?? const [];
    if (!barMenuApplied.contains('v2_sorted_30_60_90')) {
      final preservedRestaurant =
          _products.where((p) => p.section == 'restaurant').toList();
      final freshRestaurant = preservedRestaurant.isEmpty
          ? defaultsProducts.where((p) => p.section == 'restaurant').toList()
          : preservedRestaurant;
      final freshBar =
          defaultsProducts.where((p) => p.section == 'bar').toList();
      _products = [...freshBar, ...freshRestaurant];
      await offlineSync.saveProducts(_products);
      await offlineSync
          .saveStringList('bar_menu_v2_applied', ['v2_sorted_30_60_90']);
      if (preservedRestaurant.isEmpty) {
        await offlineSync
            .saveStringList('restaurant_menu_v2_applied', ['v2_31']);
      }
    } else if (_products.isEmpty) {
      _products = defaultsProducts;
      await offlineSync.saveProducts(_products);
      await offlineSync.saveStringList('restaurant_menu_v2_applied', ['v2_31']);
    } else if (!menuV2Applied.contains('v2_31')) {
      final preservedBar = _products.where((p) => p.section == 'bar').toList();
      final barDefaults =
          defaultsProducts.where((p) => p.section == 'bar').toList();
      for (final dp in barDefaults) {
        final idx = preservedBar.indexWhere((p) => p.id == dp.id);
        if (idx < 0) {
          preservedBar.add(dp);
        } else if (preservedBar[idx].recipeBom.isEmpty &&
            dp.recipeBom.isNotEmpty) {
          preservedBar[idx] =
              preservedBar[idx].copyWith(recipeBom: dp.recipeBom);
        }
      }
      final freshRestaurant =
          defaultsProducts.where((p) => p.section == 'restaurant').toList();
      _products = [...preservedBar, ...freshRestaurant];
      restaurantCategories = [
        'All',
        'Biriyani',
        'Fried Rice',
        'Breads',
        'Chicken',
        'Beef',
        'Pork',
        'Egg',
        'Fish',
      ];
      await offlineSync.saveStringList(
          'restaurant_categories', restaurantCategories);
      await offlineSync.saveProducts(_products);
      await offlineSync.saveStringList('restaurant_menu_v2_applied', ['v2_31']);
    } else {
      bool updated = false;
      for (final dp in defaultsProducts) {
        final existIdx = _products.indexWhere((p) => p.id == dp.id);
        if (existIdx < 0) {
          _products.add(dp);
          updated = true;
        } else if (dp.id == '60' &&
            _products[existIdx].customModifiers.any(
                  (m) => m['label'] == 'Regular (₹200)',
                )) {
          _products[existIdx] = _products[existIdx]
              .copyWith(customModifiers: dp.customModifiers);
          updated = true;
        } else if (_products[existIdx].recipeBom.isEmpty &&
            dp.recipeBom.isNotEmpty) {
          _products[existIdx] =
              _products[existIdx].copyWith(recipeBom: dp.recipeBom);
          updated = true;
        }
      }
      if (updated) {
        await offlineSync.saveProducts(_products);
      }
    }
    if (!restaurantCategories.contains('Juice Menu')) {
      restaurantCategories = [...restaurantCategories, 'Juice Menu'];
      await offlineSync.saveStringList(
          'restaurant_categories', restaurantCategories);
    }
    _orders = offlineSync.loadOrders();
    _kots = offlineSync.loadKOTs();
    _notifications = offlineSync.loadNotifications();
    _stockMovements = offlineSync.loadStockMovements();

    // Restore authenticated POS session across browser reloads if user did not sign out.
    final savedPosUser = offlineSync.loadCurrentUser();
    if (savedPosUser != null) {
      final matchedStaff = staffAccounts
          .where((u) =>
              u.id == savedPosUser.id ||
              u.email.toLowerCase() == savedPosUser.email.toLowerCase())
          .firstOrNull;
      final restored = matchedStaff ?? savedPosUser;
      if (_checkPosAccessForUser(restored) == null) {
        currentUser = restored;
        _applyInitialRouteForUser(restored);
      } else {
        currentUser = null;
        await offlineSync.saveCurrentUser(null);
      }
    } else {
      currentUser = null;
    }

    _customers = offlineSync.loadCustomers();
    _coupons = offlineSync.loadCoupons();
    if (_coupons.isEmpty) {
      _coupons = _defaultCoupons();
      await offlineSync.saveCoupons(_coupons);
    }
    _reservations = offlineSync.loadReservations();
    _rawMaterials = offlineSync.loadRawMaterials();
    if (_rawMaterials.isEmpty) {
      _rawMaterials = _defaultRawMaterials();
      await offlineSync.saveRawMaterials(_rawMaterials);
    }
    _vendors = offlineSync.loadVendors();
    if (_vendors.isEmpty) {
      _vendors = _defaultVendors();
      await offlineSync.saveVendors(_vendors);
    }
    _purchaseOrders = offlineSync.loadPurchaseOrders();
    _expenses = offlineSync.loadExpenses();
    _shifts = offlineSync.loadShifts();

    await _syncLowStockAlerts();
    isInitialized = true;
    notifyListeners();
  }

  bool _remoteSynced = false;
  Future<void> syncRemoteAfterAuth() async {
    if (_remoteSynced) {
      await refreshInHouseRooms(silent: true);
      return;
    }
    _remoteSynced = true;
    try {
      final remoteProf = await ApiService().getPosStoreProfile();
      if (remoteProf != null && remoteProf.isNotEmpty) {
        storeProfile = StoreProfile.fromMap(remoteProf);
      }
      final hotelProp = ConfigService().property;
      storeProfile = storeProfile.copyWith(
        hotelName: hotelProp.name.trim().isNotEmpty ? hotelProp.name.trim() : null,
        address: hotelProp.address.trim().isNotEmpty ? hotelProp.address.trim() : null,
        phone: hotelProp.phone.trim().isNotEmpty ? hotelProp.phone.trim() : null,
        gstin: hotelProp.gstNumber.trim().isNotEmpty ? hotelProp.gstNumber.trim() : null,
      );
      includeServiceCharge = storeProfile.autoApplyServiceCharge;
      _enforceModuleConstraints();
      await offlineSync.saveStoreProfile(storeProfile);
    } catch (_) {}
    await _syncWithHostHistory();
    await refreshInHouseRooms(silent: true);
    try {
      final remoteShiftsRaw = await ApiService().getPosShifts();
      if (remoteShiftsRaw.isNotEmpty) {
        final mergedShifts = <String, ShiftRecord>{
          for (final s in _shifts) s.id: s,
        };
        for (final rs in remoteShiftsRaw.map(ShiftRecord.fromMap)) {
          final existing = mergedShifts[rs.id];
          if (existing == null || (!rs.isOpen && existing.isOpen)) {
            mergedShifts[rs.id] = rs;
            await offlineSync.saveShift(rs);
          }
        }
        _shifts = mergedShifts.values.toList()
          ..sort((a, b) => b.openedAt.compareTo(a.openedAt));
      }
    } catch (_) {}

    if (firebase.isConnected) {
      await firebase.seedProductsIfEmpty(_products);
      _prodSub ??= firebase.productsStream()?.listen((remoteProducts) {
        if (remoteProducts.isNotEmpty) {
          _products = remoteProducts;
          offlineSync.saveProducts(_products);
          notifyListeners();
        }
      });
      _kotSub ??= firebase.kotsStream()?.listen((remoteKots) {
        _kots = remoteKots;
        for (final k in _kots) {
          offlineSync.saveKOT(k);
        }
        notifyListeners();
      });
      _ordersSub ??= firebase.ordersStream()?.listen((remoteOrders) {
        final merged = <String, BillOrder>{
          for (final o in _orders) o.id: o,
        };
        for (final r in remoteOrders) {
          merged[r.id] = r;
          offlineSync.saveOrder(r);
        }
        _orders = merged.values.toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        notifyListeners();
      });
    }

    await _syncLowStockAlerts();
    notifyListeners();
  }

  Future<void> _syncWithHostHistory() async {
    final deletedIds =
        (offlineSync.loadStringList('deleted_order_ids') ?? const <String>[])
            .toSet();
    final rtdbRaw = await ApiService().getPosOrders();
    final rtdbOrders = rtdbRaw
        .map(BillOrder.fromMap)
        .where((o) => !deletedIds.contains(o.id))
        .toList();
    final rtdbIds = rtdbOrders.map((e) => e.id).toSet();

    final serverOrders = await historyApi.fetchOrders();
    if (serverOrders != null) {
      final cleanServer =
          serverOrders.where((o) => !deletedIds.contains(o.id)).toList();
      final merged = <String, BillOrder>{
        for (final o in cleanServer) o.id: o,
      };
      for (final r in rtdbOrders) {
        if (!merged.containsKey(r.id)) {
          merged[r.id] = r;
        }
      }
      final toUpload = <BillOrder>[];
      final prunedLocalIds = <String>[];
      for (final local in _orders) {
        if (deletedIds.contains(local.id)) {
          prunedLocalIds.add(local.id);
          continue;
        }
        final remote = merged[local.id];
        if (remote == null) {
          // If the order was already synced earlier and is now absent from both local host DB & RTDB,
          // treat it as deleted in another tab/admin panel rather than resurrecting it.
          final ageSec = DateTime.now().difference(local.createdAt).inSeconds;
          if (local.syncedToFirebase || ageSec > 15) {
            prunedLocalIds.add(local.id);
          } else {
            merged[local.id] = local;
            toUpload.add(local);
          }
        } else if ((local.isCancelled && !remote.isCancelled) ||
            (!remote.isCancelled &&
                ((!local.isOpen && remote.isOpen) ||
                    local.items.length > remote.items.length))) {
          merged[local.id] = local;
          toUpload.add(local);
        }
      }
      for (final pid in prunedLocalIds) {
        await offlineSync.deleteOrder(pid);
      }
      _orders = merged.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      for (final o in _orders) {
        await offlineSync.saveOrder(o);
      }
      if (toUpload.isNotEmpty) {
        await historyApi.upsertOrdersBulk(toUpload);
      }
    } else if (rtdbOrders.isNotEmpty) {
      final mergedRtdb = <String, BillOrder>{
        for (final o in rtdbOrders) o.id: o,
      };
      for (final local in _orders) {
        if (deletedIds.contains(local.id)) continue;
        final remote = mergedRtdb[local.id];
        if (remote == null) {
          if (!local.syncedToFirebase) mergedRtdb[local.id] = local;
        } else if ((local.isCancelled && !remote.isCancelled) ||
            (!remote.isCancelled &&
                ((!local.isOpen && remote.isOpen) ||
                    local.items.length > remote.items.length))) {
          mergedRtdb[local.id] = local;
        }
      }
      _orders = mergedRtdb.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      for (final o in _orders) {
        await offlineSync.saveOrder(o);
      }
    } else if (_orders.isNotEmpty && rtdbIds.isEmpty) {
      // Remove any explicitly tombstoned orders locally
      _orders.removeWhere((o) => deletedIds.contains(o.id));
    }

    final serverKots = await historyApi.fetchKOTs();
    if (serverKots != null) {
      final mergedKots = <String, KOTTicket>{
        for (final k in serverKots) k.id: k,
      };
      final kotsToUpload = <KOTTicket>[];
      for (final local in _kots) {
        if (!mergedKots.containsKey(local.id)) {
          mergedKots[local.id] = local;
          kotsToUpload.add(local);
        }
      }
      _kots = mergedKots.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      for (final k in _kots) {
        await offlineSync.saveKOT(k);
      }
      if (kotsToUpload.isNotEmpty) {
        await historyApi.upsertKOTsBulk(kotsToUpload);
      }
    } else if (_kots.isNotEmpty) {
      await historyApi.upsertKOTsBulk(_kots);
    }
  }

  Future<void> refreshBillHistory() async {
    await _syncWithHostHistory();
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _prodSub?.cancel();
    _kotSub?.cancel();
    _ordersSub?.cancel();
    super.dispose();
  }

  bool get isRestaurantVenueActive => storeProfile.isRestaurantVenue(activeVenue);

  bool isAlcoholPriceEligible(Product p) {
    if (_isPureAlcoholProduct(p)) return true;
    if (p.type == 'bar' && p.recipeBom.isNotEmpty) {
      for (final b in p.recipeBom) {
        final pid = b['productId']?.toString() ?? '';
        final ing = _products.where((pr) => pr.id == pid).firstOrNull;
        if (ing != null && _isPureAlcoholProduct(ing)) return true;
      }
    }
    return false;
  }

  double venueAlcoholSurchargeForProduct(Product p, {String? venueId}) {
    final targetVenue = venueId ?? activeVenue;
    if (storeProfile.isRestaurantVenue(targetVenue) && isAlcoholPriceEligible(p)) {
      return storeProfile.restaurantAlcoholSurcharge;
    }
    return 0.0;
  }

  double venueBasePriceForProduct(Product p, {String? venueId}) =>
      p.price + venueAlcoholSurchargeForProduct(p, venueId: venueId);

  BillOrder? get latestPaidOrder =>
      _orders.where((o) => o.isPaid).firstOrNull;

  // Section & Nav Switchers
  void setActiveVenue(String venueId) {
    if (venueId != 'local_bar' &&
        venueId != 'restaurant_1' &&
        venueId != 'restaurant_2') {
      return;
    }
    activeVenue = venueId;
    final venueTbls = tablesForVenue(venueId);
    if (orderType == PosOrderType.table &&
        venueTbls.isNotEmpty &&
        !venueTbls.contains(_activeTable)) {
      _activeTable = venueTbls.first;
    }
    _repriceCart();
    notifyListeners();
  }

  void setShowAllSectionsInMenu(bool val) {
    showAllSectionsInMenu = val;
    notifyListeners();
  }

  void setWaiterFloorMode(bool val) {
    waiterFloorMode = val;
    notifyListeners();
  }

  void setFloorOutletFilter(String filter) {
    floorOutletFilter = filter;
    notifyListeners();
  }

  void openFloorForRooms() {
    floorOutletFilter = '__rooms__';
    waiterFloorMode = true;
    refreshInHouseRooms(silent: true);
    notifyListeners();
  }

  void setQuickPourMl(int ml) {
    if (ml == 30 || ml == 60 || ml == 90 || ml == 750) {
      quickPourMl = ml;
      notifyListeners();
    }
  }

  Future<void> setInstantPrintOnPay(bool val) async {
    storeProfile = storeProfile.copyWith(instantPrintOnPay: val);
    await offlineSync.saveStoreProfile(storeProfile);
    if (_hasPosAdminAuthority) {
      await ApiService().savePosStoreProfile(storeProfile.toMap());
    }
    notifyListeners();
  }

  void setActiveSection(String section) {
    if (section == 'all') {
      showAllSectionsInMenu = true;
      _searchQuery = '';
      notifyListeners();
      return;
    }
    showAllSectionsInMenu = false;
    if (section == 'restaurant' && !storeProfile.kitchenBillingEnabled) {
      if (storeProfile.barBillingEnabled) {
        activeSection = 'bar';
      }
      _searchQuery = '';
      notifyListeners();
      return;
    }
    if (section == 'bar' && !storeProfile.barBillingEnabled) {
      if (storeProfile.kitchenBillingEnabled) {
        activeSection = 'restaurant';
      }
      _searchQuery = '';
      notifyListeners();
      return;
    }
    activeSection = section;
    _searchQuery = '';
    notifyListeners();
  }

  void _enforceModuleConstraints() {
    if (!storeProfile.kitchenBillingEnabled && activeSection == 'restaurant') {
      if (storeProfile.barBillingEnabled) {
        activeSection = 'bar';
        if (barTables.isNotEmpty && !barTables.contains(_activeTable)) {
          _activeTable = barTables.first;
        }
      }
      _cart.removeWhere((c) => c.product.section == 'restaurant');
    }
    if (!storeProfile.barBillingEnabled && activeSection == 'bar') {
      if (storeProfile.kitchenBillingEnabled) {
        activeSection = 'restaurant';
        if (physicalRestaurantTables.isNotEmpty &&
            !physicalRestaurantTables.contains(_activeTable)) {
          _activeTable = physicalRestaurantTables.first;
        }
      }
      _cart.removeWhere((c) => c.product.section == 'bar');
    }
    if (!storeProfile.roomChargeEnabled && orderType == PosOrderType.room) {
      orderType = PosOrderType.table;
      roomNumber = '';
      selectedInHouseRoom = null;
      _activeTable = activeSection == 'bar'
          ? (barTables.isNotEmpty ? barTables.first : 'BAR-1')
          : (physicalRestaurantTables.isNotEmpty
              ? physicalRestaurantTables.first
              : 'Table D1');
    }
    if (!storeProfile.takeawayEnabled && orderType == PosOrderType.takeaway) {
      orderType = PosOrderType.table;
      _activeTable = activeSection == 'bar'
          ? (barTables.isNotEmpty ? barTables.first : 'BAR-1')
          : (physicalRestaurantTables.isNotEmpty
              ? physicalRestaurantTables.first
              : 'Table D1');
    }
    if (!storeProfile.tableServiceEnabled && orderType == PosOrderType.table) {
      if (storeProfile.roomChargeEnabled) {
        orderType = PosOrderType.room;
        _activeTable = 'Room Service';
      } else if (storeProfile.takeawayEnabled) {
        orderType = PosOrderType.takeaway;
        _activeTable = 'Takeaway Counter';
      }
    }
    if (!storeProfile.isCategoryEnabled('bar', _selectedBarCategory)) {
      _selectedBarCategory = 'All';
    }
    if (!storeProfile.isCategoryEnabled('restaurant', _selectedRestaurantCategory)) {
      _selectedRestaurantCategory = 'All';
    }
    if (!storeProfile.discountsEnabled) {
      appliedCoupon = null;
      adHocDiscountValue = 0.0;
      adHocDiscountIsPercent = false;
      isCompBill = false;
      adHocDiscountReason = '';
    }
    if (!storeProfile.happyHourOverrideEnabled && happyHourActive) {
      happyHourActive = false;
    }
  }

  void setNavIndex(int idx) {
    navIndex = idx;
    notifyListeners();
  }

  void setNavKey(String key) {
    activeNavKey = key;
    notifyListeners();
  }

  void navigateToSection(String section) {
    setActiveSection(section);
    activeNavKey = section == 'bar' ? 'bar' : 'restaurant';
    notifyListeners();
  }

  void setCategory(String category) {
    if (showAllSectionsInMenu) {
      _selectedAllCategory = category;
    } else if (activeSection == 'bar') {
      _selectedBarCategory = category;
    } else {
      _selectedRestaurantCategory = category;
    }
    notifyListeners();
  }

  void setRestaurantDietaryFilter(String filter) {
    restaurantDietaryFilter = filter;
    notifyListeners();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void setTable(String table) {
    final trimmed = table.trim();
    if (trimmed.toLowerCase().startsWith('takeaway')) {
      selectTakeawayOrder();
      return;
    }
    if (trimmed.toLowerCase().startsWith('room')) {
      final numPart =
          trimmed.replaceFirst(RegExp(r'^room\s*', caseSensitive: false), '').trim();
      final matched = inHouseRooms
          .where((r) => r.roomNumber.trim() == numPart)
          .toList();
      if (matched.isNotEmpty) {
        selectRoomOrder(matched.first);
        return;
      }
      orderType = PosOrderType.room;
      _activeTable = 'Room $numPart';
      roomNumber = numPart;
      selectedInHouseRoom = null;
      notifyListeners();
      return;
    }
    selectTableOrder(trimmed);
  }

  void selectTableOrder(String table, {bool openFloor = false}) {
    orderType = PosOrderType.table;
    _activeTable = baseTableName(table);
    roomNumber = '';
    selectedInHouseRoom = null;
    targetOpenOrderId = null;
    forceNewCustomerOrder = false;
    waiterFloorMode = openFloor;
    if (selectedGuest != null && selectedGuest!.id.startsWith('room_')) {
      selectedGuest = null;
    }
    final inferredVenue = venueForTable(_activeTable);
    if (inferredVenue != activeVenue) {
      activeVenue = inferredVenue;
      _repriceCart();
    }
    notifyListeners();
  }

  void selectExistingOpenOrder(BillOrder order) {
    final base = baseTableName(order.tableNumber);
    if (base.toLowerCase().startsWith('room')) {
      setTable(base);
    } else {
      selectTableOrder(base, openFloor: false);
    }
    targetOpenOrderId = order.id;
    forceNewCustomerOrder = false;
    waiterFloorMode = false;
    notifyListeners();
  }

  void startNewCustomerOnTable(String table, {String guestName = ''}) {
    selectTableOrder(table, openFloor: false);
    targetOpenOrderId = null;
    forceNewCustomerOrder = true;
    waiterFloorMode = false;
    if (guestName.trim().isNotEmpty) {
      selectedGuest = CustomerProfile(
        id: 'tbl_${DateTime.now().millisecondsSinceEpoch}',
        name: guestName.trim(),
        phone: '',
      );
    } else if (selectedGuest != null && selectedGuest!.id.startsWith('tbl_')) {
      selectedGuest = null;
    }
    notifyListeners();
  }

  void selectRoomOrder(hotel_models.Reservation res) {
    orderType = PosOrderType.room;
    _activeTable = 'Room ${res.roomNumber}';
    roomNumber = res.roomNumber;
    selectedInHouseRoom = res;
    targetOpenOrderId = null;
    forceNewCustomerOrder = false;
    waiterFloorMode = false;
    selectedGuest = CustomerProfile(
      id: 'room_${res.id}',
      name: res.guestName,
      phone: res.guestPhone ?? '',
    );
    notifyListeners();
  }

  void selectTakeawayOrder() {
    orderType = PosOrderType.takeaway;
    _activeTable = 'Takeaway Counter';
    roomNumber = '';
    selectedInHouseRoom = null;
    if (selectedGuest != null && selectedGuest!.id.startsWith('room_')) {
      selectedGuest = null;
    }
    notifyListeners();
  }

  Future<void> refreshInHouseRooms({bool silent = false}) async {
    if (!silent) {
      loadingRooms = true;
      notifyListeners();
    }
    final rooms = await fetchInHouseHotelRooms();
    inHouseRooms = rooms;
    if (selectedInHouseRoom != null) {
      final stillIn = rooms
          .where((r) => r.id == selectedInHouseRoom!.id)
          .toList();
      if (stillIn.isNotEmpty) {
        selectedInHouseRoom = stillIn.first;
      } else {
        selectedInHouseRoom = null;
      }
    }
    loadingRooms = false;
    notifyListeners();
  }

  bool get isHappyHourNow {
    if (happyHourActive) return true;
    if (!storeProfile.happyHourScheduleEnabled) return false;
    final h = DateTime.now().hour;
    final start = storeProfile.happyHourStartHour;
    final end = storeProfile.happyHourEndHour;
    if (start <= end) {
      return h >= start && h < end;
    }
    return h >= start || h < end;
  }

  void toggleHappyHour(bool val) {
    if (!storeProfile.happyHourOverrideEnabled) return;
    happyHourActive = val;
    _repriceCart();
    _auditPosEvent(
      'POS_HAPPY_HOUR_TOGGLED',
      'Bar Counter Pricing',
      'Happy Hour manually ${val ? 'ENABLED' : 'DISABLED'} by ${currentUser?.name ?? 'Staff'}.',
      category: 'RATE',
    );
    notifyListeners();
  }

  void _repriceCartForHappyHour() => _repriceCart();

  void _repriceCart() {
    for (final item in _cart) {
      final p = item.product;
      final surcharge = venueAlcoholSurchargeForProduct(p);
      final eligibleHappyHour = p.section == 'bar' &&
          p.type == 'bar' &&
          (p.category == 'Spirits' ||
              p.category == 'Beers' ||
              p.category == 'Cocktails');

      final opt = item.selectedOption;
      final bool hasExplicitMod = opt.isNotEmpty &&
          p.customModifiers.any((m) => m['label']?.toString() == opt);

      if (hasExplicitMod) {
        final match = p.customModifiers
            .where((m) => m['label']?.toString() == opt)
            .first;
        final customP = (match['price'] as num?)?.toDouble();
        if (customP != null) {
          final venueModPrice = customP + surcharge;
          item.priceOverride = (eligibleHappyHour && isHappyHourNow)
              ? (venueModPrice *
                      ((100 - storeProfile.happyHourDiscountPercent)
                              .clamp(0, 100) /
                          100.0))
                  .roundToDouble()
              : venueModPrice;
          continue;
        }
      }

      if (p.unit == 'ml' &&
          p.deductionPerUnit == 30 &&
          (opt.isEmpty ||
              opt == 'Regular 30ml' ||
              opt == 'Large 60ml' ||
              opt == '90ml Triple' ||
              opt == 'Full Bottle 750ml')) {
        final ml = opt == 'Large 60ml'
            ? 60
            : (opt == '90ml Triple' ? 90 : (opt == 'Full Bottle 750ml' ? 750 : 30));
        item.priceOverride = pourPrice(p, ml);
      } else {
        double multiplier = 1.0;
        if (opt == 'Large 60ml') {
          multiplier = 2.0;
        } else if (opt == '90ml Triple') {
          multiplier = 3.0;
        } else if (opt == 'Full Bottle 750ml') {
          multiplier = 22.0;
        } else if (opt == 'Pitcher / Double') {
          multiplier = 1.8;
        } else if (opt == 'Half Portion') {
          multiplier = 0.6;
        } else if (opt == 'Family Portion') {
          multiplier = 1.75;
        }
        final venueRaw = (p.price * multiplier).roundToDouble() + surcharge;
        item.priceOverride = (eligibleHappyHour && isHappyHourNow)
            ? (venueRaw *
                    ((100 - storeProfile.happyHourDiscountPercent)
                            .clamp(0, 100) /
                        100.0))
                .roundToDouble()
            : venueRaw;
      }

      final happyTag =
          'Happy Hour ${storeProfile.happyHourDiscountPercent.toStringAsFixed(0)}% Off';
      final cleanedNote = item.note
          .replaceAll(RegExp(r'\s*•?\s*Happy Hour[^•]*'), '')
          .replaceAll('Happy Hour 20% Off', '')
          .trim();
      final venueBase = venueBasePriceForProduct(p);
      final effBase = effectivePriceForProduct(p);
      if (eligibleHappyHour && isHappyHourNow && effBase < venueBase) {
        item.note = cleanedNote.isEmpty ? happyTag : '$cleanedNote • $happyTag';
      } else {
        item.note = cleanedNote;
      }
    }
  }

  double effectivePriceForProduct(Product product, {String? venueId}) {
    final venueBase = venueBasePriceForProduct(product, venueId: venueId);
    if (isHappyHourNow &&
        product.section == 'bar' &&
        product.type == 'bar' &&
        (product.category == 'Spirits' ||
            product.category == 'Beers' ||
            product.category == 'Cocktails')) {
      final mult = (100 - storeProfile.happyHourDiscountPercent).clamp(0, 100) / 100.0;
      return (venueBase * mult).roundToDouble();
    }
    return venueBase;
  }

  /// Resolves 30ml / 60ml / 90ml / 750ml price honoring custom modifiers, venue +₹20 surcharge, and Happy Hour.
  double pourPrice(Product product, int ml, {String? venueId}) {
    if (ml == 30) return effectivePriceForProduct(product, venueId: venueId);
    final key = ml == 60
        ? 'Large 60ml'
        : (ml == 90 ? '90ml Triple' : 'Full Bottle 750ml');
    final surcharge = venueAlcoholSurchargeForProduct(product, venueId: venueId);
    final eligibleHappy = isHappyHourNow &&
        product.section == 'bar' &&
        product.type == 'bar' &&
        (product.category == 'Spirits' ||
            product.category == 'Beers' ||
            product.category == 'Cocktails');
    double? basePour;
    for (final m in product.customModifiers) {
      if (m['label']?.toString() == key) {
        final customP = (m['price'] as num?)?.toDouble();
        if (customP != null && customP > 0) {
          basePour = customP;
          break;
        }
      }
    }
    final factor = ml == 60 ? 2.0 : (ml == 90 ? 3.0 : 22.0);
    final venuePour = (basePour ?? (product.price * factor).roundToDouble()) + surcharge;
    if (eligibleHappy) {
      final mult =
          (100 - storeProfile.happyHourDiscountPercent).clamp(0, 100) / 100.0;
      return (venuePour * mult).roundToDouble();
    }
    return venuePour;
  }

  void setAdHocDiscount({
    required double value,
    required bool isPercent,
    bool isComp = false,
    String reason = '',
  }) {
    if (!storeProfile.discountsEnabled) return;
    adHocDiscountValue = value.clamp(0.0, double.infinity);
    adHocDiscountIsPercent = isPercent;
    isCompBill = isComp;
    adHocDiscountReason = reason.trim();
    _auditPosEvent(
      isComp ? 'POS_COMP_APPROVED' : 'POS_DISCOUNT_APPLIED',
      'Active Table $activeTable',
      '${isComp ? '100% Comp' : (isPercent ? '$value% discount' : '₹$value discount')} applied ($adHocDiscountReason).',
      category: 'FINANCIAL',
    );
    notifyListeners();
  }

  void clearAdHocDiscount() {
    adHocDiscountValue = 0.0;
    adHocDiscountIsPercent = false;
    isCompBill = false;
    adHocDiscountReason = '';
    notifyListeners();
  }

  void toggleServiceCharge(bool val) {
    includeServiceCharge = val;
    notifyListeners();
  }

  void toggleCartCourseHold(bool val) {
    cartCourseHold = val;
    notifyListeners();
  }

  void _applyInitialRouteForUser(AppUser user) {
    orderType = PosOrderType.table;
    roomNumber = '';
    selectedInHouseRoom = null;
    waiterFloorMode = false;
    targetOpenOrderId = null;
    forceNewCustomerOrder = false;
    switch (user.role) {
      case UserRole.kitchen:
        navIndex = 0;
        activeNavKey = 'orders';
        break;
      case UserRole.waiter:
        waiterFloorMode = true;
        floorOutletFilter = 'All';
        showAllSectionsInMenu = true;
        activeVenue = 'local_bar';
        refreshInHouseRooms(silent: true);
        navIndex = 0;
        if (storeProfile.barBillingEnabled) {
          activeSection = 'bar';
          activeNavKey = 'bar';
          final lbTables = tablesForVenue('local_bar');
          if (lbTables.isNotEmpty) {
            _activeTable = lbTables.first;
          }
        } else if (storeProfile.kitchenBillingEnabled) {
          activeSection = 'restaurant';
          activeNavKey = 'restaurant';
          final r2Tables = tablesForVenue('restaurant_2');
          if (r2Tables.isNotEmpty) {
            _activeTable = r2Tables.first;
          }
        }
        break;
      case UserRole.cashier:
        activeVenue = 'restaurant_1';
        if (storeProfile.kitchenBillingEnabled) {
          activeSection = 'restaurant';
          navIndex = 0;
          activeNavKey = 'restaurant';
          final r1Tables = tablesForVenue('restaurant_1');
          if (r1Tables.isNotEmpty) {
            _activeTable = r1Tables.first;
          }
        }
        break;
      case UserRole.bartender:
        activeVenue = 'local_bar';
        if (storeProfile.barBillingEnabled) {
          activeSection = 'bar';
          navIndex = 0;
          activeNavKey = 'bar';
          final lbTables = tablesForVenue('local_bar');
          if (lbTables.isNotEmpty) {
            _activeTable = lbTables.first;
          }
        }
        break;
      case UserRole.admin:
      case UserRole.manager:
        activeVenue = 'local_bar';
        if (storeProfile.barBillingEnabled) {
          activeSection = 'bar';
          navIndex = 0;
          activeNavKey = 'bar';
          final lbTables = tablesForVenue('local_bar');
          if (lbTables.isNotEmpty) {
            _activeTable = lbTables.first;
          }
        } else if (storeProfile.kitchenBillingEnabled) {
          activeVenue = 'restaurant_1';
          activeSection = 'restaurant';
          navIndex = 0;
          activeNavKey = 'restaurant';
          final r1Tables = tablesForVenue('restaurant_1');
          if (r1Tables.isNotEmpty) {
            _activeTable = r1Tables.first;
          }
        }
        break;
    }
    syncRemoteAfterAuth();
  }

  static String _normCredential(String raw) =>
      raw.toLowerCase().trim().replaceAll(RegExp(r'\s+'), '');

  static const Map<String, String> _posAliasToEmail = {
    'bar': 'bar@varkalapark.in',
    'bartender': 'bar@varkalapark.in',
    'barcounter': 'bar@varkalapark.in',
    'bar@varkalapark.in': 'bar@varkalapark.in',
    'billing': 'billing@varkalapark.in',
    'billing@varkalapark.in': 'billing@varkalapark.in',
    'restaurant': 'billing@varkalapark.in',
    'restaurant@varkalapark.in': 'billing@varkalapark.in',
    'cashier': 'billing@varkalapark.in',
    'cashier@varkalapark.in': 'billing@varkalapark.in',
    'dining': 'billing@varkalapark.in',
    'restro': 'billing@varkalapark.in',
    'waiter': 'waiter1@varkalapark.in',
    'steward': 'waiter1@varkalapark.in',
    'waiter@varkalapark.in': 'waiter1@varkalapark.in',
    'waiter1': 'waiter1@varkalapark.in',
    'waiter1@varkalapark.in': 'waiter1@varkalapark.in',
    'waiter2': 'waiter2@varkalapark.in',
    'waiter2@varkalapark.in': 'waiter2@varkalapark.in',
    'waiter3': 'waiter3@varkalapark.in',
    'waiter3@varkalapark.in': 'waiter3@varkalapark.in',
    'waiter4': 'waiter4@varkalapark.in',
    'waiter4@varkalapark.in': 'waiter4@varkalapark.in',
    'waiter5': 'waiter5@varkalapark.in',
    'waiter5@varkalapark.in': 'waiter5@varkalapark.in',
    'waiter6': 'waiter6@varkalapark.in',
    'waiter6@varkalapark.in': 'waiter6@varkalapark.in',
    'kitchen': 'kitchen@varkalapark.in',
    'chef': 'kitchen@varkalapark.in',
    'kds': 'kitchen@varkalapark.in',
    'kitchen@varkalapark.in': 'kitchen@varkalapark.in',
    'posadmin': 'admin@varkalapark.in',
    'baradmin': 'admin@varkalapark.in',
    'restaurantadmin': 'admin@varkalapark.in',
    'admin@varkalapark.in': 'admin@varkalapark.in',
    'posmanager': 'manager@varkalapark.in',
    'barmanager': 'manager@varkalapark.in',
    'restaurantmanager': 'manager@varkalapark.in',
    'manager@varkalapark.in': 'manager@varkalapark.in',
  };

  static const Map<String, List<String>> _defaultPasswordsByEmail = {
    'admin@varkalapark.in': ['posadmin123', 'admin123'],
    'manager@varkalapark.in': ['posmanager123', 'manager123'],
    'bar@varkalapark.in': ['bar123'],
    'billing@varkalapark.in': ['billing123', 'cashier123', 'restaurant123'],
    'cashier@varkalapark.in': ['billing123', 'cashier123', 'restaurant123'],
    'waiter1@varkalapark.in': ['waiter1123', 'waiter123'],
    'waiter2@varkalapark.in': ['waiter2123'],
    'waiter3@varkalapark.in': ['waiter3123'],
    'waiter4@varkalapark.in': ['waiter4123'],
    'waiter5@varkalapark.in': ['waiter5123'],
    'waiter6@varkalapark.in': ['waiter6123'],
    'kitchen@varkalapark.in': ['kitchen123'],
  };

  /// Attempts to authenticate a Bar or Restaurant POS user via ID/email + password or PIN.
  /// Returns `{'matched': false}` when the ID does not belong to POS staff so callers
  /// can fall back to Hotel Room Management authentication cleanly.
  Future<Map<String, dynamic>> loginWithPosCredentials(
    String loginId,
    String password, {
    bool Function(UserRole role)? allowedRoleCheck,
  }) async {
    final norm = _normCredential(loginId);
    if (norm.isEmpty) return {'matched': false};

    final mappedEmail = _posAliasToEmail[norm];
    AppUser? matched;
    for (final u in staffAccounts) {
      final emailNorm = _normCredential(u.email);
      final nameNorm = _normCredential(u.name);
      final idNorm = _normCredential(u.id);
      if ((mappedEmail != null && emailNorm == mappedEmail) ||
          emailNorm == norm ||
          nameNorm == norm ||
          idNorm == norm) {
        matched = u;
        break;
      }
    }

    if (matched == null) {
      return {'matched': false};
    }

    final sec = SecurityService();
    final bool valid;
    if (_rotatedPasswordIds.contains(matched.id)) {
      valid = sec.verifySecret(password.trim(), matched.pin);
    } else {
      final allowedPws = <String>{
        matched.pin,
        ...(_defaultPasswordsByEmail[matched.email.toLowerCase()] ?? const []),
      };
      valid = allowedPws.any((expected) => sec.verifySecret(password.trim(), expected));
    }
    if (!valid) {
      _auditPosEvent(
        'POS_LOGIN_FAILED',
        'POS Session • ${matched.email}',
        'Failed password attempt for ${matched.name}.',
        category: 'SECURITY',
      );
      return {
        'matched': true,
        'success': false,
        'error': 'Invalid password for ${matched.name}.',
      };
    }

    final accessBlock = _checkPosAccessForUser(matched);
    if (accessBlock != null) {
      lastLoginBlockReason = accessBlock;
      return {
        'matched': true,
        'success': false,
        'error': accessBlock,
      };
    }

    if (allowedRoleCheck != null && !allowedRoleCheck(matched.role)) {
      const msg =
          'This ID belongs to a different station. Switch to the matching User Login Station above or tap "All Users".';
      lastLoginBlockReason = msg;
      return {
        'matched': true,
        'success': false,
        'error': msg,
      };
    }

    currentUser = matched;
    if (!ApiService.hasFirebaseIdToken) {
      await ApiService.signInFirebaseRest(
        email: matched.email,
        password: password.trim(),
      );
    }
    _cart.clear();
    appliedCoupon = null;
    selectedGuest = null;
    includeServiceCharge = false;
    _applyInitialRouteForUser(matched);
    await offlineSync.saveCurrentUser(currentUser);
    _auditPosEvent(
      'POS_USER_LOGIN',
      'POS Session • ${matched.email}',
      '${matched.name} (${matched.role.label}) signed into POS.',
      category: 'SESSION',
    );
    notifyListeners();
    return {'matched': true, 'success': true, 'user': matched};
  }

  Future<void> enterPosFromPms({
    required String name,
    required String email,
    required bool isManager,
    bool isReception = false,
  }) async {
    final targetRole = isReception
        ? UserRole.cashier
        : (isManager ? UserRole.manager : UserRole.admin);
    final targetId = isReception
        ? 'pms_pos_reception'
        : (isManager ? 'pms_pos_manager' : 'pms_pos_admin');
    currentUser = AppUser(
      id: targetId,
      name: name,
      email: email.isNotEmpty
          ? email
          : (isReception
              ? 'reception@varkalapark.com'
              : (isManager ? 'manager@varkalapark.com' : 'admin@varkalapark.com')),
      role: targetRole,
      pin: '',
    );
    _cart.clear();
    appliedCoupon = null;
    selectedGuest = null;
    includeServiceCharge = false;
    activeNavKey = targetRole.canTakeOrders
        ? (storeProfile.kitchenBillingEnabled
            ? (isReception ? 'restaurant' : (storeProfile.barBillingEnabled ? 'bar' : 'restaurant'))
            : 'bar')
        : 'orders';
    if (isReception && storeProfile.roomChargeEnabled) {
      orderType = PosOrderType.room;
      _activeTable = 'Room Service';
      roomNumber = '';
      selectedInHouseRoom = null;
    }
    navIndex = 0;
    await offlineSync.saveCurrentUser(currentUser);
    syncRemoteAfterAuth();
    if (isReception) {
      refreshInHouseRooms(silent: true);
    }
    _auditPosEvent(
      'POS_PORTAL_SWITCH',
      'PMS -> POS • $name',
      '$name switched directly into Bar & Restaurant POS as ${targetRole.label}.',
      category: 'SESSION',
    );
    notifyListeners();
  }

  void clearSessionSilent() {
    currentUser = null;
    _cart.clear();
    appliedCoupon = null;
    selectedGuest = null;
    includeServiceCharge = false;
    waiterFloorMode = false;
    targetOpenOrderId = null;
    forceNewCustomerOrder = false;
    offlineSync.saveCurrentUser(null);
    notifyListeners();
  }

  Future<List<hotel_models.Reservation>> fetchInHouseHotelRooms() async {
    try {
      final all = await ApiService().getReservations();
      final active = all
          .where((r) => ApiService.isReservationActiveForPosRoom(r))
          .toList();
      active.sort((a, b) {
        final aIn = a.status.trim().toUpperCase() == 'CHECKED_IN' ? 0 : 1;
        final bIn = b.status.trim().toUpperCase() == 'CHECKED_IN' ? 0 : 1;
        if (aIn != bIn) return aIn.compareTo(bIn);
        final dateCmp = a.checkInDate.compareTo(b.checkInDate);
        if (dateCmp != 0) return dateCmp;
        final aNum = int.tryParse(a.roomNumber.trim()) ?? 999999;
        final bNum = int.tryParse(b.roomNumber.trim()) ?? 999999;
        if (aNum != bNum) return aNum.compareTo(bNum);
        return a.roomNumber.compareTo(b.roomNumber);
      });
      return active;
    } catch (_) {
      return const [];
    }
  }

  String? lastLoginBlockReason;
  int _failedPinAttempts = 0;
  DateTime? _pinLockoutUntil;

  String? _checkPosAccessForUser(AppUser user) {
    if (!storeProfile.kitchenBillingEnabled &&
        !storeProfile.barBillingEnabled &&
        user.role != UserRole.admin) {
      return 'Bar & Kitchen POS Billing are currently turned OFF by Hotel Admin.';
    }
    if (user.role == UserRole.bartender && !storeProfile.barBillingEnabled) {
      return 'Bar Drinks Billing is currently turned OFF by Hotel Admin.';
    }
    if ((user.role == UserRole.cashier ||
            user.role == UserRole.waiter ||
            user.role == UserRole.kitchen) &&
        !storeProfile.kitchenBillingEnabled) {
      return 'Kitchen / Restaurant Billing is currently turned OFF by Hotel Admin.';
    }
    if (user.role == UserRole.kitchen && !storeProfile.kdsEnabled) {
      return 'Kitchen Display (KDS) is currently turned OFF by Hotel Admin.';
    }
    return null;
  }

  // Auth Methods
  Future<bool> loginWithPin(
    String pin, {
    bool Function(UserRole role)? allowedRoleCheck,
  }) async {
    lastLoginBlockReason = null;
    if (_pinLockoutUntil != null && DateTime.now().isBefore(_pinLockoutUntil!)) {
      final secs =
          _pinLockoutUntil!.difference(DateTime.now()).inSeconds.clamp(1, 60);
      lastLoginBlockReason =
          'Too many failed PIN attempts. Wait ${secs}s before retrying.';
      notifyListeners();
      return false;
    }
    final sec = SecurityService();
    final match =
        staffAccounts.where((u) => sec.verifySecret(pin, u.pin)).toList();
    if (match.isEmpty) {
      _failedPinAttempts += 1;
      if (_failedPinAttempts >= 5) {
        _pinLockoutUntil = DateTime.now().add(const Duration(seconds: 60));
        _failedPinAttempts = 0;
        lastLoginBlockReason =
            'Too many failed PIN attempts. Locked for 60 seconds.';
      } else {
        lastLoginBlockReason =
            'Wrong PIN (${5 - _failedPinAttempts} attempt(s) left before 60s cooldown).';
      }
      _auditPosEvent(
        'POS_PIN_FAILED',
        'POS PIN Pad',
        'Invalid 4-digit PIN entered.',
        category: 'SECURITY',
      );
      notifyListeners();
      return false;
    }

    _failedPinAttempts = 0;
    _pinLockoutUntil = null;

    final block = _checkPosAccessForUser(match.first);
    if (block != null) {
      lastLoginBlockReason = block;
      notifyListeners();
      return false;
    }
    if (allowedRoleCheck != null && !allowedRoleCheck(match.first.role)) {
      lastLoginBlockReason =
          'That PIN belongs to ${match.first.role.label}. Select the matching User Login Station or "All Users".';
      notifyListeners();
      return false;
    }
    currentUser = match.first;
    _cart.clear();
    appliedCoupon = null;
    selectedGuest = null;
    includeServiceCharge = false;
    _applyInitialRouteForUser(currentUser!);
    await offlineSync.saveCurrentUser(currentUser);
    _auditPosEvent(
      'POS_USER_LOGIN',
      'POS PIN Login • ${currentUser!.email}',
      '${currentUser!.name} (${currentUser!.role.label}) unlocked POS with PIN.',
      category: 'SESSION',
    );
    notifyListeners();
    return true;
  }

  Future<String?> loginWithEmail(String email, String password) async {
    if (firebase.isConnected) {
      try {
        final fbUser = await firebase.signInWithEmail(email, password);
        if (fbUser != null) {
          final targetEmail = (fbUser.email ?? email).trim().toLowerCase();
          final staffMatch = staffAccounts
              .where((u) => u.email.trim().toLowerCase() == targetEmail)
              .firstOrNull;
          currentUser = AppUser(
            id: staffMatch?.id ?? fbUser.uid,
            name: staffMatch?.name ?? (fbUser.displayName ?? email.split('@').first),
            email: fbUser.email ?? email,
            role: staffMatch?.role ?? UserRole.waiter,
            pin: staffMatch?.pin ?? '',
          );
          _applyInitialRouteForUser(currentUser!);
          await offlineSync.saveCurrentUser(currentUser);
          notifyListeners();
          return null;
        }
      } catch (e) {
        return e.toString();
      }
    }
    final credRes = await loginWithPosCredentials(email, password);
    if (credRes['matched'] == true && credRes['success'] == true) {
      return null;
    }
    return credRes['error']?.toString() ??
        'Invalid credentials. Enter valid email and password or 4-digit PIN.';
  }

  Future<void> logout() async {
    if (currentUser != null) {
      _auditPosEvent(
        'POS_USER_LOGOUT',
        'POS Session • ${currentUser!.email}',
        '${currentUser!.name} signed out of POS.',
        category: 'SESSION',
      );
    }
    await firebase.signOut();
    currentUser = null;
    _cart.clear();
    appliedCoupon = null;
    selectedGuest = null;
    includeServiceCharge = false;
    waiterFloorMode = false;
    targetOpenOrderId = null;
    forceNewCustomerOrder = false;
    await offlineSync.saveCurrentUser(null);
    notifyListeners();
  }

  // Cart & Promo operations
  bool canAddProductToCart(Product product, {int unitsNeeded = 1}) {
    if (product.section == 'restaurant' && !storeProfile.kitchenBillingEnabled) {
      lastStockWarning = 'Kitchen / Food Billing is turned OFF by Admin.';
      return false;
    }
    if (product.section == 'bar' && !storeProfile.barBillingEnabled) {
      lastStockWarning = 'Bar Drinks Billing is turned OFF by Admin.';
      return false;
    }
    if (!product.isAvailable) {
      lastStockWarning = '${product.name} is turned OFF by Admin.';
      return false;
    }
    if (!storeProfile.isCategoryEnabled(product.section, product.category)) {
      lastStockWarning = '${product.category} category is turned OFF by Admin.';
      return false;
    }
    if (product.isOutOfStock) {
      lastStockWarning = '${product.name} is OUT OF STOCK.';
      return false;
    }
    final alreadyInCartUnits = _cart
        .where((c) => c.product.id == product.id)
        .fold(0, (s, c) => s + (c.quantity * c.effectiveDeductionPerUnit));
    if (alreadyInCartUnits + unitsNeeded > product.stockLeft) {
      lastStockWarning =
          'Only ${product.stockLeft} ${product.unit} left for ${product.name}.';
      return false;
    }
    for (final bom in product.recipeBom) {
      final ingId = bom['productId']?.toString() ?? '';
      final bomQty = (bom['qty'] as num?)?.toInt() ?? 0;
      if (ingId.isEmpty || bomQty <= 0) continue;
      final ingIdx = _products.indexWhere((p) => p.id == ingId);
      if (ingIdx >= 0 && _products[ingIdx].stockLeft < bomQty) {
        lastStockWarning =
            'Ingredient ${_products[ingIdx].name} is out of stock for ${product.name}.';
        return false;
      }
    }
    lastStockWarning = null;
    return true;
  }

  bool addToCart(
    Product product, {
    String note = '',
    String selectedOption = '',
    double? priceOverride,
  }) {
    final effDed = _effectiveDeductionForOption(product, selectedOption);
    if (!canAddProductToCart(product, unitsNeeded: effDed)) {
      notifyListeners();
      return false;
    }
    final effectiveBase = priceOverride ?? effectivePriceForProduct(product);
    final venueBase = venueBasePriceForProduct(product);
    final happyNote = (happyHourActive &&
            priceOverride == null &&
            effectiveBase < venueBase)
        ? (note.isEmpty ? 'Happy Hour 20% Off' : '$note • Happy Hour')
        : note;
    final target = CartItem(
      product: product,
      note: happyNote,
      selectedOption: selectedOption,
      priceOverride: effectiveBase,
    );
    final index = _cart.indexWhere((item) => item.cartKey == target.cartKey);
    if (index >= 0) {
      _cart[index].quantity++;
    } else {
      _cart.add(target);
    }
    notifyListeners();
    return true;
  }

  int _effectiveDeductionForOption(Product product, String selectedOption) {
    if (product.unit == 'ml') {
      final lower = selectedOption.toLowerCase();
      if (lower.contains('750ml') || lower.contains('full bottle')) return 750;
      if (lower.contains('90ml')) return 90;
      if (lower.contains('60ml')) return 60;
    }
    return product.deductionPerUnit;
  }

  /// Applies Recipe BOM stock changes across ingredient products (negative delta = deduct, positive = restore).
  List<Product> _applyBomStockDelta(
    List<Product> list,
    Product parent,
    int unitCountDelta,
  ) {
    final List<Product> touched = [];
    if (parent.recipeBom.isEmpty || unitCountDelta == 0) return touched;
    for (final bom in parent.recipeBom) {
      final ingId = bom['productId']?.toString() ?? '';
      final bomQty = (bom['qty'] as num?)?.toInt() ?? 0;
      if (ingId.isEmpty || bomQty <= 0) continue;
      final ingIdx = list.indexWhere((p) => p.id == ingId);
      if (ingIdx >= 0) {
        final ing = list[ingIdx];
        final next = (ing.stockLeft + (unitCountDelta * bomQty)).clamp(0, 999999);
        final updatedIng = ing.copyWith(stockLeft: next);
        list[ingIdx] = updatedIng;
        touched.add(updatedIng);
      }
    }
    return touched;
  }

  void updateQuantity(String productId, int delta) {
    final index = _cart.indexWhere((item) => item.product.id == productId);
    if (index >= 0) {
      _cart[index].quantity += delta;
      if (_cart[index].quantity <= 0) {
        _cart.removeAt(index);
      }
      if (_cart.isEmpty) {
        appliedCoupon = null;
      }
      notifyListeners();
    }
  }

  void updateQuantityByKey(String cartKey, int delta) {
    final index = _cart.indexWhere((item) => item.cartKey == cartKey);
    if (index >= 0) {
      _cart[index].quantity += delta;
      if (_cart[index].quantity <= 0) {
        _cart.removeAt(index);
      }
      if (_cart.isEmpty) {
        appliedCoupon = null;
      }
      notifyListeners();
    }
  }

  void updateCartItemNote(String cartKey, String note) {
    final index = _cart.indexWhere((item) => item.cartKey == cartKey);
    if (index >= 0) {
      _cart[index].note = note;
      notifyListeners();
    }
  }

  void removeFromCart(String productId) {
    _cart.removeWhere((item) => item.product.id == productId);
    if (_cart.isEmpty) {
      appliedCoupon = null;
    }
    notifyListeners();
  }

  void removeFromCartByKey(String cartKey) {
    _cart.removeWhere((item) => item.cartKey == cartKey);
    if (_cart.isEmpty) {
      appliedCoupon = null;
    }
    notifyListeners();
  }

  void clearCart() {
    _cart.clear();
    appliedCoupon = null;
    clearAdHocDiscount();
    selectedGuest = null;
    notifyListeners();
  }

  void setSelectedGuest(CustomerProfile? guest) {
    selectedGuest = guest;
    notifyListeners();
  }

  String? applyCouponCode(String code) {
    if (!storeProfile.tableServiceEnabled && orderType == PosOrderType.table) {
      if (storeProfile.roomChargeEnabled) {
        orderType = PosOrderType.room;
        _activeTable = 'Room Service';
      } else if (storeProfile.takeawayEnabled) {
        orderType = PosOrderType.takeaway;
        _activeTable = 'Takeaway Counter';
      }
    }
    if (!storeProfile.isCategoryEnabled('bar', _selectedBarCategory)) {
      _selectedBarCategory = 'All';
    }
    if (!storeProfile.isCategoryEnabled('restaurant', _selectedRestaurantCategory)) {
      _selectedRestaurantCategory = 'All';
    }
    if (!storeProfile.discountsEnabled) {
      return 'Discounts & promo codes are turned OFF by Admin.';
    }
    final clean = code.trim().toUpperCase();
    if (clean.isEmpty) {
      appliedCoupon = null;
      notifyListeners();
      return null;
    }
    if (_cart.isEmpty) {
      return 'Add at least 1 item to apply a discount code.';
    }
    final matches =
        _coupons.where((c) => c.code.toUpperCase() == clean && c.isActive);
    if (matches.isEmpty) {
      return 'Invalid or inactive coupon code.';
    }
    final coupon = matches.first;
    if (coupon.isExpired) {
      return 'Coupon $clean has expired.';
    }
    if (coupon.isUsageExhausted) {
      return 'Coupon $clean has reached its maximum usage limit (${coupon.maxUses}).';
    }
    if (coupon.type == 'percent' && (coupon.value <= 0 || coupon.value > 100)) {
      return 'Invalid percentage discount (> 100%).';
    }
    final eligible = coupon.excludeLiquor
        ? (cartSubtotal - cartAlcoholSubtotal).clamp(0.0, double.infinity)
        : cartSubtotal;
    if (coupon.excludeLiquor && eligible <= 0) {
      return 'Coupon $clean excludes liquor & bar alcohol items.';
    }
    if (eligible < coupon.minOrder) {
      return 'Minimum eligible order ₹${coupon.minOrder.toStringAsFixed(0)} required for $clean.';
    }
    appliedCoupon = coupon;
    notifyListeners();
    return null;
  }

  void clearCoupon() {
    appliedCoupon = null;
    notifyListeners();
  }

  Future<BillOrder?> processCheckout({
    required String paymentMethod,
    String splitSummary = 'Full Bill',
    bool keepOpen = false,
    double cashTendered = 0.0,
    double changeDue = 0.0,
    Map<String, double> paymentSplits = const {},
  }) async {
    if (_cart.isEmpty) return null;
    if (!storeProfile.kitchenBillingEnabled && !storeProfile.barBillingEnabled) {
      lastSyncError = 'POS Billing is currently paused by Hotel Admin.';
      notifyListeners();
      return null;
    }
    if (paymentMethod == 'Room Charge' && !storeProfile.roomChargeEnabled) {
      lastSyncError = 'Room Charge billing is currently turned OFF by Admin.';
      notifyListeners();
      return null;
    }
    if (orderType == PosOrderType.takeaway && !storeProfile.takeawayEnabled) {
      lastSyncError = 'Takeaway billing is currently turned OFF by Admin.';
      notifyListeners();
      return null;
    }
    if (!keepOpen &&
        currentUser != null &&
        !currentUser!.role.canSettleBills) {
      lastSyncError =
          'Waiter / order-only staff cannot settle bills. Tap Hold / KOT to send the order to the Billing section.';
      notifyListeners();
      return null;
    }

    lastSyncError = null;
    String tableUsed = activeTable;
    if (keepOpen && orderType == PosOrderType.takeaway) {
      final tokenCount = _orders
              .where((o) =>
                  o.isOpen &&
                  o.tableNumber.toLowerCase().startsWith('takeaway'))
              .length +
          1;
      tableUsed = 'Takeaway #$tokenCount';
    }
    BillOrder? existingOpen;
    if (keepOpen) {
      if (orderType != PosOrderType.takeaway && targetOpenOrderId != null) {
        existingOpen = _orders
            .where((o) => o.isOpen && o.id == targetOpenOrderId)
            .firstOrNull;
        if (existingOpen != null) {
          tableUsed = existingOpen.tableNumber;
        }
      } else if (orderType == PosOrderType.table && forceNewCustomerOrder) {
        existingOpen = null;
        final existingForBase = openOrdersForTable(tableUsed);
        if (existingForBase.isNotEmpty) {
          int nextNum = existingForBase.length + 1;
          while (existingForBase
              .any((o) => o.tableNumber == '$tableUsed (Guest #$nextNum)')) {
            nextNum++;
          }
          tableUsed = '$tableUsed (Guest #$nextNum)';
        }
      } else {
        existingOpen = openOrderForTable(tableUsed);
      }
    }
    final prefix = activeSection == 'bar' ? 'BAR' : 'RES';
    final orderId =
        existingOpen?.id ?? '$prefix-${_uuid.v4().substring(0, 5).toUpperCase()}';
    final now = DateTime.now();

    final List<KOTItem> barItems = [];
    final List<KOTItem> kitchenItems = [];
    final List<Product> updatedProductsList = List<Product>.from(_products);
    final List<Product> modifiedProducts = [];
    final List<AppNotification> pendingAlerts = [];

    for (final item in _cart) {
      final idx =
          updatedProductsList.indexWhere((p) => p.id == item.product.id);
      if (idx >= 0) {
        final prod = updatedProductsList[idx];
        final pourUnit = item.effectiveDeductionPerUnit;
        final deduction = item.quantity * pourUnit;
        final nextStock = (prod.stockLeft - deduction).clamp(0, 999999);
        final updated = prod.copyWith(
          stockLeft: nextStock,
          totalSoldUnits: prod.totalSoldUnits + item.quantity,
        );
        updatedProductsList[idx] = updated;
        modifiedProducts.add(updated);

        // Apply Recipe / BOM ingredient deductions (e.g. cocktails & combos)
        final bomTouched =
            _applyBomStockDelta(updatedProductsList, updated, -item.quantity);
        modifiedProducts.addAll(bomTouched);

        for (final checkProd in [updated, ...bomTouched]) {
          if (checkProd.isLowStock &&
              !pendingAlerts.any((a) => a.title.endsWith(checkProd.name))) {
            pendingAlerts.add(
              AppNotification(
                id: _uuid.v4(),
                title: checkProd.isOutOfStock
                    ? 'OUT OF STOCK: ${checkProd.name}'
                    : 'Low Stock Alert: ${checkProd.name}',
                body: checkProd.isOutOfStock
                    ? '0 ${checkProd.unit} left. Reorder immediately.'
                    : 'Remaining: ${checkProd.stockLeft} ${checkProd.unit} (${checkProd.bottlePegSummary}). Threshold: ${checkProd.effectiveReorderThreshold} ${checkProd.unit}.',
                type: 'low_stock',
                createdAt: now,
              ),
            );
          }
        }
      }

      final pourUnit = item.effectiveDeductionPerUnit;
      final noteSuffix = item.note.isNotEmpty ? ' • Note: ${item.note}' : '';
      final catLower = item.product.category.toLowerCase();
      final itemCourse = item.product.type == 'bar'
          ? 'Drinks'
          : (catLower.contains('starter') ||
                  catLower.contains('snack') ||
                  catLower.contains('mixer'))
              ? 'Starter'
              : 'Main';
      final kotItem = KOTItem(
        name: item.displayName,
        quantity: item.quantity,
        unitNote: (item.product.unit == 'ml'
                ? '${item.quantity * pourUnit}ml'
                : '${item.quantity}x') +
            noteSuffix,
        course: itemCourse,
      );
      if (item.product.type == 'bar') {
        barItems.add(kotItem);
      } else {
        kitchenItems.add(kotItem);
      }
    }

    final ticketKind = existingOpen != null ? 'ADD' : 'NEW';
    final List<KOTTicket> generatedKots = [];
    if (barItems.isNotEmpty) {
      generatedKots.add(
        KOTTicket(
          id: 'KOT-B-${_uuid.v4().substring(0, 4).toUpperCase()}',
          orderId: orderId,
          tableNumber: tableUsed,
          destination: 'BAR',
          items: barItems,
          ticketType: ticketKind,
          course: 'Drinks',
          isFired: true,
          createdAt: now,
        ),
      );
    }
    if (kitchenItems.isNotEmpty) {
      final hasMain = kitchenItems.any((k) => k.course == 'Main');
      generatedKots.add(
        KOTTicket(
          id: 'KOT-K-${_uuid.v4().substring(0, 4).toUpperCase()}',
          orderId: orderId,
          tableNumber: tableUsed,
          destination: 'KITCHEN',
          items: kitchenItems,
          ticketType: ticketKind,
          course: hasMain ? 'Main' : 'Starter',
          isFired: !cartCourseHold,
          createdAt: now,
        ),
      );
    }

    final mergedItems = [
      if (existingOpen != null) ...existingOpen.items,
      ..._cart.map((e) {
        final m = e.toMap();
        final alc = _cartItemAlcoholAmount(e);
        if (alc > 0) m['alcoholAmount'] = alc;
        return m;
      }),
    ];
    final double combinedSub = _r2(mergedItems.fold(
      0.0,
      (sum, i) =>
          sum +
          (((i['price'] as num?)?.toDouble() ?? 0.0) *
              ((i['quantity'] as num?)?.toInt() ?? 1)),
    ));
    final double combinedAlcoholSub = _r2(mergedItems
        .fold(0.0, (sum, i) => sum + _mapAlcoholAmount(i)));
    final double couponDiscAmt =
        _r2((existingOpen?.couponDiscount ?? 0.0) + cartCouponDiscount);
    final double adHocDiscAmt =
        _r2((existingOpen?.adHocDiscount ?? 0.0) + cartAdHocDiscount);
    final double discountAmt =
        _r2((existingOpen?.discount ?? 0.0) + cartDiscount);
    final String couponStr = appliedCoupon?.code ?? existingOpen?.couponCode ?? '';
    final String discReason = isCompBill
        ? (adHocDiscountReason.isNotEmpty ? '100% Comp ($adHocDiscountReason)' : '100% Comp')
        : (adHocDiscountReason.isNotEmpty
            ? adHocDiscountReason
            : (adHocDiscountValue > 0
                ? (adHocDiscountIsPercent
                    ? '${adHocDiscountValue.toStringAsFixed(0)}%'
                    : '₹${adHocDiscountValue.toStringAsFixed(0)}')
                : (existingOpen?.discountReason ?? '')));
    final double newBatchSvc = includeServiceCharge
        ? _r2((cartSubtotal - cartDiscount).clamp(0.0, double.infinity) * 0.05)
        : 0.0;
    final double svc =
        _r2((existingOpen?.serviceCharge ?? 0.0) + newBatchSvc);
    final taxResult = _computeOrderTotals(
      subtotal: combinedSub,
      alcoholSubtotal: combinedAlcoholSub,
      discount: discountAmt,
      serviceCharge: svc,
      foodOnlyDiscount:
          (appliedCoupon?.excludeLiquor == true) ? cartCouponDiscount : 0.0,
    );

    final hasBarRev =
        mergedItems.any((i) => isBarOrderItem(i, activeSection));
    final hasRestRev =
        mergedItems.any((i) => !isBarOrderItem(i, activeSection));
    final derivedSection = existingOpen != null &&
            (existingOpen.section == 'bar' || existingOpen.section == 'restaurant')
        ? ((hasBarRev && !hasRestRev)
            ? 'bar'
            : (!hasBarRev && hasRestRev
                ? 'restaurant'
                : existingOpen.section))
        : (hasBarRev && !hasRestRev
            ? 'bar'
            : (!hasBarRev && hasRestRev ? 'restaurant' : activeSection));

    final order = BillOrder(
      id: orderId,
      section: derivedSection,
      venueId: existingOpen?.venueId ?? activeVenue,
      venueName: existingOpen?.venueName ?? storeProfile.venueLabel(activeVenue),
      tableNumber: tableUsed,
      roomNumber: roomNumber,
      items: mergedItems,
      subtotal: combinedSub,
      discount: discountAmt,
      couponDiscount: couponDiscAmt,
      adHocDiscount: adHocDiscAmt,
      couponCode: couponStr,
      cgst: taxResult.cgst,
      sgst: taxResult.sgst,
      liquorTax: taxResult.liquorTax,
      roundOff: taxResult.roundOff,
      serviceCharge: svc,
      total: taxResult.total,
      paymentMethod: keepOpen ? 'Open Tab' : paymentMethod,
      splitSummary: keepOpen ? 'Running Table' : splitSummary,
      paymentSplits: keepOpen ? const {} : paymentSplits,
      cashTendered: keepOpen ? 0.0 : cashTendered,
      changeDue: keepOpen ? 0.0 : changeDue,
      discountReason: discReason,
      cashierName: currentUser?.name ?? 'Staff',
      guestName: selectedGuest?.name ?? existingOpen?.guestName ?? '',
      guestPhone: selectedGuest?.phone ?? existingOpen?.guestPhone ?? '',
      status: keepOpen ? 'open' : 'paid',
      createdAt: existingOpen?.createdAt ?? now,
      syncedToFirebase: firebase.isConnected,
    );

    if (!keepOpen && paymentMethod == 'Room Charge') {
      if (order.roomNumber.trim().isEmpty) {
        lastSyncError = 'Please select an active Booked or Checked-In Room before posting a Room Charge.';
        notifyListeners();
        return null;
      }
      final resId = (selectedInHouseRoom != null &&
              selectedInHouseRoom!.roomNumber.trim() == order.roomNumber.trim())
          ? selectedInHouseRoom!.id
          : null;
      final folioPosted = await ApiService().postPosChargeToRoom(
        roomNumber: order.roomNumber,
        orderId: order.id,
        section: order.section,
        amount: order.total,
        summary: '${order.items.fold<int>(0, (s, i) => s + ((i['quantity'] as num?)?.toInt() ?? 1))} item(s) • ${_formatTargetLabel(order.tableNumber)}',
        reservationId: resId,
      );
      if (!folioPosted) {
        lastSyncError =
            'Could not post Room Charge to Room ${order.roomNumber} (check booking is active and not checked out).';
        notifyListeners();
        return null;
      }
    }

    if (firebase.isConnected) {
      try {
        await firebase.syncCheckout(
          order: order,
          kots: generatedKots,
          updatedProducts: modifiedProducts,
        );
        order.syncedToFirebase = true;
      } catch (e) {
        lastSyncError = 'Immediate cloud sync failed: $e';
        notifyListeners();
        return null;
      }
    }

    _products = updatedProductsList;
    await offlineSync.saveProducts(_products);
    await offlineSync.saveOrder(order);
    await historyApi.upsertOrder(order);
    await ApiService().upsertPosOrder(order.toMap());

    final existingIdx = _orders.indexWhere((o) => o.id == order.id);
    if (existingIdx >= 0) {
      _orders[existingIdx] = order;
    } else {
      _orders.insert(0, order);
    }

    for (final k in generatedKots) {
      await offlineSync.saveKOT(k);
      await historyApi.upsertKOT(k);
      _kots.insert(0, k);
    }
    if (generatedKots.isNotEmpty) {
      dl.playKdsChime();
    }

    for (final alert in pendingAlerts) {
      _notifications.insert(0, alert);
      await offlineSync.saveNotification(alert);
    }

    // Award guest CRM loyalty points when settling a paid bill
    if (!keepOpen && selectedGuest != null) {
      await _recordGuestVisit(selectedGuest!, order.total);
    }
    if (!keepOpen && appliedCoupon != null) {
      appliedCoupon!.usedCount += 1;
      await offlineSync.saveCoupons(_coupons);
    }

    _cart.clear();
    appliedCoupon = null;
    clearAdHocDiscount();
    selectedGuest = null;
    includeServiceCharge = false;
    cartCourseHold = false;
    if (keepOpen) {
      targetOpenOrderId = order.id;
      forceNewCustomerOrder = false;
    } else {
      targetOpenOrderId = null;
      forceNewCustomerOrder = false;
    }
    notifyListeners();
    return order;
  }

  Future<BillOrder?> settleOpenOrder(
    String orderId, {
    required String paymentMethod,
    String splitSummary = 'Full Bill',
    PromoCoupon? extraCoupon,
    String? roomNumberOverride,
    double cashTendered = 0.0,
    double changeDue = 0.0,
    Map<String, double> paymentSplits = const {},
  }) async {
    if (currentUser != null && !currentUser!.role.canSettleBills) {
      lastSyncError =
          'Only Billing / Cashier, Bartender, Manager, or Admin can settle bills.';
      notifyListeners();
      return null;
    }
    final idx = _orders.indexWhere((o) => o.id == orderId);
    if (idx < 0) return null;

    final existing = _orders[idx];
    final targetRoom = (roomNumberOverride != null && roomNumberOverride.trim().isNotEmpty)
        ? roomNumberOverride.trim()
        : existing.roomNumber;
    final double eligibleForExtraCoupon = (extraCoupon?.excludeLiquor == true)
        ? (existing.subtotal - existing.alcoholSubtotal)
            .clamp(0.0, double.infinity)
        : existing.subtotal;
    final extraDisc =
        _r2(extraCoupon?.calculateDiscount(eligibleForExtraCoupon) ?? 0.0);
    if (extraCoupon != null && extraDisc > 0) {
      extraCoupon.usedCount += 1;
      await offlineSync.saveCoupons(_coupons);
    }
    final totalDisc = _r2(
        (existing.discount + extraDisc).clamp(0.0, existing.subtotal));
    final taxResult = _computeOrderTotals(
      subtotal: existing.subtotal,
      alcoholSubtotal: existing.alcoholSubtotal,
      discount: totalDisc,
      serviceCharge: existing.serviceCharge,
      foodOnlyDiscount:
          (extraCoupon?.excludeLiquor == true) ? extraDisc : 0.0,
    );

    final settled = BillOrder(
      id: existing.id,
      section: existing.section,
      venueId: existing.venueId,
      venueName: existing.venueName,
      tableNumber: existing.tableNumber,
      roomNumber: targetRoom,
      items: existing.items,
      subtotal: existing.subtotal,
      discount: totalDisc,
      couponDiscount: _r2(existing.couponDiscount + extraDisc),
      adHocDiscount: existing.adHocDiscount,
      couponCode: extraCoupon?.code ?? existing.couponCode,
      cgst: taxResult.cgst,
      sgst: taxResult.sgst,
      liquorTax: taxResult.liquorTax,
      roundOff: taxResult.roundOff,
      serviceCharge: existing.serviceCharge,
      total: taxResult.total,
      paymentMethod: paymentMethod,
      splitSummary: splitSummary,
      paymentSplits: paymentSplits,
      cashTendered: cashTendered,
      changeDue: changeDue,
      discountReason: existing.discountReason,
      cashierName: currentUser?.name ?? existing.cashierName,
      guestName: existing.guestName,
      guestPhone: existing.guestPhone,
      status: 'paid',
      reprintCount: existing.reprintCount,
      createdAt: existing.createdAt,
      syncedToFirebase: firebase.isConnected,
    );

    if (paymentMethod == 'Room Charge') {
      if (settled.roomNumber.trim().isEmpty) {
        lastSyncError = 'Please select an active Booked or Checked-In Room before posting a Room Charge.';
        notifyListeners();
        return null;
      }
      final resId = (selectedInHouseRoom != null &&
              selectedInHouseRoom!.roomNumber.trim() == settled.roomNumber.trim())
          ? selectedInHouseRoom!.id
          : null;
      final folioPosted = await ApiService().postPosChargeToRoom(
        roomNumber: settled.roomNumber,
        orderId: settled.id,
        section: settled.section,
        amount: settled.total,
        summary: '${settled.items.fold<int>(0, (s, i) => s + ((i['quantity'] as num?)?.toInt() ?? 1))} item(s) • ${_formatTargetLabel(settled.tableNumber)}',
        reservationId: resId,
      );
      if (!folioPosted) {
        lastSyncError =
            'Could not post Room Charge to Room ${settled.roomNumber} (check booking is active and not checked out).';
        notifyListeners();
        return null;
      }
    }

    if (firebase.isConnected) {
      try {
        await firebase.syncCheckout(
          order: settled,
          kots: const [],
          updatedProducts: const [],
        );
      } catch (e) {
        lastSyncError = 'Cloud settle sync failed: $e';
        notifyListeners();
        return null;
      }
    }

    _orders[idx] = settled;
    await offlineSync.saveOrder(settled);
    await historyApi.upsertOrder(settled);
    await ApiService().upsertPosOrder(settled.toMap());
    if (settled.guestPhone.isNotEmpty) {
      final gIdx = _customers.indexWhere((c) => c.phone == settled.guestPhone);
      if (gIdx >= 0) {
        await _recordGuestVisit(_customers[gIdx], settled.total);
      }
    }
    notifyListeners();
    onSnapshotCommit?.call();
    return settled;
  }

  Future<void> transferTable(String fromTable, String toTable) async {
    if (fromTable == toTable) return;
    final fromIdx =
        _orders.indexWhere((o) => o.isOpen && o.tableNumber == fromTable);
    if (fromIdx < 0) return;

    final fromOrder = _orders[fromIdx];
    final toIdx =
        _orders.indexWhere((o) => o.isOpen && o.tableNumber == toTable);
    late final BillOrder? updatedTarget;
    final List<KOTTicket> updatedKots = [];

    if (toIdx >= 0) {
      // Merge into target open table
      final toOrder = _orders[toIdx];
      final mergedItems = [...toOrder.items, ...fromOrder.items];
      final sub = _r2(toOrder.subtotal + fromOrder.subtotal);
      final alcSub =
          _r2(toOrder.alcoholSubtotal + fromOrder.alcoholSubtotal);
      final disc = _r2(toOrder.discount + fromOrder.discount);
      final svc = _r2(toOrder.serviceCharge + fromOrder.serviceCharge);
      final taxResult = _computeOrderTotals(
        subtotal: sub,
        alcoholSubtotal: alcSub,
        discount: disc,
        serviceCharge: svc,
      );
      final merged = BillOrder(
        id: toOrder.id,
        section: toOrder.section,
        venueId: toOrder.venueId,
        venueName: toOrder.venueName,
        tableNumber: toTable,
        items: mergedItems,
        subtotal: sub,
        discount: disc,
        couponCode: toOrder.couponCode.isNotEmpty
            ? toOrder.couponCode
            : fromOrder.couponCode,
        cgst: taxResult.cgst,
        sgst: taxResult.sgst,
        liquorTax: taxResult.liquorTax,
        roundOff: taxResult.roundOff,
        serviceCharge: svc,
        total: taxResult.total,
        paymentMethod: 'Open Tab',
        splitSummary: 'Merged ($fromTable -> $toTable)',
        cashierName: currentUser?.name ?? toOrder.cashierName,
        guestName: toOrder.guestName.isNotEmpty
            ? toOrder.guestName
            : fromOrder.guestName,
        guestPhone: toOrder.guestPhone.isNotEmpty
            ? toOrder.guestPhone
            : fromOrder.guestPhone,
        status: 'open',
        createdAt: toOrder.createdAt,
      );
      _orders[toIdx] = merged;
      updatedTarget = merged;
      _orders.removeAt(fromIdx);
    } else {
      final moved = BillOrder(
        id: fromOrder.id,
        section: fromOrder.section,
        venueId: venueForTable(toTable),
        venueName: storeProfile.venueLabel(venueForTable(toTable)),
        tableNumber: toTable,
        items: fromOrder.items,
        subtotal: fromOrder.subtotal,
        discount: fromOrder.discount,
        couponCode: fromOrder.couponCode,
        cgst: fromOrder.cgst,
        sgst: fromOrder.sgst,
        liquorTax: fromOrder.liquorTax,
        roundOff: fromOrder.roundOff,
        serviceCharge: fromOrder.serviceCharge,
        total: fromOrder.total,
        paymentMethod: fromOrder.paymentMethod,
        splitSummary: fromOrder.splitSummary,
        cashierName: fromOrder.cashierName,
        guestName: fromOrder.guestName,
        guestPhone: fromOrder.guestPhone,
        status: 'open',
        createdAt: fromOrder.createdAt,
      );
      _orders[fromIdx] = moved;
      updatedTarget = moved;
    }

    for (var i = 0; i < _kots.length; i++) {
      if (_kots[i].orderId == fromOrder.id) {
        final k = _kots[i];
        _kots[i] = KOTTicket(
          id: k.id,
          orderId: updatedTarget.id,
          tableNumber: toTable,
          destination: k.destination,
          items: k.items,
          status: k.status,
          createdAt: k.createdAt,
        );
        updatedKots.add(_kots[i]);
      }
    }

    // Update active table & notify synchronously so CartSection refreshes at once
    setTable(toTable);

    await offlineSync.saveOrder(updatedTarget);
    await historyApi.upsertOrder(updatedTarget);
    await ApiService().upsertPosOrder(updatedTarget.toMap());
    if (toIdx >= 0) {
      await offlineSync.deleteOrder(fromOrder.id);
      await historyApi.deleteOrder(fromOrder.id);
      await ApiService().deletePosOrder(fromOrder.id);
    }
    for (final k in updatedKots) {
      await offlineSync.saveKOT(k);
      await historyApi.upsertKOT(k);
    }
    _auditPosEvent(
      'POS_TABLE_TRANSFER',
      '$fromTable -> $toTable',
      toIdx >= 0
          ? 'Merged active order from $fromTable into $toTable (${updatedTarget.id}).'
          : 'Shifted active order ${updatedTarget.id} from $fromTable to $toTable.',
      category: 'POS',
    );
  }

  bool get _hasPosAdminAuthority {
    if (currentUser != null && currentUser!.role.canManageSettings) {
      return true;
    }
    final pmsAuth = hotel_auth.AuthService();
    return pmsAuth.isAuthenticated &&
        (pmsAuth.currentUser.role == hotel_auth.UserRole.superAdmin ||
            pmsAuth.currentUser.role == hotel_auth.UserRole.managerAdmin);
  }

  /// Marks a bill as cancelled while preserving it permanently in history (never deleted).
  Future<BillOrder?> cancelBill(
    String orderId, {
    String reason = '',
  }) async {
    if (!storeProfile.refundsEnabled) {
      addNotification(
        'Refunds & Cancellations OFF',
        'Admin has disabled bill cancellations in Feature Controls.',
        'alert',
      );
      return null;
    }
    if (currentUser == null || !currentUser!.role.canSettleBills) {
      _auditPosEvent(
        'SECURITY_UNAUTHORIZED_ATTEMPT',
        'Cancel Bill • $orderId',
        'Blocked unauthorized bill cancellation attempt by ${currentUser?.role.label ?? 'Unauthenticated'}.',
        category: 'SECURITY',
      );
      return null;
    }
    final idx = _orders.indexWhere((o) => o.id == orderId);
    if (idx < 0) return null;
    final existing = _orders[idx];
    if (existing.isCancelled) return existing;

    final now = DateTime.now();
    final actor = currentUser?.name ?? 'Staff';
    final cancelled = BillOrder(
      id: existing.id,
      section: existing.section,
      venueId: existing.venueId,
      venueName: existing.venueName,
      tableNumber: existing.tableNumber,
      roomNumber: existing.roomNumber,
      items: existing.items,
      subtotal: existing.subtotal,
      discount: existing.discount,
      couponCode: existing.couponCode,
      cgst: existing.cgst,
      sgst: existing.sgst,
      liquorTax: existing.liquorTax,
      roundOff: existing.roundOff,
      serviceCharge: existing.serviceCharge,
      total: existing.total,
      paymentMethod: existing.paymentMethod,
      splitSummary: existing.splitSummary,
      paymentSplits: existing.paymentSplits,
      cashTendered: existing.cashTendered,
      changeDue: existing.changeDue,
      discountReason: existing.discountReason,
      cashierName: existing.cashierName,
      guestName: existing.guestName,
      guestPhone: existing.guestPhone,
      status: 'cancelled',
      cancelledBy: actor,
      cancelReason: reason.trim().isEmpty ? 'Cancelled by $actor' : reason.trim(),
      cancelledAt: now,
      refundedAmount: existing.refundedAmount,
      refundHistory: existing.refundHistory,
      reprintCount: existing.reprintCount,
      createdAt: existing.createdAt,
      syncedToFirebase: firebase.isConnected,
    );

    _orders[idx] = cancelled;

    // Pre-subtract quantities already restored by individually cancelled active/add KOTs on non-open bills
    // (For open bills, cancelling a KOT already removed/decremented those items from existing.items.)
    final Map<String, int> alreadyRestoredByName = {};
    if (!existing.isOpen) {
      for (final k in _kots.where((k) =>
          k.orderId == existing.id &&
          k.status == KOTStatus.cancelled &&
          k.ticketType != 'CANCEL')) {
        for (final ki in k.items) {
          final key = ki.name.trim().toLowerCase();
          alreadyRestoredByName[key] =
              (alreadyRestoredByName[key] ?? 0) + ki.quantity;
        }
      }
    }

    // Restore stock cleanly for every remaining unrestored item on the cancelled bill
    bool stockChanged = false;
    for (final item in existing.items) {
      final prodId = item['productId']?.toString();
      final prodName = (item['name']?.toString() ?? '').toLowerCase();
      final opt = (item['selectedOption']?.toString() ?? '').trim();
      final itemDisplayKey = opt.isNotEmpty
          ? '${(item['name']?.toString() ?? '').trim()} ($opt)'.toLowerCase()
          : prodName.trim();
      int qty = (item['quantity'] as num?)?.toInt() ?? 1;
      for (final candidateKey in <String>{itemDisplayKey, prodName.trim()}) {
        final already = alreadyRestoredByName[candidateKey] ?? 0;
        if (already > 0 && qty > 0) {
          final used = qty < already ? qty : already;
          qty -= used;
          alreadyRestoredByName[candidateKey] = already - used;
        }
      }
      if (qty <= 0) continue;

      final pIdx = _findProductIndexByLine(
        productId: prodId,
        itemName: item['name']?.toString() ?? '',
      );
      if (pIdx >= 0) {
        final p = _products[pIdx];
        final ded = _resolveDeductionPerUnit(
          p,
          item['name']?.toString() ?? '',
          lineDeduction: (item['deductionPerUnit'] as num?)?.toInt(),
        );
        final restoredStock = p.stockLeft + (qty * ded);
        _products[pIdx] = p.copyWith(
          stockLeft: restoredStock < 0 ? 0 : restoredStock,
          totalSoldUnits: (p.totalSoldUnits - qty).clamp(0, 999999),
        );
        _applyBomStockDelta(_products, p, qty);
        stockChanged = true;
      }
    }
    if (stockChanged) {
      await offlineSync.saveProducts(_products);
    }

    // Cancel any open/preparing KOTs associated with this bill without deleting them
    for (var i = 0; i < _kots.length; i++) {
      final k = _kots[i];
      if (k.orderId == orderId &&
          k.status != KOTStatus.served &&
          k.status != KOTStatus.cancelled) {
        k.status = KOTStatus.cancelled;
        await offlineSync.saveKOT(k);
        await historyApi.upsertKOT(k);
      }
    }

    // Reverse any linked Hotel Room Folio charge if this bill was posted to a room
    if (existing.paymentMethod == 'Room Charge' || existing.roomNumber.trim().isNotEmpty) {
      await ApiService().removePosChargeFromRoom(
        roomNumber: existing.roomNumber,
        orderId: existing.id,
      );
    }

    await offlineSync.saveOrder(cancelled);
    await historyApi.upsertOrder(cancelled);
    await ApiService().upsertPosOrder(cancelled.toMap());
    if (firebase.isConnected) {
      try {
        await firebase.syncCheckout(
          order: cancelled,
          kots: const [],
          updatedProducts: const [],
        );
      } catch (_) {}
    }

    addNotification(
      'Bill Cancelled: ${existing.id}',
      '${existing.tableNumber} • ₹${existing.total.toStringAsFixed(0)} cancelled by $actor (${cancelled.cancelReason}).',
      'kot',
    );
    _auditPosEvent(
      'POS_BILL_CANCELLED',
      'Bill ${existing.id} (${existing.tableNumber})',
      'Cancelled ₹${existing.total.toStringAsFixed(2)} bill. Reason: ${cancelled.cancelReason}. Stock restored.',
      category: 'SECURITY',
    );
    notifyListeners();
    onSnapshotCommit?.call();
    return cancelled;
  }

  Future<void> incrementReprintCount(String orderId) async {
    final idx = _orders.indexWhere((o) => o.id == orderId);
    if (idx < 0) return;
    final o = _orders[idx];
    final updated = BillOrder.fromMap({
      ...o.toMap(),
      'reprintCount': o.reprintCount + 1,
    });
    _orders[idx] = updated;
    await offlineSync.saveOrder(updated);
    await historyApi.upsertOrder(updated);
    await ApiService().upsertPosOrder(updated.toMap());
    notifyListeners();
  }

  Future<BillOrder?> correctPaymentMethod({
    required String orderId,
    required String newPaymentMethod,
    String splitSummary = 'Full Bill',
    Map<String, double> paymentSplits = const {},
    double cashTendered = 0.0,
    double changeDue = 0.0,
    String reason = '',
  }) async {
    final idx = _orders.indexWhere((o) => o.id == orderId);
    if (idx < 0) return null;
    final o = _orders[idx];
    if (o.isCancelled || o.isOpen) return null;

    final actor = currentUser?.name ?? 'Staff';
    final updated = BillOrder.fromMap({
      ...o.toMap(),
      'paymentMethod': newPaymentMethod,
      'splitSummary': splitSummary,
      'paymentSplits': newPaymentMethod == 'Split' ? paymentSplits : const {},
      'cashTendered': newPaymentMethod == 'Cash' ? cashTendered : 0.0,
      'changeDue': newPaymentMethod == 'Cash' ? changeDue : 0.0,
    });
    _orders[idx] = updated;
    await offlineSync.saveOrder(updated);
    await historyApi.upsertOrder(updated);
    await ApiService().upsertPosOrder(updated.toMap());

    if (o.paymentMethod == 'Room Charge' &&
        newPaymentMethod != 'Room Charge' &&
        updated.roomNumber.trim().isNotEmpty) {
      await ApiService().removePosChargeFromRoom(
        roomNumber: updated.roomNumber,
        orderId: updated.id,
      );
    } else if (newPaymentMethod == 'Room Charge' &&
        updated.roomNumber.trim().isNotEmpty) {
      await ApiService().postPosChargeToRoom(
        roomNumber: updated.roomNumber,
        orderId: updated.id,
        section: updated.section,
        amount: (updated.total - updated.refundedAmount).clamp(0.0, updated.total),
        summary: '${updated.items.fold<int>(0, (s, i) => s + ((i['quantity'] as num?)?.toInt() ?? 1))} item(s) • ${_formatTargetLabel(updated.tableNumber)}',
      );
    }

    addNotification(
      'Payment Updated: ${updated.id}',
      '${o.paymentMethod} -> $newPaymentMethod by $actor${reason.isNotEmpty ? ' ($reason)' : ''}',
      'kot',
    );
    _auditPosEvent(
      'POS_PAYMENT_CORRECTED',
      'Bill ${updated.id}',
      'Payment changed from ${o.paymentMethod} to $newPaymentMethod${reason.isNotEmpty ? ' ($reason)' : ''}.',
      category: 'FINANCIAL',
    );
    notifyListeners();
    return updated;
  }

  Future<BillOrder?> issueRefund({
    required String orderId,
    required double amount,
    required String reason,
  }) async {
    if (!storeProfile.refundsEnabled) {
      addNotification(
        'Refunds & Cancellations OFF',
        'Admin has disabled refunds in Feature Controls.',
        'alert',
      );
      return null;
    }
    if (currentUser == null || !currentUser!.role.canSettleBills) {
      _auditPosEvent(
        'SECURITY_UNAUTHORIZED_ATTEMPT',
        'Refund • $orderId',
        'Blocked unauthorized refund attempt by ${currentUser?.role.label ?? 'Unauthenticated'}.',
        category: 'SECURITY',
      );
      return null;
    }
    final idx = _orders.indexWhere((o) => o.id == orderId);
    if (idx < 0 || amount <= 0) return null;
    final o = _orders[idx];
    if (o.isCancelled || o.isOpen) return null;
    final remainingRefundable = (o.total - o.refundedAmount).clamp(0.0, o.total);
    if (amount > remainingRefundable + 0.01) return null;
    final refundAmt = _r2(amount.clamp(0.0, remainingRefundable));
    if (refundAmt <= 0) return null;

    final actor = currentUser?.name ?? 'Staff';
    final nextRefunded = _r2(o.refundedAmount + refundAmt);
    final entry = {
      'amount': refundAmt,
      'reason': reason.trim().isEmpty ? 'Partial Refund' : reason.trim(),
      'actor': actor,
      'at': DateTime.now().toIso8601String(),
    };
    final updated = BillOrder.fromMap({
      ...o.toMap(),
      'refundedAmount': nextRefunded,
      'refundHistory': [...o.refundHistory, entry],
    });
    _orders[idx] = updated;
    await offlineSync.saveOrder(updated);
    await historyApi.upsertOrder(updated);
    await ApiService().upsertPosOrder(updated.toMap());
    if (updated.paymentMethod == 'Room Charge' ||
        updated.roomNumber.trim().isNotEmpty) {
      final newNetAmount =
          _r2((updated.total - updated.refundedAmount).clamp(0.0, updated.total));
      await ApiService().adjustPosChargeOnRoom(
        roomNumber: updated.roomNumber,
        orderId: updated.id,
        newNetAmount: newNetAmount,
      );
    }

    addNotification(
      'Refund Issued: ${updated.id}',
      '₹${refundAmt.toStringAsFixed(0)} refunded by $actor (${entry['reason']}).',
      'kot',
    );
    _auditPosEvent(
      'POS_BILL_REFUNDED',
      'Bill ${updated.id} (${updated.tableNumber})',
      'Issued refund of ₹${refundAmt.toStringAsFixed(2)}. Reason: ${entry['reason']}.',
      category: 'FINANCIAL',
    );
    notifyListeners();
    onSnapshotCommit?.call();
    return updated;
  }

  Future<void> deleteBill(String orderId) async {
    if (currentUser == null ||
        (!currentUser!.role.canCancelOrders && !_hasPosAdminAuthority)) {
      _auditPosEvent(
        'SECURITY_UNAUTHORIZED_ATTEMPT',
        'Delete Bill • $orderId',
        'Blocked unauthorized bill deletion attempt by ${currentUser?.role.label ?? 'Unauthenticated'}.',
        category: 'SECURITY',
      );
      return;
    }
    final targetIdx = _orders.indexWhere((o) => o.id == orderId);
    final targetOrder = targetIdx >= 0 ? _orders[targetIdx] : null;
    _orders.removeWhere((o) => o.id == orderId);
    final orphanedKots = _kots.where((k) => k.orderId == orderId).toList();
    _kots.removeWhere((k) => k.orderId == orderId);
    notifyListeners();

    if (targetOrder != null &&
        (targetOrder.paymentMethod == 'Room Charge' ||
            targetOrder.roomNumber.trim().isNotEmpty)) {
      await ApiService().removePosChargeFromRoom(
        roomNumber: targetOrder.roomNumber,
        orderId: targetOrder.id,
      );
    }

    final delList = offlineSync.loadStringList('deleted_order_ids') ?? <String>[];
    if (!delList.contains(orderId)) {
      await offlineSync.saveStringList('deleted_order_ids', [...delList, orderId]);
    }
    await offlineSync.deleteOrder(orderId);
    await historyApi.deleteOrder(orderId);
    await ApiService().deletePosOrder(orderId);
    for (final k in orphanedKots) {
      await offlineSync.deleteKOT(k.id);
      await historyApi.deleteKOT(k.id);
    }
    if (firebase.isConnected) {
      await firebase.deleteOrder(orderId);
    }
  }

  Future<bool> removeOpenBillItem(String orderId, int itemIndex,
          {String reason = ''}) =>
      editOpenBillItemQuantity(
        orderId: orderId,
        itemIndex: itemIndex,
        newQuantity: 0,
        reason: reason,
      );

  /// Updates an open bill item quantity (or voids at 0), adjusts stock/BOM, and emits an ADD or CANCEL delta KOT/BOT slip.
  Future<bool> editOpenBillItemQuantity({
    required String orderId,
    required int itemIndex,
    required int newQuantity,
    String reason = '',
  }) async {
    final role = currentUser?.role;
    if (role == null || (!role.canCancelOrders && !role.canTakeOrders)) {
      return false;
    }
    final billIdx = _orders.indexWhere((o) => o.id == orderId);
    if (billIdx < 0) return false;
    final bill = _orders[billIdx];
    if (!bill.isOpen || itemIndex < 0 || itemIndex >= bill.items.length) {
      return false;
    }

    final updatedItems = List<Map<String, dynamic>>.from(bill.items);
    final line = Map<String, dynamic>.from(updatedItems[itemIndex]);
    final itemName = line['name']?.toString() ?? 'Item';
    final oldQty = (line['quantity'] as num?)?.toInt() ?? 1;
    final targetQty = newQuantity < 0 ? 0 : newQuantity;
    final deltaQty = targetQty - oldQty;
    if (deltaQty == 0) return true;

    int deductionPerUnit = (line['deductionPerUnit'] as num?)?.toInt() ?? 1;
    final prodId = line['productId']?.toString();
    final pIdx = _findProductIndexByLine(productId: prodId, itemName: itemName);
    if (pIdx >= 0) {
      final p = _products[pIdx];
      deductionPerUnit = _resolveDeductionPerUnit(
        p,
        itemName,
        lineDeduction: deductionPerUnit,
      );
      if (deltaQty > 0 && p.stockLeft < deltaQty * deductionPerUnit) {
        lastStockWarning = 'Insufficient stock for ${p.name}.';
        notifyListeners();
        return false;
      }
      _products[pIdx] = p.copyWith(
        stockLeft: (p.stockLeft - (deltaQty * deductionPerUnit)).clamp(0, 999999),
        totalSoldUnits: (p.totalSoldUnits + deltaQty).clamp(0, 999999),
      );
      _applyBomStockDelta(_products, p, -deltaQty);
      await offlineSync.saveProducts(_products);
    }

    if (targetQty == 0) {
      updatedItems.removeAt(itemIndex);
    } else {
      final updatedLine = <String, dynamic>{...line, 'quantity': targetQty};
      final linePrice = (updatedLine['price'] as num?)?.toDouble() ?? 0.0;
      if (pIdx >= 0) {
        final alcFrac = _productAlcoholFraction(_products[pIdx]);
        if (alcFrac > 0) {
          updatedLine['alcoholAmount'] = _r2(linePrice * targetQty * alcFrac);
        } else {
          updatedLine.remove('alcoholAmount');
        }
      } else if (_isAlcoholItemMap(updatedLine)) {
        updatedLine['alcoholAmount'] = _r2(linePrice * targetQty);
      }
      updatedItems[itemIndex] = updatedLine;
    }

    // Generate ADD or CANCEL delta KOT/BOT slip so kitchen/bar sees exact delta
    final isBarItem = (line['type']?.toString() ?? 'bar') == 'bar';
    final dest = isBarItem ? 'BAR' : 'KITCHEN';
    final absDelta = deltaQty.abs();
    final cleanReason = reason.trim().isEmpty ? 'Modified at Counter' : reason.trim();
    final deltaKot = KOTTicket(
      id: 'KOT-${isBarItem ? 'B' : 'K'}-${_uuid.v4().substring(0, 4).toUpperCase()}',
      orderId: bill.id,
      tableNumber: bill.tableNumber,
      destination: dest,
      ticketType: deltaQty > 0 ? 'ADD' : 'CANCEL',
      items: [
        KOTItem(
          name: deltaQty > 0
              ? itemName
              : '$itemName [CANCELLED -$absDelta]',
          quantity: absDelta,
          unitNote: deltaQty > 0 ? '+${absDelta}x ADD' : cleanReason,
        ),
      ],
      createdAt: DateTime.now(),
    );
    _kots.insert(0, deltaKot);
    await offlineSync.saveKOT(deltaKot);
    await historyApi.upsertKOT(deltaKot);
    dl.playKdsChime();

    if (updatedItems.isEmpty) {
      final now = DateTime.now();
      final actor = currentUser?.name ?? 'Staff';
      final voidedBill = BillOrder(
        id: bill.id,
        section: bill.section,
        venueId: bill.venueId,
        venueName: bill.venueName,
        tableNumber: bill.tableNumber,
        roomNumber: bill.roomNumber,
        items: bill.items,
        subtotal: bill.subtotal,
        discount: bill.discount,
        couponDiscount: bill.couponDiscount,
        adHocDiscount: bill.adHocDiscount,
        couponCode: bill.couponCode,
        cgst: bill.cgst,
        sgst: bill.sgst,
        liquorTax: bill.liquorTax,
        roundOff: bill.roundOff,
        serviceCharge: bill.serviceCharge,
        total: bill.total,
        paymentMethod: bill.paymentMethod,
        splitSummary: bill.splitSummary,
        paymentSplits: bill.paymentSplits,
        cashTendered: bill.cashTendered,
        changeDue: bill.changeDue,
        discountReason: bill.discountReason,
        cashierName: bill.cashierName,
        guestName: bill.guestName,
        guestPhone: bill.guestPhone,
        status: 'cancelled',
        cancelledBy: actor,
        cancelReason: 'All items voided: $cleanReason',
        cancelledAt: now,
        refundedAmount: bill.refundedAmount,
        refundHistory: bill.refundHistory,
        reprintCount: bill.reprintCount,
        createdAt: bill.createdAt,
        syncedToFirebase: firebase.isConnected,
      );
      _orders[billIdx] = voidedBill;
      for (final kot in _kots.where((k) =>
          k.orderId == bill.id &&
          k.status != KOTStatus.served &&
          k.status != KOTStatus.cancelled)) {
        kot.status = KOTStatus.cancelled;
        await offlineSync.saveKOT(kot);
        await historyApi.upsertKOT(kot);
      }
      await offlineSync.saveOrder(voidedBill);
      await historyApi.upsertOrder(voidedBill);
      await ApiService().upsertPosOrder(voidedBill.toMap());
    } else {
      final updatedBill = _recomputeBillOrder(bill, updatedItems);
      _orders[billIdx] = updatedBill;
      await offlineSync.saveOrder(updatedBill);
      await historyApi.upsertOrder(updatedBill);
      await ApiService().upsertPosOrder(updatedBill.toMap());
    }

    addNotification(
      deltaQty > 0
          ? 'Delta ADD Slip: $itemName'
          : 'Item Void/Reduced: $itemName',
      '${deltaQty > 0 ? '+$deltaQty' : '$deltaQty'} on ${bill.tableNumber} (${bill.id}) by ${currentUser?.name ?? 'Staff'}. $cleanReason',
      'kot',
    );
    if (deltaQty < 0) {
      _auditPosEvent(
        'POS_ITEM_VOIDED',
        'Bill ${bill.id} (${bill.tableNumber})',
        'Voided/reduced $absDelta x $itemName ($cleanReason). Stock restored.',
        category: 'SECURITY',
      );
    }
    await _syncLowStockAlerts();
    notifyListeners();
    return true;
  }

  BillOrder _recomputeBillOrder(
      BillOrder bill, List<Map<String, dynamic>> items) {
    final double newSub = _r2(items.fold(
      0.0,
      (sum, i) =>
          sum +
          (((i['price'] as num?)?.toDouble() ?? 0.0) *
              ((i['quantity'] as num?)?.toInt() ?? 1)),
    ));
    final double newAlcSub = _r2(items
        .fold(0.0, (sum, i) => sum + _mapAlcoholAmount(i)));
    final double newFoodSub = (newSub - newAlcSub).clamp(0.0, newSub);

    // Re-evaluate coupon eligibility & food-only cap dynamically
    double newCouponDisc = 0.0;
    double foodOnlyDisc = 0.0;
    String nextCouponCode = bill.couponCode;
    if (bill.couponCode.trim().isNotEmpty) {
      final promo = _coupons
          .where((c) => c.code.toUpperCase() == bill.couponCode.trim().toUpperCase())
          .firstOrNull;
      if (promo != null) {
        final double eligible = promo.excludeLiquor ? newFoodSub : newSub;
        if (eligible > 0 && newSub >= promo.minOrder) {
          newCouponDisc = _r2(promo.calculateDiscount(eligible).clamp(0.0, eligible));
          if (promo.excludeLiquor) {
            foodOnlyDisc = newCouponDisc;
          }
        } else {
          newCouponDisc = 0.0;
          nextCouponCode = '';
        }
      } else {
        newCouponDisc = bill.couponDiscount.clamp(0.0, newSub);
      }
    }

    final remainingAfterCoupon = (newSub - newCouponDisc).clamp(0.0, newSub);
    final double rawAdHoc = bill.discountReason.startsWith('100% Comp')
        ? remainingAfterCoupon
        : (bill.adHocDiscount > 0
            ? bill.adHocDiscount
            : (bill.discount - bill.couponDiscount).clamp(0.0, double.infinity));
    final double newAdHocDisc = _r2(rawAdHoc.clamp(0.0, remainingAfterCoupon));
    final double newDisc = _r2((newCouponDisc + newAdHocDisc).clamp(0.0, newSub));
    final double newSvc = bill.serviceCharge > 0
        ? _r2((newSub - newDisc).clamp(0.0, double.infinity) * 0.05)
        : 0.0;
    final taxResult = _computeOrderTotals(
      subtotal: newSub,
      alcoholSubtotal: newAlcSub,
      discount: newDisc,
      serviceCharge: newSvc,
      foodOnlyDiscount: foodOnlyDisc,
    );
    return BillOrder(
      id: bill.id,
      section: bill.section,
      venueId: bill.venueId,
      venueName: bill.venueName,
      tableNumber: bill.tableNumber,
      roomNumber: bill.roomNumber,
      items: items,
      subtotal: newSub,
      discount: newDisc,
      couponDiscount: newCouponDisc,
      adHocDiscount: newAdHocDisc,
      couponCode: nextCouponCode,
      cgst: taxResult.cgst,
      sgst: taxResult.sgst,
      liquorTax: taxResult.liquorTax,
      roundOff: taxResult.roundOff,
      serviceCharge: newSvc,
      total: taxResult.total,
      paymentMethod: bill.paymentMethod,
      splitSummary: bill.splitSummary,
      paymentSplits: bill.paymentSplits,
      cashTendered: bill.cashTendered,
      changeDue: bill.changeDue,
      discountReason: bill.discountReason,
      cashierName: bill.cashierName,
      guestName: bill.guestName,
      guestPhone: bill.guestPhone,
      status: bill.status,
      cancelledBy: bill.cancelledBy,
      cancelReason: bill.cancelReason,
      cancelledAt: bill.cancelledAt,
      refundedAmount: bill.refundedAmount,
      refundHistory: bill.refundHistory,
      reprintCount: bill.reprintCount,
      createdAt: bill.createdAt,
      syncedToFirebase: firebase.isConnected,
    );
  }

  Future<bool> cancelKOTOrder(String kotId) async {
    if (!(currentUser?.role.canCancelOrders ?? false)) return false;
    final kotIdx = _kots.indexWhere((k) => k.id == kotId);
    if (kotIdx < 0) return false;
    final kot = _kots[kotIdx];
    if (kot.status == KOTStatus.cancelled) return false;

    // 1. Restore product stock & adjust matching open bill
    final billIdx = _orders.indexWhere((o) => o.id == kot.orderId);
    BillOrder? bill = billIdx >= 0 ? _orders[billIdx] : null;
    final remainingBillItems = bill != null
        ? List<Map<String, dynamic>>.from(bill.items)
        : <Map<String, dynamic>>[];

    bool productsChanged = false;
    final skipStockRestore = kot.ticketType == 'CANCEL';
    for (final kotItem in kot.items) {
      int qtyToRestore = kotItem.quantity;
      int deductionPerUnit = 1;
      String? matchedProdId;
      final kotItemLower = kotItem.name.trim().toLowerCase();

      if (bill != null && bill.isOpen && !skipStockRestore) {
        for (var i = remainingBillItems.length - 1; i >= 0; i--) {
          final m = remainingBillItems[i];
          final rawName = (m['name']?.toString() ?? '').trim();
          final opt = (m['selectedOption']?.toString() ?? '').trim();
          final displayLine = opt.isNotEmpty ? '$rawName ($opt)' : rawName;
          if (rawName.toLowerCase() == kotItemLower ||
              displayLine.toLowerCase() == kotItemLower) {
            matchedProdId = m['productId']?.toString();
            deductionPerUnit =
                (m['deductionPerUnit'] as num?)?.toInt() ?? deductionPerUnit;
            final lineQty = (m['quantity'] as num?)?.toInt() ?? 1;
            if (lineQty <= qtyToRestore) {
              remainingBillItems.removeAt(i);
            } else {
              final nextQty = lineQty - qtyToRestore;
              final updatedLine = <String, dynamic>{...m, 'quantity': nextQty};
              final linePrice =
                  (updatedLine['price'] as num?)?.toDouble() ?? 0.0;
              if (updatedLine['alcoholAmount'] != null && lineQty > 0) {
                final perUnitAlc =
                    ((updatedLine['alcoholAmount'] as num).toDouble()) /
                        lineQty;
                updatedLine['alcoholAmount'] = _r2(perUnitAlc * nextQty);
              } else if (_isAlcoholItemMap(updatedLine)) {
                updatedLine['alcoholAmount'] = _r2(linePrice * nextQty);
              }
              remainingBillItems[i] = updatedLine;
            }
            break;
          }
        }
      }

      if (skipStockRestore) continue;
      final pIdx = _findProductIndexByLine(
        productId: matchedProdId,
        itemName: kotItem.name,
      );
      if (pIdx >= 0) {
        final p = _products[pIdx];
        deductionPerUnit = _resolveDeductionPerUnit(
          p,
          kotItem.name,
          lineDeduction: deductionPerUnit,
        );
        final restoredAmount = qtyToRestore * deductionPerUnit;
        _products[pIdx] = p.copyWith(
          stockLeft: p.stockLeft + restoredAmount,
          totalSoldUnits:
              (p.totalSoldUnits - qtyToRestore).clamp(0, 999999),
        );
        _applyBomStockDelta(_products, p, qtyToRestore);
        productsChanged = true;
      }
    }

    if (productsChanged) {
      await offlineSync.saveProducts(_products);
    }

    if (bill != null && bill.isOpen) {
      if (remainingBillItems.isEmpty) {
        _orders.removeAt(billIdx);
        final delList = offlineSync.loadStringList('deleted_order_ids') ?? <String>[];
        if (!delList.contains(bill.id)) {
          await offlineSync.saveStringList('deleted_order_ids', [...delList, bill.id]);
        }
        await offlineSync.deleteOrder(bill.id);
        await historyApi.deleteOrder(bill.id);
        await ApiService().deletePosOrder(bill.id);
        if (firebase.isConnected) {
          await firebase.deleteOrder(bill.id);
        }
      } else {
        final updatedBill = _recomputeBillOrder(bill, remainingBillItems);
        _orders[billIdx] = updatedBill;
        await offlineSync.saveOrder(updatedBill);
        await historyApi.upsertOrder(updatedBill);
        await ApiService().upsertPosOrder(updatedBill.toMap());
      }
    }

    // 2. Keep a CANCELLED audit slip rather than deleting silently
    kot.status = KOTStatus.cancelled;
    await offlineSync.saveKOT(kot);
    await historyApi.upsertKOT(kot);
    if (firebase.isConnected) {
      try {
        await firebase.syncKOTStatus(kot.id, KOTStatus.cancelled);
      } catch (_) {}
    }

    addNotification(
      'Cancelled Slip: ${kot.id}',
      '${kot.tableNumber} (${kot.orderId}) cancelled by ${currentUser?.name ?? 'Staff'}. Stock restored & bill updated.',
      'kot',
    );
    notifyListeners();
    return true;
  }

  Future<void> deleteKOT(String kotId) async {
    await cancelKOTOrder(kotId);
  }

  Future<bool> advanceKOTStatus(String kotId) async {
    if (_advancingKotIds.contains(kotId)) return false;
    final idx = _kots.indexWhere((k) => k.id == kotId);
    if (idx < 0) return false;
    final next = _kots[idx].status.next;
    if (next == null) return false;
    _advancingKotIds.add(kotId);
    try {
      if (firebase.isConnected) {
        try {
          await firebase.syncKOTStatus(kotId, next);
        } catch (e) {
          lastSyncError = 'Failed to sync KOT status: $e';
          notifyListeners();
          return false;
        }
      }

      _kots[idx].status = next;
      if (next == KOTStatus.ready) {
        addNotification(
          'KOT Ready (${_kots[idx].destination})',
          '${_formatTargetLabel(_kots[idx].tableNumber)} ticket ${_kots[idx].id} is ready.',
          'kot',
        );
      }
      notifyListeners();

      await offlineSync.saveKOT(_kots[idx]);
      await historyApi.upsertKOT(_kots[idx]);
      return true;
    } finally {
      _advancingKotIds.remove(kotId);
    }
  }

  Future<void> toggleKOTItemReady(String kotId, int itemIndex) async {
    final idx = _kots.indexWhere((k) => k.id == kotId);
    if (idx < 0) return;
    final kot = _kots[idx];
    if (itemIndex < 0 || itemIndex >= kot.items.length) return;
    final items = List<KOTItem>.from(kot.items);
    items[itemIndex] = items[itemIndex].copyWith(isReady: !items[itemIndex].isReady);
    final updated = KOTTicket(
      id: kot.id,
      orderId: kot.orderId,
      tableNumber: kot.tableNumber,
      destination: kot.destination,
      items: items,
      status: items.every((i) => i.isReady) && kot.status != KOTStatus.served
          ? KOTStatus.ready
          : (kot.status == KOTStatus.pending ? KOTStatus.preparing : kot.status),
      ticketType: kot.ticketType,
      course: kot.course,
      isFired: kot.isFired,
      createdAt: kot.createdAt,
    );
    _kots[idx] = updated;
    await offlineSync.saveKOT(updated);
    await historyApi.upsertKOT(updated);
    notifyListeners();
  }

  Future<void> fireHeldKOT(String kotId) async {
    final idx = _kots.indexWhere((k) => k.id == kotId);
    if (idx < 0) return;
    final kot = _kots[idx];
    final updated = KOTTicket(
      id: kot.id,
      orderId: kot.orderId,
      tableNumber: kot.tableNumber,
      destination: kot.destination,
      items: kot.items,
      status: kot.status,
      ticketType: kot.ticketType,
      course: kot.course,
      isFired: true,
      createdAt: DateTime.now(),
    );
    _kots[idx] = updated;
    await offlineSync.saveKOT(updated);
    await historyApi.upsertKOT(updated);
    dl.playKdsChime();
    addNotification(
      'Course Fired (${kot.destination})',
      '${kot.tableNumber} • ${kot.id} fired to line.',
      'kot',
    );
    notifyListeners();
  }

  Future<bool> recallLastServedKOT({String? destination}) async {
    final destUpper = destination?.toUpperCase();
    final idx = _kots.indexWhere((k) =>
        k.status == KOTStatus.served &&
        (destUpper == null || k.destination.toUpperCase() == destUpper));
    if (idx < 0) return false;
    _kots[idx].status = KOTStatus.ready;
    await offlineSync.saveKOT(_kots[idx]);
    await historyApi.upsertKOT(_kots[idx]);
    notifyListeners();
    return true;
  }

  Future<void> _syncLowStockAlerts() async {
    final now = DateTime.now();
    bool added = false;
    for (final p in _products) {
      if (!p.isAvailable) continue;
      if (!p.isLowStock && !p.isImminentLowStock) continue;
      final expectedPrefix = p.isOutOfStock
          ? 'OUT OF STOCK:'
          : (p.isLowStock ? 'Low Stock Alert:' : 'Imminent Low Stock:');
      final existingIdx = _notifications.indexWhere(
        (n) => n.type == 'low_stock' && n.title.endsWith(': ${p.name}'),
      );
      if (existingIdx < 0) {
        final alert = AppNotification(
          id: _uuid.v4(),
          title: '$expectedPrefix ${p.name}',
          body: p.isOutOfStock
              ? '0 ${p.unit} remaining! Restock immediately.'
              : 'Remaining: ${p.stockLeft} ${p.unit} (${p.bottlePegSummary}). Threshold: ${p.effectiveReorderThreshold} ${p.unit}.',
          type: 'low_stock',
          createdAt: now,
        );
        _notifications.insert(0, alert);
        await offlineSync.saveNotification(alert);
        added = true;
      } else if (!_notifications[existingIdx].title.startsWith(expectedPrefix) &&
          (p.isOutOfStock || p.isLowStock)) {
        final upgraded = AppNotification(
          id: _uuid.v4(),
          title: '$expectedPrefix ${p.name}',
          body: p.isOutOfStock
              ? '0 ${p.unit} remaining! Restock immediately.'
              : 'Remaining: ${p.stockLeft} ${p.unit} (${p.bottlePegSummary}). Threshold: ${p.effectiveReorderThreshold} ${p.unit}.',
          type: 'low_stock',
          createdAt: now,
        );
        _notifications.insert(0, upgraded);
        await offlineSync.saveNotification(upgraded);
        added = true;
      }
    }
    for (final rm in lowRawMaterials) {
      final alreadyAlerted = _notifications.any(
        (n) => n.type == 'low_stock' && n.title.endsWith(': ${rm.name}'),
      );
      if (!alreadyAlerted) {
        final alert = AppNotification(
          id: _uuid.v4(),
          title: 'Low Raw Material: ${rm.name}',
          body:
              'Remaining: ${rm.currentStock.toStringAsFixed(1)} ${rm.unit} (Min: ${rm.reorderThreshold.toStringAsFixed(1)} ${rm.unit}).',
          type: 'low_stock',
          createdAt: now,
        );
        _notifications.insert(0, alert);
        await offlineSync.saveNotification(alert);
        added = true;
      }
    }
    if (added) notifyListeners();
  }

  Future<int> applyAiStockUpdates(
    List<AiStockLineUpdate> updates, {
    String invoiceNo = '',
    String reason = 'AI Stock Scan',
  }) async {
    int count = 0;
    final cleanInv = invoiceNo.trim();
    final cleanReason = reason.trim().isEmpty ? 'AI Stock Scan' : reason.trim();
    for (final u in updates) {
      if (u.targetType == 'product') {
        final existing = _products.where((p) => p.id == u.targetId).firstOrNull;
        if (existing == null || u.productQty <= 0) continue;
        final int delta =
            u.isSetExact ? (u.productQty - existing.stockLeft) : u.productQty;
        if (delta == 0) continue;
        final ok = await adjustProductStock(
          productId: existing.id,
          delta: delta,
          movementType: u.isSetExact ? 'ADJUST' : 'PURCHASE',
          reason: '$cleanReason (${u.detectedLabel})',
          invoiceNo: cleanInv,
        );
        if (ok) count++;
      } else {
        final idx = _rawMaterials.indexWhere((r) => r.id == u.targetId);
        if (idx < 0 || u.rawQty <= 0) continue;
        final rm = _rawMaterials[idx];
        final nextQty = u.isSetExact
            ? u.rawQty
            : (rm.currentStock + u.rawQty).clamp(0.0, 999999.0);
        _rawMaterials[idx] = RawMaterial(
          id: rm.id,
          name: rm.name,
          unit: rm.unit,
          currentStock: nextQty,
          reorderThreshold: rm.reorderThreshold,
          avgUnitCost: rm.avgUnitCost,
        );
        await offlineSync.saveRawMaterials(_rawMaterials);
        count++;
      }
    }
    if (count > 0) {
      _auditPosEvent(
        'POS_AI_STOCK_SCAN',
        cleanInv.isNotEmpty ? 'AI Scan ($cleanInv)' : 'AI Stock Scan',
        'Updated $count stock item(s) via AI scanner.',
        category: 'INVENTORY',
      );
      await _syncLowStockAlerts();
      notifyListeners();
    }
    return count;
  }

  Future<bool> restockProduct(String productId, int amount,
          {String invoiceNo = '', String reason = 'Stock Purchase'}) =>
      adjustProductStock(
        productId: productId,
        delta: amount,
        movementType: 'PURCHASE',
        reason: reason,
        invoiceNo: invoiceNo,
      );

  Future<bool> adjustProductStock({
    required String productId,
    required int delta,
    required String movementType, // PURCHASE, ADJUST, WASTAGE, SPILLAGE, BREAKAGE, COMP_POUR
    String reason = '',
    String invoiceNo = '',
    int? newReorderThreshold,
  }) async {
    final idx = _products.indexWhere((p) => p.id == productId);
    if (idx < 0) return false;
    if (delta == 0 && newReorderThreshold == null) return false;

    final current = _products[idx];
    final nextStock = (current.stockLeft + delta).clamp(0, 999999);
    final updated = current.copyWith(
      stockLeft: nextStock,
      maxStock: nextStock > current.maxStock ? nextStock : current.maxStock,
      reorderThreshold: newReorderThreshold ?? current.reorderThreshold,
    );

    if (firebase.isConnected) {
      try {
        await firebase.syncRestock(updated);
      } catch (e) {
        lastSyncError = 'Failed to sync stock update immediately: $e';
        notifyListeners();
        return false;
      }
    }

    _products[idx] = updated;
    await offlineSync.saveProducts(_products);

    if (delta != 0) {
      final movement = StockMovement(
        id: 'MOV-${_uuid.v4().substring(0, 6).toUpperCase()}',
        productId: updated.id,
        productName: updated.name,
        movementType: movementType,
        deltaAmount: delta,
        unit: updated.unit,
        reason: reason,
        invoiceNo: invoiceNo,
        actor: currentUser?.name ?? 'Staff',
        createdAt: DateTime.now(),
      );
      _stockMovements.insert(0, movement);
      await offlineSync.saveStockMovement(movement);

      if (movementType != 'PURCHASE') {
        addNotification(
          '$movementType Logged: ${updated.name}',
          '${delta > 0 ? '+' : ''}$delta ${updated.unit} • ${reason.isEmpty ? movementType : reason} (by ${currentUser?.name ?? 'Staff'})',
          'low_stock',
        );
      }
      _auditPosEvent(
        'POS_STOCK_MOVEMENT',
        '${updated.name} ($movementType)',
        '${delta > 0 ? '+' : ''}$delta ${updated.unit} • ${reason.isEmpty ? movementType : reason}${invoiceNo.isNotEmpty ? ' • Inv $invoiceNo' : ''}.',
        category: 'INVENTORY',
      );
    }

    await _syncLowStockAlerts();
    notifyListeners();
    return true;
  }

  Future<void> applyAllAISuggestedReorders() async {
    final suggestions = aiReorderSuggestions;
    for (final s in suggestions) {
      await restockProduct(s.product.id, s.suggestedReorderAmount);
    }
    addNotification(
      'AI Auto-Reorder Applied',
      'Restocked ${suggestions.length} items based on burn-rate predictions.',
      'ai_reorder',
    );
  }

  Future<void> refreshCloudSync() async {
    if (isSyncing) return;
    isSyncing = true;
    lastSyncError = null;
    notifyListeners();

    if (firebase.isConnected) {
      await firebase.seedProductsIfEmpty(_products);
    }

    isSyncing = false;
    notifyListeners();
  }

  void addNotification(String title, String body, String type) {
    final notif = AppNotification(
      id: _uuid.v4(),
      title: title,
      body: body,
      type: type,
      createdAt: DateTime.now(),
    );
    _notifications.insert(0, notif);
    offlineSync.saveNotification(notif);
    notifyListeners();
  }

  void markAllNotificationsRead() {
    for (final n in _notifications) {
      n.isRead = true;
      offlineSync.saveNotification(n);
    }
    notifyListeners();
  }

  // ==================== MENU / TABLE / CATEGORY CRUD ====================
  Future<void> addProduct(Product product) async {
    _products.insert(0, product);
    await offlineSync.saveProducts(_products);
    notifyListeners();
    onSnapshotCommit?.call();
  }

  Future<void> updateProduct(Product product) async {
    final idx = _products.indexWhere((p) => p.id == product.id);
    if (idx >= 0) {
      _products[idx] = product;
      await offlineSync.saveProducts(_products);
      notifyListeners();
      onSnapshotCommit?.call();
    }
  }

  Future<void> deleteProduct(String productId) async {
    _products.removeWhere((p) => p.id == productId);
    await offlineSync.saveProducts(_products);
    notifyListeners();
    onSnapshotCommit?.call();
  }

  Future<void> toggleCategoryEnabled(
      String section, String category, bool enabled) async {
    if (!_hasPosAdminAuthority || category == 'All') return;
    final key = '$section:$category';
    final next = List<String>.from(storeProfile.disabledCategories);
    if (enabled) {
      next.remove(key);
    } else if (!next.contains(key)) {
      next.add(key);
    }
    await updateStoreProfile(storeProfile.copyWith(disabledCategories: next));
    _auditPosEvent(
      'POS_CATEGORY_TOGGLED',
      '$section • $category',
      'Category $category turned ${enabled ? 'ON' : 'OFF'} by ${currentUser?.name ?? 'Admin'}.',
      category: 'SECURITY',
    );
  }

  Future<void> setSectionDishesEnabled(String section, bool enabled) async {
    if (!_hasPosAdminAuthority) return;
    int changed = 0;
    for (int i = 0; i < _products.length; i++) {
      if (_products[i].section == section && _products[i].isAvailable != enabled) {
        _products[i] = _products[i].copyWith(isAvailable: enabled);
        changed++;
      }
    }
    if (changed > 0) {
      await offlineSync.saveProducts(_products);
      _auditPosEvent(
        'POS_MENU_BULK_TOGGLED',
        '${section.toUpperCase()} Dishes',
        'Turned $changed $section items ${enabled ? 'ON' : 'OFF'}.',
        category: 'SECURITY',
      );
      notifyListeners();
      onSnapshotCommit?.call();
    }
  }

  Future<void> addTable(String section, String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    if (section == 'bar') {
      if (!barTables.contains(clean)) {
        barTables.add(clean);
        await offlineSync.saveStringList('bar_tables', barTables);
      }
    } else {
      if (!restaurantTables.contains(clean)) {
        restaurantTables.add(clean);
        await offlineSync.saveStringList('restaurant_tables', restaurantTables);
      }
    }
    notifyListeners();
  }

  Future<void> removeTable(String section, String name) async {
    if (section == 'bar' && barTables.length > 1) {
      barTables.remove(name);
      if (_activeTable == name) _activeTable = barTables.first;
      await offlineSync.saveStringList('bar_tables', barTables);
    } else if (section == 'restaurant' && restaurantTables.length > 1) {
      restaurantTables.remove(name);
      if (_activeTable == name) _activeTable = restaurantTables.first;
      await offlineSync.saveStringList('restaurant_tables', restaurantTables);
    }
    notifyListeners();
  }

  Future<void> addCategory(String section, String category) async {
    final clean = category.trim();
    if (clean.isEmpty) return;
    if (section == 'bar') {
      if (!barCategories.contains(clean)) {
        barCategories.add(clean);
        await offlineSync.saveStringList('bar_categories', barCategories);
      }
    } else {
      if (!restaurantCategories.contains(clean)) {
        restaurantCategories.add(clean);
        await offlineSync.saveStringList(
            'restaurant_categories', restaurantCategories);
      }
    }
    notifyListeners();
  }

  // ==================== CRM, COUPONS & RESERVATIONS ====================
  Future<void> _recordGuestVisit(CustomerProfile guest, double spend) async {
    final idx = _customers.indexWhere((c) => c.id == guest.id);
    if (idx >= 0) {
      _customers[idx].visits += 1;
      _customers[idx].totalSpend += spend;
      _customers[idx].loyaltyPoints += (spend / 100).floor();
      await offlineSync.saveCustomers(_customers);
    }
  }

  Future<CustomerProfile> addCustomer(String name, String phone) async {
    final existing = _customers.where((c) => c.phone == phone.trim());
    if (existing.isNotEmpty) return existing.first;
    final customer = CustomerProfile(
      id: _uuid.v4().substring(0, 6),
      name: name.trim(),
      phone: phone.trim(),
    );
    _customers.insert(0, customer);
    await offlineSync.saveCustomers(_customers);
    notifyListeners();
    return customer;
  }

  Future<void> updateCustomer(
    String id, {
    required String name,
    required String phone,
  }) async {
    final idx = _customers.indexWhere((c) => c.id == id);
    if (idx >= 0) {
      _customers[idx].name = name.trim();
      _customers[idx].phone = phone.trim();
      await offlineSync.saveCustomers(_customers);
      notifyListeners();
    }
  }

  Future<void> deleteCustomer(String id) async {
    _customers.removeWhere((c) => c.id == id);
    if (selectedGuest?.id == id) {
      selectedGuest = null;
    }
    await offlineSync.saveCustomers(_customers);
    notifyListeners();
  }

  String? addCoupon(
    String code,
    String type,
    double value,
    double minOrder, {
    DateTime? expiresAt,
    int? maxUses,
    double? maxDiscountCap,
    bool excludeLiquor = false,
  }) {
    if (code.trim().isEmpty) return 'Enter a coupon code.';
    if (value <= 0) return 'Discount value must be greater than 0.';
    if (type == 'percent' && value > 100) {
      return 'Percentage discount cannot exceed 100%.';
    }
    _coupons.insert(
      0,
      PromoCoupon(
        id: _uuid.v4().substring(0, 6),
        code: code.trim().toUpperCase(),
        type: type,
        value: value,
        minOrder: minOrder,
        expiresAt: expiresAt,
        maxUses: maxUses != null && maxUses > 0 ? maxUses : null,
        maxDiscountCap:
            maxDiscountCap != null && maxDiscountCap > 0 ? maxDiscountCap : null,
        excludeLiquor: excludeLiquor,
      ),
    );
    offlineSync.saveCoupons(_coupons);
    notifyListeners();
    return null;
  }

  Future<void> toggleCoupon(String id) async {
    final idx = _coupons.indexWhere((c) => c.id == id);
    if (idx >= 0) {
      _coupons[idx].isActive = !_coupons[idx].isActive;
      await offlineSync.saveCoupons(_coupons);
      notifyListeners();
    }
  }

  Future<void> deleteCoupon(String id) async {
    _coupons.removeWhere((c) => c.id == id);
    await offlineSync.saveCoupons(_coupons);
    notifyListeners();
  }

  int? _parseTimeSlotMinutes(String slot) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})\s*(AM|PM)$', caseSensitive: false)
        .firstMatch(slot.trim());
    if (m == null) return null;
    int h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    final ap = m.group(3)!.toUpperCase();
    if (ap == 'PM' && h != 12) h += 12;
    if (ap == 'AM' && h == 12) h = 0;
    return h * 60 + min;
  }

  String _todayIsoDate() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  String _normalizedResDate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return _todayIsoDate();
  }

  String? findReservationConflict(TableReservation candidate) {
    final candDate = _normalizedResDate(candidate.reservationDate);
    final candStart = _parseTimeSlotMinutes(candidate.timeSlot);
    final candDur = candidate.durationMinutes > 0 ? candidate.durationMinutes : 90;
    for (final r in _reservations) {
      if (r.id == candidate.id) continue;
      if (r.status == 'Cancelled' || r.status == 'No-Show' || r.status == 'Completed') {
        continue;
      }
      if (r.tableNumber.trim().toLowerCase() != candidate.tableNumber.trim().toLowerCase()) {
        continue;
      }
      final existingDate = _normalizedResDate(r.reservationDate);
      if (existingDate != candDate) continue;
      final existStart = _parseTimeSlotMinutes(r.timeSlot);
      if (candStart == null || existStart == null) {
        if (r.timeSlot.trim().toLowerCase() == candidate.timeSlot.trim().toLowerCase()) {
          return '${r.tableNumber} is already booked on $candDate at ${r.timeSlot} by ${r.guestName}.';
        }
        continue;
      }
      final existEnd = existStart + (r.durationMinutes > 0 ? r.durationMinutes : 90);
      final candEnd = candStart + candDur;
      if (candStart < existEnd && existStart < candEnd) {
        return '${r.tableNumber} overlaps existing booking (${r.guestName}, ${r.timeSlot} for ${r.durationMinutes}m on $candDate).';
      }
    }
    return null;
  }

  Future<String?> addReservation(TableReservation res) async {
    final cap = tableCapacity(res.tableNumber);
    if (res.partySize <= 0) {
      return 'Party size must be at least 1 guest.';
    }
    if (res.partySize > cap) {
      return '${res.tableNumber} supports a maximum of $cap ${cap == 1 ? 'seat' : 'seats'} (requested ${res.partySize}). Choose a larger table or split booking.';
    }
    final conflict = findReservationConflict(res);
    if (conflict != null) return conflict;
    _reservations.insert(0, res);
    await offlineSync.saveReservations(_reservations);
    notifyListeners();
    return null;
  }

  Future<void> updateReservationStatus(String id, String status) async {
    final idx = _reservations.indexWhere((r) => r.id == id);
    if (idx >= 0) {
      _reservations[idx].status = status;
      await offlineSync.saveReservations(_reservations);
      notifyListeners();
    }
  }

  Future<void> deleteReservation(String id) async {
    _reservations.removeWhere((r) => r.id == id);
    await offlineSync.saveReservations(_reservations);
    notifyListeners();
  }

  // ==================== RAW MATERIALS, VENDORS & POs ====================
  Future<void> addOrUpdateRawMaterial(RawMaterial mat) async {
    final idx = _rawMaterials.indexWhere((m) => m.id == mat.id);
    if (idx >= 0) {
      _rawMaterials[idx] = mat;
    } else {
      _rawMaterials.insert(0, mat);
    }
    await offlineSync.saveRawMaterials(_rawMaterials);
    notifyListeners();
  }

  Future<void> deleteRawMaterial(String id) async {
    _rawMaterials.removeWhere((m) => m.id == id);
    await offlineSync.saveRawMaterials(_rawMaterials);
    notifyListeners();
  }

  Future<void> addVendor(Vendor vendor) async {
    _vendors.insert(0, vendor);
    await offlineSync.saveVendors(_vendors);
    notifyListeners();
  }

  Future<void> deleteVendor(String id) async {
    _vendors.removeWhere((v) => v.id == id);
    await offlineSync.saveVendors(_vendors);
    notifyListeners();
  }

  Future<void> createPurchaseOrder(PurchaseOrder po) async {
    _purchaseOrders.insert(0, po);
    await offlineSync.savePurchaseOrders(_purchaseOrders);
    notifyListeners();
  }

  Future<void> markPurchaseOrderReceived(String poId) async {
    final idx = _purchaseOrders.indexWhere((p) => p.id == poId);
    if (idx < 0) return;
    final po = _purchaseOrders[idx];
    if (po.status == 'Received') return;
    po.status = 'Received';

    final actor = currentUser?.name ?? 'Manager';
    final List<Product> nextProducts = List<Product>.from(_products);
    final List<Product> touched = [];
    for (final li in po.lineItems) {
      final pid = li['productId']?.toString() ?? '';
      final qty = (li['qty'] as num?)?.toInt() ?? 0;
      if (pid.isEmpty || qty <= 0) continue;
      final pIdx = nextProducts.indexWhere((p) => p.id == pid);
      if (pIdx < 0) continue;
      final p = nextProducts[pIdx];
      final updated = p.copyWith(stockLeft: p.stockLeft + qty);
      nextProducts[pIdx] = updated;
      touched.add(updated);
      final mov = StockMovement(
        id: 'MOV-${_uuid.v4().substring(0, 6).toUpperCase()}',
        productId: p.id,
        productName: p.name,
        movementType: 'PURCHASE',
        deltaAmount: qty,
        unit: p.unit,
        reason: 'PO ${po.id} Received (${po.vendorName})',
        invoiceNo: po.id,
        actor: actor,
        createdAt: DateTime.now(),
      );
      _stockMovements.insert(0, mov);
      await offlineSync.saveStockMovement(mov);
    }

    if (touched.isNotEmpty) {
      _products = nextProducts;
      await offlineSync.saveProducts(_products);
      if (firebase.isConnected) {
        await firebase.seedProductsIfEmpty(_products);
      }
      await _syncLowStockAlerts();
    }

    _auditPosEvent(
      'POS_PO_RECEIVED',
      po.id,
      'Marked PO ${po.id} (${po.vendorName}) as Received (${touched.length} SKU updated).',
      category: 'INVENTORY',
    );
    await offlineSync.savePurchaseOrders(_purchaseOrders);
    notifyListeners();
  }

  // ==================== EXPENSES, STORE PROFILE & STAFF CRUD ====================
  Future<void> addExpense(DailyExpenseItem item) async {
    _expenses.insert(0, item);
    await offlineSync.saveExpenses(_expenses);
    notifyListeners();
  }

  Future<void> updateExpense(int index, DailyExpenseItem item) async {
    if (index >= 0 && index < _expenses.length) {
      _expenses[index] = item;
      await offlineSync.saveExpenses(_expenses);
      notifyListeners();
    }
  }

  Future<void> deleteExpense(int index) async {
    if (index >= 0 && index < _expenses.length) {
      _expenses.removeAt(index);
      await offlineSync.saveExpenses(_expenses);
      notifyListeners();
    }
  }

  Future<void> updateStoreProfile(StoreProfile profile) async {
    if (!_hasPosAdminAuthority) {
      _auditPosEvent(
        'SECURITY_UNAUTHORIZED_ATTEMPT',
        'Store Profile Settings',
        'Blocked unauthorized POS settings update.',
        category: 'SECURITY',
      );
      return;
    }
    storeProfile = profile;
    includeServiceCharge = profile.autoApplyServiceCharge;
    _enforceModuleConstraints();
    _repriceCartForHappyHour();
    await offlineSync.saveStoreProfile(profile);
    await ApiService().savePosStoreProfile(profile.toMap());
    notifyListeners();
    onSnapshotCommit?.call();
  }

  Future<void> addStaff(AppUser user) async {
    if (!_hasPosAdminAuthority) return;
    final sec = SecurityService();
    final secured = sec.isHashed(user.pin)
        ? user
        : AppUser(
            id: user.id,
            name: user.name,
            email: user.email,
            role: user.role,
            pin: sec.hashSecret(user.pin),
          );
    staffAccounts.add(secured);
    await offlineSync.saveStaff(staffAccounts);
    _auditPosEvent(
      'POS_STAFF_UPDATED',
      'POS Staff • ${user.name}',
      'Added POS staff ${user.name} (${user.role.label}).',
      category: 'SECURITY',
    );
    notifyListeners();
  }

  Future<void> updateStaff(AppUser user) async {
    if (!_hasPosAdminAuthority) return;
    final idx = staffAccounts.indexWhere((u) => u.id == user.id);
    if (idx >= 0) {
      final sec = SecurityService();
      final secured = sec.isHashed(user.pin)
          ? user
          : AppUser(
              id: user.id,
              name: user.name,
              email: user.email,
              role: user.role,
              pin: sec.hashSecret(user.pin),
            );
      final prevPin = staffAccounts[idx].pin;
      staffAccounts[idx] = secured;
      if (secured.pin != prevPin) {
        _rotatedPasswordIds.add(secured.id);
        await offlineSync.saveStringList(
            'pos_rotated_pw_ids', _rotatedPasswordIds.toList());
      }
      await offlineSync.saveStaff(staffAccounts);
      _auditPosEvent(
        'POS_STAFF_UPDATED',
        'POS Staff • ${user.name}',
        'Updated POS staff ${user.name} (${user.role.label}) / rotated password.',
        category: 'SECURITY',
      );
      notifyListeners();
    }
  }

  Future<void> deleteStaff(String id) async {
    if (!_hasPosAdminAuthority) return;
    if (staffAccounts.length <= 1) return;
    final existing = staffAccounts.where((u) => u.id == id).toList();
    staffAccounts.removeWhere((u) => u.id == id);
    await offlineSync.saveStaff(staffAccounts);
    if (existing.isNotEmpty) {
      _auditPosEvent(
        'POS_STAFF_UPDATED',
        'POS Staff • ${existing.first.name}',
        'Removed POS staff ${existing.first.name}.',
        category: 'SECURITY',
      );
    }
    notifyListeners();
  }

  // ==================== SHIFT & CASH DRAWER (Z-REPORT) ====================
  ({double cash, double upi, double card, double room}) computeLiveShiftTotals(
      ShiftRecord shift,
      {String sectionFilter = 'all'}) {
    final endTime = shift.closedAt ?? DateTime.now();
    double cash = 0.0;
    double upi = 0.0;
    double card = 0.0;
    double room = 0.0;

    for (final o in _orders) {
      if (!o.isPaid) continue;
      if ((o.total - o.refundedAmount) <= 0.01) continue;
      if (o.createdAt.isBefore(shift.openedAt) || o.createdAt.isAfter(endTime)) {
        continue;
      }
      final double netFull = (o.total - o.refundedAmount).clamp(0.0, o.total);
      double secScale = 1.0;
      if (sectionFilter != 'all') {
        final hasBar = o.items.any((i) => isBarOrderItem(i, o.section));
        final hasRest = o.items.any((i) => !isBarOrderItem(i, o.section));
        final matches = sectionFilter == 'bar'
            ? (hasBar || (o.items.isEmpty && o.section == 'bar'))
            : (hasRest || (o.items.isEmpty && o.section == 'restaurant'));
        if (!matches) continue;
        final split = computeSectionBreakdown(o);
        final secTarget = sectionFilter == 'bar' ? split.barTotal : split.kitchenTotal;
        if (secTarget <= 0.005) continue;
        secScale = netFull > 0 ? (secTarget / netFull) : 1.0;
      }
      final netRatio = o.total > 0 ? (netFull / o.total) : 1.0;
      final payRatio = netRatio * secScale;
      if (o.paymentSplits.isNotEmpty) {
        cash += (o.paymentSplits['Cash'] ?? 0.0) * payRatio;
        upi += (o.paymentSplits['UPI'] ?? 0.0) * payRatio;
        card += (o.paymentSplits['Card'] ?? 0.0) * payRatio;
        room += (o.paymentSplits['Room Charge'] ?? 0.0) * payRatio;
      } else if (o.paymentMethod.contains('Cash')) {
        cash += o.total * payRatio;
      } else if (o.paymentMethod.contains('UPI')) {
        upi += o.total * payRatio;
      } else if (o.paymentMethod.contains('Card')) {
        card += o.total * payRatio;
      } else if (o.paymentMethod == 'Room Charge') {
        room += o.total * payRatio;
      }
    }
    return (
      cash: _r2(cash),
      upi: _r2(upi),
      card: _r2(card),
      room: _r2(room),
    );
  }

  Future<ShiftRecord> openShift(double openingFloat, {String notes = ''}) async {
    final now = DateTime.now();
    final actor = currentUser?.name ?? 'Cashier';
    final shift = ShiftRecord(
      id: 'SHF-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
      openedBy: actor,
      openedAt: now,
      openingFloat: _r2(openingFloat),
      notes: notes.trim(),
      status: 'open',
    );
    _shifts.insert(0, shift);
    await offlineSync.saveShift(shift);
    await ApiService().upsertPosShift(shift.toMap());
    _auditPosEvent(
      'POS_SHIFT_OPENED',
      shift.id,
      'Opened Cash Drawer with float ₹${openingFloat.toStringAsFixed(2)} by $actor.',
      category: 'NIGHT_AUDIT',
    );
    notifyListeners();
    return shift;
  }

  Future<void> recordShiftCashDrop(double amount, String note,
      {bool isPayout = true}) async {
    final shift = activeShift;
    if (shift == null || amount <= 0) return;
    final actor = currentUser?.name ?? 'Staff';
    final signedAmt = isPayout ? _r2(amount) : _r2(-amount);
    final dropEntry = {
      'amount': signedAmt,
      'note': note.trim().isEmpty ? 'Cash Drop' : note.trim(),
      'actor': actor,
      'at': DateTime.now().toIso8601String(),
    };
    final updated = ShiftRecord.fromMap({
      ...shift.toMap(),
      'cashDrops': _r2(shift.cashDrops + signedAmt),
      'dropHistory': [...shift.dropHistory, dropEntry],
    });
    final idx = _shifts.indexWhere((s) => s.id == shift.id);
    if (idx >= 0) _shifts[idx] = updated;
    await offlineSync.saveShift(updated);
    await ApiService().upsertPosShift(updated.toMap());
    _auditPosEvent(
      'POS_CASH_DROP',
      shift.id,
      '${isPayout ? 'Cash Drop/Payout' : 'Cash Top-Up'} ₹${amount.toStringAsFixed(2)} (${dropEntry['note']}) by $actor.',
      category: 'FINANCIAL',
    );
    notifyListeners();
  }

  Future<ShiftRecord?> closeShiftBlind(double countedCash,
      {String notes = ''}) async {
    final shift = activeShift;
    if (shift == null) return null;
    final now = DateTime.now();
    final actor = currentUser?.name ?? 'Cashier';
    final totals = computeLiveShiftTotals(shift);
    final expected =
        _r2(shift.openingFloat + totals.cash - shift.cashDrops);
    final variance = _r2(countedCash - expected);

    final closed = ShiftRecord(
      id: shift.id,
      openedBy: shift.openedBy,
      closedBy: actor,
      openedAt: shift.openedAt,
      closedAt: now,
      openingFloat: shift.openingFloat,
      cashSales: totals.cash,
      upiSales: totals.upi,
      cardSales: totals.card,
      roomChargeSales: totals.room,
      cashDrops: shift.cashDrops,
      dropHistory: shift.dropHistory,
      expectedCash: expected,
      countedCash: _r2(countedCash),
      variance: variance,
      notes: notes.trim().isNotEmpty ? notes.trim() : shift.notes,
      status: 'closed',
    );
    final idx = _shifts.indexWhere((s) => s.id == shift.id);
    if (idx >= 0) _shifts[idx] = closed;
    await offlineSync.saveShift(closed);
    await ApiService().upsertPosShift(closed.toMap());

    addNotification(
      'Shift Closed: ${closed.id}',
      'Expected ₹${expected.toStringAsFixed(0)} vs Counted ₹${countedCash.toStringAsFixed(0)} (Var: ₹${variance.toStringAsFixed(0)}).',
      'kot',
    );
    _auditPosEvent(
      'POS_SHIFT_CLOSED',
      closed.id,
      'Closed Shift by $actor. Expected Cash ₹${expected.toStringAsFixed(2)}, Counted ₹${countedCash.toStringAsFixed(2)}, Variance ₹${variance.toStringAsFixed(2)}.',
      category: 'NIGHT_AUDIT',
    );
    notifyListeners();
    onSnapshotCommit?.call();
    return closed;
  }

  Map<String, dynamic> exportSnapshotMap() => {
        'storeProfile': storeProfile.toMap(),
        'products': _products.map((p) => p.toMap()).toList(),
        'orders': _orders.map((o) => o.toMap()).toList(),
        'kots': _kots.map((k) => k.toMap()).toList(),
        'customers': _customers.map((c) => c.toMap()).toList(),
        'coupons': _coupons.map((c) => c.toMap()).toList(),
        'reservations': _reservations.map((r) => r.toMap()).toList(),
        'rawMaterials': _rawMaterials.map((r) => r.toMap()).toList(),
        'vendors': _vendors.map((v) => v.toMap()).toList(),
        'purchaseOrders': _purchaseOrders.map((p) => p.toMap()).toList(),
        'expenses': _expenses.map((e) => e.toMap()).toList(),
        'stockMovements': _stockMovements.map((m) => m.toMap()).toList(),
        'shifts': _shifts.map((s) => s.toMap()).toList(),
        'staffAccounts': staffAccounts.map((u) => u.toMap()).toList(),
        'barTables': barTables,
        'restaurantTables': restaurantTables,
        'barCategories': barCategories,
        'restaurantCategories': restaurantCategories,
        'tableWaiters': tableWaiters,
      };

  Future<void> restoreSnapshotMap(Map<String, dynamic> map) async {
    if (map['storeProfile'] is Map) {
      storeProfile = StoreProfile.fromMap(Map<String, dynamic>.from(map['storeProfile'] as Map));
      includeServiceCharge = storeProfile.autoApplyServiceCharge;
      _enforceModuleConstraints();
      await offlineSync.saveStoreProfile(storeProfile);
    }
    if (map['products'] is List) {
      _products = (map['products'] as List)
          .whereType<Map>()
          .map((e) => Product.fromMap(Map<String, dynamic>.from(e)))
          .toList();
      await offlineSync.saveProducts(_products);
    }
    if (map['orders'] is List) {
      _orders = (map['orders'] as List)
          .whereType<Map>()
          .map((e) => BillOrder.fromMap(Map<String, dynamic>.from(e)))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      await offlineSync.saveOrdersBulk(_orders);
    }
    if (map['kots'] is List) {
      _kots = (map['kots'] as List)
          .whereType<Map>()
          .map((e) => KOTTicket.fromMap(Map<String, dynamic>.from(e)))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      await offlineSync.saveKOTsBulk(_kots);
    }
    if (map['customers'] is List) {
      _customers = (map['customers'] as List)
          .whereType<Map>()
          .map((e) => CustomerProfile.fromMap(Map<String, dynamic>.from(e)))
          .toList();
      await offlineSync.saveCustomers(_customers);
    }
    if (map['coupons'] is List) {
      _coupons = (map['coupons'] as List)
          .whereType<Map>()
          .map((e) => PromoCoupon.fromMap(Map<String, dynamic>.from(e)))
          .toList();
      await offlineSync.saveCoupons(_coupons);
    }
    if (map['reservations'] is List) {
      _reservations = (map['reservations'] as List)
          .whereType<Map>()
          .map((e) => TableReservation.fromMap(Map<String, dynamic>.from(e)))
          .toList();
      await offlineSync.saveReservations(_reservations);
    }
    if (map['rawMaterials'] is List) {
      _rawMaterials = (map['rawMaterials'] as List)
          .whereType<Map>()
          .map((e) => RawMaterial.fromMap(Map<String, dynamic>.from(e)))
          .toList();
      await offlineSync.saveRawMaterials(_rawMaterials);
    }
    if (map['vendors'] is List) {
      _vendors = (map['vendors'] as List)
          .whereType<Map>()
          .map((e) => Vendor.fromMap(Map<String, dynamic>.from(e)))
          .toList();
      await offlineSync.saveVendors(_vendors);
    }
    if (map['purchaseOrders'] is List) {
      _purchaseOrders = (map['purchaseOrders'] as List)
          .whereType<Map>()
          .map((e) => PurchaseOrder.fromMap(Map<String, dynamic>.from(e)))
          .toList();
      await offlineSync.savePurchaseOrders(_purchaseOrders);
    }
    if (map['expenses'] is List) {
      _expenses = (map['expenses'] as List)
          .whereType<Map>()
          .map((e) => DailyExpenseItem.fromMap(Map<String, dynamic>.from(e)))
          .toList();
      await offlineSync.saveExpenses(_expenses);
    }
    if (map['stockMovements'] is List) {
      _stockMovements = (map['stockMovements'] as List)
          .whereType<Map>()
          .map((e) => StockMovement.fromMap(Map<String, dynamic>.from(e)))
          .toList();
      await offlineSync.saveStockMovementsBulk(_stockMovements);
    }
    if (map['shifts'] is List) {
      _shifts = (map['shifts'] as List)
          .whereType<Map>()
          .map((e) => ShiftRecord.fromMap(Map<String, dynamic>.from(e)))
          .toList();
      await offlineSync.saveShiftsBulk(_shifts);
    }
    if (map['staffAccounts'] is List) {
      final sec = SecurityService();
      staffAccounts = (map['staffAccounts'] as List)
          .whereType<Map>()
          .map((e) => AppUser.fromMap(Map<String, dynamic>.from(e)))
          .map((u) => sec.isHashed(u.pin)
              ? u
              : AppUser(
                  id: u.id,
                  name: u.name,
                  email: u.email,
                  role: u.role,
                  pin: sec.hashSecret(u.pin),
                ))
          .toList();
      await offlineSync.saveStaff(staffAccounts);
    }
    if (map['barTables'] is List) {
      barTables = (map['barTables'] as List).map((e) => e.toString()).toList();
      await offlineSync.saveStringList('bar_tables', barTables);
    }
    if (map['restaurantTables'] is List) {
      restaurantTables = (map['restaurantTables'] as List).map((e) => e.toString()).toList();
      await offlineSync.saveStringList('restaurant_tables', restaurantTables);
    }
    if (map['barCategories'] is List) {
      barCategories = (map['barCategories'] as List).map((e) => e.toString()).toList();
      await offlineSync.saveStringList('bar_categories', barCategories);
    }
    if (map['restaurantCategories'] is List) {
      restaurantCategories = (map['restaurantCategories'] as List).map((e) => e.toString()).toList();
      await offlineSync.saveStringList('restaurant_categories', restaurantCategories);
    }
    if (map['tableWaiters'] is Map) {
      tableWaiters = (map['tableWaiters'] as Map)
          .map((k, v) => MapEntry(k.toString(), v.toString()));
      await offlineSync.saveStringMap('table_waiters', tableWaiters);
    }
    await _syncLowStockAlerts();
    notifyListeners();
  }

  List<PromoCoupon> _defaultCoupons() => [
        PromoCoupon(
          id: 'cp1',
          code: 'PARK10',
          type: 'percent',
          value: 10,
          minOrder: 500,
        ),
        PromoCoupon(
          id: 'cp2',
          code: 'WELCOME50',
          type: 'flat',
          value: 50,
          minOrder: 250,
        ),
      ];

  List<RawMaterial> _defaultRawMaterials() => [
        RawMaterial(id: 'rm1', name: 'Basmati Rice (Aged)', unit: 'kg', currentStock: 42.0, reorderThreshold: 15.0, avgUnitCost: 115),
        RawMaterial(id: 'rm2', name: 'Fresh Karimeen (Pearl Spot)', unit: 'kg', currentStock: 9.5, reorderThreshold: 5.0, avgUnitCost: 620),
        RawMaterial(id: 'rm3', name: 'Boneless Beef Cut', unit: 'kg', currentStock: 18.0, reorderThreshold: 8.0, avgUnitCost: 420),
        RawMaterial(id: 'rm4', name: 'Chicken Whole / Curry Cut', unit: 'kg', currentStock: 26.0, reorderThreshold: 10.0, avgUnitCost: 230),
        RawMaterial(id: 'rm5', name: 'Coconut Oil (Cold Pressed)', unit: 'L', currentStock: 14.0, reorderThreshold: 5.0, avgUnitCost: 240),
        RawMaterial(id: 'rm6', name: 'Maida / Kerala Porotta Flour', unit: 'kg', currentStock: 30.0, reorderThreshold: 10.0, avgUnitCost: 48),
        RawMaterial(id: 'rm7', name: 'Fresh Limes & Mint Garnish', unit: 'kg', currentStock: 3.5, reorderThreshold: 4.0, avgUnitCost: 90),
        RawMaterial(id: 'rm8', name: 'KSBC Bar Ice & Soda Cases', unit: 'pcs', currentStock: 24.0, reorderThreshold: 8.0, avgUnitCost: 260),
      ];

  List<Vendor> _defaultVendors() => [
        Vendor(id: 'v1', name: 'KSBC Warehouse Menamkulam', category: 'IMFL & Beer', phone: '0471-2412000', gstin: '32AABCK1234F1Z5'),
        Vendor(id: 'v2', name: 'Varkala Fresh Catch & Meats', category: 'Seafood & Poultry', phone: '9847055443'),
        Vendor(id: 'v3', name: 'Malabar Spice & Grain Mart', category: 'Kitchen Provisions', phone: '9447221100'),
      ];

  List<Product> _defaultProducts() => [
        // ================= BAR SECTION (Hotel Varkala Park International — Sorted by 30ml / 60ml / 90ml) =================
        Product(id: '3', name: 'Jawan Deluxe XXX Rum 30ml', price: 35, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 4500, maxStock: 10000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '2', name: 'Old Port Deluxe Rum 30ml', price: 40, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 4000, maxStock: 10000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '13', name: 'Mood Maker Orange Vodka 30ml', price: 40, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 3000, maxStock: 5000, unit: 'ml', deductionPerUnit: 30),
        Product(
          id: '5',
          name: "McDowell's No.1 Rum 30ml",
          price: 45,
          category: 'Spirits',
          section: 'bar',
          type: 'bar',
          stockLeft: 7500,
          maxStock: 10000,
          unit: 'ml',
          deductionPerUnit: 30,
          customModifiers: const [
            {'label': 'Regular 30ml', 'price': 45.0},
            {'label': 'Large 60ml', 'price': 85.0},
            {'label': '90ml Triple', 'price': 130.0},
            {'label': 'Full Bottle 750ml', 'price': 990.0},
          ],
        ),
        Product(id: '10', name: "McDowell's VSOP Brandy 30ml", price: 45, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 7500, maxStock: 10000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '11', name: 'MGM Orange Vodka 30ml', price: 45, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 4000, maxStock: 8000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '12', name: "Grayson's Mango Chilli Vodka 30ml", price: 45, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 4000, maxStock: 5000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '1', name: 'Lemount Black Rum 30ml', price: 45, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 7500, maxStock: 10000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '62', name: 'Daddy Wilson Rum 30ml', price: 45, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 3000, maxStock: 6000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '63', name: 'Contessa White Rum 30ml', price: 45, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 2000, maxStock: 5000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '64', name: 'Honey Bee Brandy 30ml', price: 45, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 4000, maxStock: 8000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '65', name: 'White Mischief Brandy 30ml', price: 45, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 3500, maxStock: 6000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '14', name: 'Blue Riband Gin 30ml', price: 50, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 7500, maxStock: 10000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '8', name: 'Green Label Whisky 30ml', price: 55, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 3000, maxStock: 6000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '9', name: 'Mansion House Brandy 30ml', price: 60, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 5000, maxStock: 10000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '66', name: 'Old Monk XXX Rum 30ml', price: 60, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 4000, maxStock: 8000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '6', name: 'DSP Black Deluxe Whisky 30ml', price: 70, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 6000, maxStock: 10000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '67', name: 'Bagpiper Gold Whisky 30ml', price: 70, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 3000, maxStock: 6000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '7', name: 'Royal Stag Deluxe Whisky 30ml', price: 75, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 3750, maxStock: 10000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '68', name: 'Bacardi Black Rum 30ml', price: 80, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 2500, maxStock: 5000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '69', name: 'Magic Moments Vodka 30ml', price: 85, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 2500, maxStock: 5000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '70', name: 'Morpheus XO Brandy 30ml', price: 90, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 2500, maxStock: 5000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '71', name: 'Signature Whisky 30ml', price: 95, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 2000, maxStock: 5000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '4', name: 'Bacardi Guava 30ml', price: 115, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 2250, maxStock: 5000, unit: 'ml', deductionPerUnit: 30),
        Product(id: '72', name: 'Antiquity Blue Whisky 30ml', price: 125, category: 'Spirits', section: 'bar', type: 'bar', stockLeft: 2000, maxStock: 5000, unit: 'ml', deductionPerUnit: 30),

        // Beers (Sorted by price)
        Product(id: '76', name: 'Colt / Zingaro Beer 650ml', price: 180, category: 'Beers', section: 'bar', type: 'bar', stockLeft: 36, maxStock: 80, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '18', name: "Foster's Strong Pint", price: 185, category: 'Beers', section: 'bar', type: 'bar', stockLeft: 48, maxStock: 100, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '19', name: 'Sterren 7 Strong Pint', price: 200, category: 'Beers', section: 'bar', type: 'bar', stockLeft: 60, maxStock: 100, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '20', name: 'Bullet Super Strong Pint', price: 200, category: 'Beers', section: 'bar', type: 'bar', stockLeft: 36, maxStock: 100, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '75', name: 'Kingfisher Lager 650ml', price: 210, category: 'Beers', section: 'bar', type: 'bar', stockLeft: 48, maxStock: 100, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '17', name: 'Kingfisher Special Strong Pint', price: 220, category: 'Beers', section: 'bar', type: 'bar', stockLeft: 120, maxStock: 200, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '16', name: 'Kingfisher Ultra Max Pint', price: 240, category: 'Beers', section: 'bar', type: 'bar', stockLeft: 24, maxStock: 100, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '74', name: 'Kingfisher Blue Beer 650ml', price: 240, category: 'Beers', section: 'bar', type: 'bar', stockLeft: 36, maxStock: 80, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '73', name: 'Kingfisher Storm Beer 650ml', price: 250, category: 'Beers', section: 'bar', type: 'bar', stockLeft: 36, maxStock: 80, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '15', name: 'Budweiser Magnum Pint', price: 285, category: 'Beers', section: 'bar', type: 'bar', stockLeft: 48, maxStock: 100, unit: 'pcs', deductionPerUnit: 1),

        // Cocktails (BOM linked to base bar spirits)
        Product(id: '21', name: 'Classic Margarita', price: 320, category: 'Cocktails', section: 'bar', type: 'bar', stockLeft: 20, maxStock: 50, unit: 'pcs', deductionPerUnit: 1, recipeBom: const [{'productId': '11', 'qty': 60, 'label': 'Vodka/Spirit 60ml'}]),
        Product(id: '22', name: 'Old Fashioned', price: 350, category: 'Cocktails', section: 'bar', type: 'bar', stockLeft: 15, maxStock: 50, unit: 'pcs', deductionPerUnit: 1, recipeBom: const [{'productId': '6', 'qty': 60, 'label': 'DSP Black 60ml'}]),

        // Bar Snacks & Mixers (Matching Varkala Park Bills)
        Product(id: '27', name: 'Club Soda', price: 15, category: 'Mixers & Snacks', section: 'bar', type: 'bar', isVeg: true, stockLeft: 300, maxStock: 500, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '24', name: 'Roasted Nuts / Masala Peanuts', price: 20, category: 'Mixers & Snacks', section: 'bar', type: 'kitchen', isVeg: true, stockLeft: 100, maxStock: 200, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '23', name: 'Roasted Salted Cashews', price: 25, category: 'Mixers & Snacks', section: 'bar', type: 'kitchen', isVeg: true, stockLeft: 50, maxStock: 200, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '28', name: 'Packaged Mineral Water', price: 25, category: 'Mixers & Snacks', section: 'bar', type: 'bar', isVeg: true, stockLeft: 500, maxStock: 1000, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '26', name: 'Chilled Sprite / Coca Cola', price: 30, category: 'Mixers & Snacks', section: 'bar', type: 'bar', isVeg: true, stockLeft: 200, maxStock: 500, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '51', name: 'Green Label Peg + Cashews Combo', price: 80, category: 'Mixers & Snacks', section: 'bar', type: 'bar', isVeg: true, stockLeft: 40, maxStock: 100, unit: 'pcs', deductionPerUnit: 1, recipeBom: const [{'productId': '8', 'qty': 30, 'label': 'Green Label 30ml'}, {'productId': '23', 'qty': 1, 'label': 'Cashews 1 pkt'}]),
        Product(id: '52', name: '4x KF Strong + Peanuts Combo', price: 860, category: 'Beers', section: 'bar', type: 'bar', isVeg: true, stockLeft: 25, maxStock: 60, unit: 'pcs', deductionPerUnit: 1, recipeBom: const [{'productId': '17', 'qty': 4, 'label': 'KF Strong x4'}, {'productId': '24', 'qty': 1, 'label': 'Peanuts 1 pkt'}]),

        // ================= RESTAURANT SECTION (Hotel Dining & Kitchen) =================
        // Biriyani
        Product(id: '29', name: 'Chicken Biriyani', price: 200, category: 'Biriyani', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 45, maxStock: 90, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '30', name: 'Beef Biriyani', price: 200, category: 'Biriyani', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 40, maxStock: 80, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '31', name: 'Veg Biriyani', price: 160, category: 'Biriyani', section: 'restaurant', type: 'kitchen', isVeg: true, stockLeft: 35, maxStock: 70, unit: 'pcs', deductionPerUnit: 1),

        // Fried Rice
        Product(id: '32', name: 'Chicken Fried Rice', price: 200, category: 'Fried Rice', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 40, maxStock: 80, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '33', name: 'Beef Fried Rice', price: 200, category: 'Fried Rice', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 35, maxStock: 70, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '34', name: 'Veg Fried Rice', price: 160, category: 'Fried Rice', section: 'restaurant', type: 'kitchen', isVeg: true, stockLeft: 40, maxStock: 80, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '35', name: 'Prawns Fried Rice', price: 210, category: 'Fried Rice', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 30, maxStock: 60, unit: 'pcs', deductionPerUnit: 1),

        // Breads
        Product(id: '36', name: 'Porotta', price: 20, category: 'Breads', section: 'restaurant', type: 'kitchen', isVeg: true, stockLeft: 180, maxStock: 350, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '37', name: 'Chapathi', price: 15, category: 'Breads', section: 'restaurant', type: 'kitchen', isVeg: true, stockLeft: 150, maxStock: 300, unit: 'pcs', deductionPerUnit: 1),

        // Chicken
        Product(id: '38', name: 'Chicken Curry', price: 210, category: 'Chicken', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 35, maxStock: 70, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '39', name: 'Chicken Fry', price: 210, category: 'Chicken', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 35, maxStock: 70, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '40', name: 'Chicken 65', price: 230, category: 'Chicken', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 35, maxStock: 70, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '41', name: 'Chicken Roast', price: 220, category: 'Chicken', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 30, maxStock: 60, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '42', name: 'Chilly Chicken', price: 230, category: 'Chicken', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 35, maxStock: 70, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '43', name: 'Butter Chicken', price: 240, category: 'Chicken', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 30, maxStock: 60, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '44', name: 'Dragon Chicken', price: 260, category: 'Chicken', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 30, maxStock: 60, unit: 'pcs', deductionPerUnit: 1),

        // Beef
        Product(id: '45', name: 'Beef Curry', price: 190, category: 'Beef', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 35, maxStock: 70, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '46', name: 'Beef Fry', price: 210, category: 'Beef', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 40, maxStock: 80, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '47', name: 'Beef Masala', price: 190, category: 'Beef', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 35, maxStock: 70, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '48', name: 'Beef Chilly', price: 230, category: 'Beef', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 30, maxStock: 60, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '49', name: 'Beef Kurma', price: 200, category: 'Beef', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 30, maxStock: 60, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '50', name: 'Beef Ularthiyathu', price: 230, category: 'Beef', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 35, maxStock: 70, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '53', name: 'Beef Pepper Fry', price: 220, category: 'Beef', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 30, maxStock: 60, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '54', name: 'Beef Roast', price: 230, category: 'Beef', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 35, maxStock: 70, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '55', name: 'Beef Peratt', price: 230, category: 'Beef', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 30, maxStock: 60, unit: 'pcs', deductionPerUnit: 1),

        // Pork
        Product(id: '56', name: 'Pork Fry', price: 230, category: 'Pork', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 25, maxStock: 50, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '57', name: 'Pork Roast', price: 250, category: 'Pork', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 25, maxStock: 50, unit: 'pcs', deductionPerUnit: 1),

        // Egg
        Product(id: '58', name: 'Egg Chilly', price: 80, category: 'Egg', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 50, maxStock: 100, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '59', name: "Bull's Eye", price: 40, category: 'Egg', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 60, maxStock: 120, unit: 'pcs', deductionPerUnit: 1),

        // Fish
        Product(
          id: '60',
          name: 'Fish Fry',
          price: 200,
          category: 'Fish',
          section: 'restaurant',
          type: 'kitchen',
          isVeg: false,
          stockLeft: 30,
          maxStock: 60,
          unit: 'pcs',
          deductionPerUnit: 1,
          customModifiers: const [
            {'label': 'Big Portion', 'price': 350.0},
          ],
        ),
        Product(id: '61', name: 'Fish Curry', price: 210, category: 'Fish', section: 'restaurant', type: 'kitchen', isVeg: false, stockLeft: 30, maxStock: 60, unit: 'pcs', deductionPerUnit: 1),

        // Juice Menu
        Product(id: '77', name: 'Lime Juice', price: 50, category: 'Juice Menu', section: 'restaurant', type: 'kitchen', isVeg: true, stockLeft: 60, maxStock: 100, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '78', name: 'Pineapple Juice', price: 70, category: 'Juice Menu', section: 'restaurant', type: 'kitchen', isVeg: true, stockLeft: 50, maxStock: 100, unit: 'pcs', deductionPerUnit: 1),
        Product(id: '79', name: 'Watermelon Juice', price: 70, category: 'Juice Menu', section: 'restaurant', type: 'kitchen', isVeg: true, stockLeft: 50, maxStock: 100, unit: 'pcs', deductionPerUnit: 1),
      ];
}
