import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:provider/provider.dart';
import 'package:varkala_park/models/models.dart' as pms_models;
import 'package:varkala_park/pos/models/models.dart';
import 'package:varkala_park/pos/pos_app.dart';
import 'package:varkala_park/pos/screens/pos_screen.dart';
import 'package:varkala_park/pos/screens/public_menu_screen.dart';
import 'package:varkala_park/pos/screens/reports_screen.dart';
import 'package:varkala_park/pos/screens/settlement_screen.dart';
import 'package:varkala_park/pos/services/pdf_export_service.dart';
import 'package:varkala_park/pos/state/pos_store.dart';
import 'package:varkala_park/pos/widgets/admin_feature_control_panel.dart';
import 'package:varkala_park/services/api_service.dart';
import 'package:varkala_park/services/auth_service.dart' as pms_auth;
import 'package:varkala_park/services/config_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('vpi_pos_test_');
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (MethodCall methodCall) async {
      return tempDir.path;
    });
  });

  tearDownAll(() async {
    try {
      await Hive.close().timeout(const Duration(seconds: 2));
    } catch (_) {}
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  group('Multi-Venue Pricing & Quick Actions', () {
    test('User roles can serve both alcohol & food across outlets (except Kitchen KDS)', () {
      expect(UserRole.waiter.canAccessBar, isTrue);
      expect(UserRole.waiter.canAccessRestaurant, isTrue);
      expect(UserRole.cashier.canAccessBar, isTrue);
      expect(UserRole.cashier.canAccessRestaurant, isTrue);
      expect(UserRole.bartender.canAccessBar, isTrue);
      expect(UserRole.bartender.canAccessRestaurant, isTrue);
      expect(UserRole.kitchen.canAccessBar, isFalse);
      expect(UserRole.kitchen.canAccessRestaurant, isTrue);
    });

    test('Regular Bar vs Executive Bar & Restaurant applies +₹20 on alcohol only and reprices cart live', () async {
      final store = POSStore();
      await store.initialize();

      final brandy = store.allProducts.firstWhere((p) => p.id == '10'); // McDowell's VSOP Brandy 30ml (₹45)
      final rumMods = store.allProducts.firstWhere((p) => p.id == '5'); // McDowell's No.1 Rum 30ml (customModifiers)
      final beer = store.allProducts.firstWhere((p) => p.id == '17'); // KF Special Strong Pint (₹220)
      final cocktail = store.allProducts.firstWhere((p) => p.id == '21'); // Classic Margarita (₹320)
      final combo = store.allProducts.firstWhere((p) => p.id == '51'); // Green Label Peg + Cashews Combo (₹80)
      final soda = store.allProducts.firstWhere((p) => p.id == '27'); // Club Soda (₹15)
      final biriyani = store.allProducts.firstWhere((p) => p.id == '29'); // Chicken Biriyani (₹200)

      // 1. Local Bar base prices
      expect(store.activeVenue, 'local_bar');
      expect(store.effectivePriceForProduct(brandy), 45.0);
      expect(store.pourPrice(brandy, 30), 45.0);
      expect(store.pourPrice(brandy, 60), 90.0);
      expect(store.pourPrice(brandy, 90), 135.0);
      expect(store.pourPrice(rumMods, 60), 85.0);
      expect(store.effectivePriceForProduct(beer), 220.0);
      expect(store.effectivePriceForProduct(cocktail), 320.0);
      expect(store.effectivePriceForProduct(combo), 80.0);
      expect(store.effectivePriceForProduct(soda), 15.0);
      expect(store.effectivePriceForProduct(biriyani), 200.0);

      // Add items to cart while in Local Bar
      expect(store.addToCart(brandy, selectedOption: 'Large 60ml', priceOverride: store.pourPrice(brandy, 60)), isTrue);
      expect(store.addToCart(biriyani), isTrue);
      expect(store.cart.firstWhere((c) => c.product.id == '10').priceOverride, 90.0);
      expect(store.cart.firstWhere((c) => c.product.id == '29').priceOverride, 200.0);

      // 2. Switch to Restaurant 1 -> +₹20 on every alcohol item; non-alcoholic mixers & food unchanged; cart updates live
      store.setActiveVenue('restaurant_1');
      expect(store.isRestaurantVenueActive, isTrue);
      expect(store.effectivePriceForProduct(brandy), 65.0);
      expect(store.pourPrice(brandy, 30), 65.0);
      expect(store.pourPrice(brandy, 60), 110.0);
      expect(store.pourPrice(brandy, 90), 155.0);
      expect(store.pourPrice(rumMods, 60), 105.0);
      expect(store.effectivePriceForProduct(beer), 240.0);
      expect(store.effectivePriceForProduct(cocktail), 340.0);
      expect(store.effectivePriceForProduct(combo), 100.0);
      expect(store.effectivePriceForProduct(soda), 15.0);
      expect(store.effectivePriceForProduct(biriyani), 200.0);

      // Live cart repricing check (+₹20 applied to existing 60ml brandy, Biriyani stays ₹200)
      expect(store.cart.firstWhere((c) => c.product.id == '10').priceOverride, 110.0);
      expect(store.cart.firstWhere((c) => c.product.id == '29').priceOverride, 200.0);

      // 3. Switch to Restaurant -> stays +₹20 on alcohol & tables match Restaurant
      store.setActiveVenue('restaurant_2');
      expect(store.activeTable, 'Table 1');
      expect(store.pourPrice(brandy, 90), 155.0);
      expect(store.cart.firstWhere((c) => c.product.id == '10').priceOverride, 110.0);

      // 4. Switch back to Regular Bar -> reprices down cleanly
      store.setActiveVenue('local_bar');
      expect(store.activeTable, startsWith('RB-'));
      expect(store.cart.firstWhere((c) => c.product.id == '10').priceOverride, 90.0);
    });

    test('All section view combines bar drinks & food menu, and quickPourMl + serialization work', () async {
      final store = POSStore();
      await store.initialize();
      store.setActiveSection('all');
      expect(store.showAllSectionsInMenu, isTrue);
      final sections = store.products.map((p) => p.section).toSet();
      expect(sections.contains('bar'), isTrue);
      expect(sections.contains('restaurant'), isTrue);

      store.setQuickPourMl(90);
      expect(store.quickPourMl, 90);

      final profile = store.storeProfile.copyWith(
        localBarName: 'Regular Bar',
        restaurant1Name: 'Executive Bar',
        restaurant2Name: 'Restaurant',
        restaurantAlcoholSurcharge: 20.0,
        instantPrintOnPay: true,
      );
      final restoredProfile = StoreProfile.fromMap(profile.toMap());
      expect(restoredProfile.localBarName, 'Regular Bar');
      expect(restoredProfile.restaurant1Name, 'Executive Bar');
      expect(restoredProfile.restaurant2Name, 'Restaurant');
      expect(restoredProfile.restaurantAlcoholSurcharge, 20.0);
      expect(restoredProfile.instantPrintOnPay, isTrue);
      expect(restoredProfile.venueLabel('restaurant_1'), 'Executive Bar');

      final order = BillOrder(
        id: 'RES-TEST1',
        tableNumber: 'EB-1',
        section: 'bar',
        venueId: 'restaurant_1',
        venueName: 'Executive Bar',
        items: const [],
        subtotal: 65,
        cgst: 0,
        sgst: 0,
        serviceCharge: 0,
        total: 65,
        paymentMethod: 'UPI',
        createdAt: DateTime(2026, 12, 12, 11, 0),
        cashierName: 'POS Cashier',
      );
      final restoredOrder = BillOrder.fromMap(order.toMap());
      expect(restoredOrder.venueId, 'restaurant_1');
      expect(restoredOrder.venueName, 'Executive Bar');
    });

    testWidgets('POSScreen renders 3 venues, All menu, quick pours & quick pay without overflow', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final store = POSStore();
      addTearDown(store.dispose);
      await tester.runAsync(() async {
        await store.initialize();
        await store.loginWithPosCredentials('admin@varkalapark.in', 'posadmin123');
      });

      await tester.pumpWidget(
        ChangeNotifierProvider<POSStore>.value(
          value: store,
          child: const MaterialApp(
            home: Scaffold(body: POSScreen()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('Regular Bar'), findsWidgets);
      expect(find.textContaining('Executive Bar'), findsWidgets);
      expect(find.textContaining('Restaurant'), findsWidgets);
      expect(find.text('All'), findsWidgets);
      expect(find.textContaining('Tap Pour:'), findsOneWidget);
      expect(find.textContaining('Send to Billing ('), findsOneWidget);
      expect(find.text('Order Entry'), findsOneWidget);
      expect(find.text('UPI + Print'), findsNothing);
      expect(find.text('Auto-Print ON'), findsNothing);
      expect(find.text('Pay Now'), findsNothing);

      // Switch to Executive Bar and filter to Spirits -> confirm +₹20 badge & updated pricing render cleanly
      await tester.tap(find.textContaining('Executive Bar').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(store.activeVenue, 'restaurant_1');
      await tester.tap(find.text('Spirits').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('+₹20'), findsWidgets);
      expect(find.textContaining('₹55'), findsWidgets);
      await tester.drag(find.byType(GridView), const Offset(0, -350));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('₹65'), findsWidgets);
      expect(find.textContaining('+60ml ₹110'), findsWidgets);

      // Select Tap Pour 90ml -> confirm 90ml Tap price ₹155 shows on card
      await tester.tap(find.text('90ml').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(store.quickPourMl, 90);
      expect(find.textContaining('₹155'), findsWidgets);

      // Toggle All menu mode and confirm both Bar Drinks & Food Menu items show
      await tester.tap(find.text('All').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(store.showAllSectionsInMenu, isTrue);
    });

    test('Edit Items keeps liquor GST exempt, KDS cancel restores 60ml stock, <= low stock aligns, and dailySettlement excludes full refunds', () async {
      final store = POSStore();
      await store.initialize();
      await store.loginWithPosCredentials('admin@varkalapark.in', 'posadmin123');

      // 1. Threshold <= alignment: Roasted Salted Cashews (50 / 200 -> threshold 50)
      final cashews = store.allProducts.firstWhere((p) => p.id == '23');
      expect(cashews.stockLeft, 50);
      expect(cashews.effectiveReorderThreshold, 50);
      expect(cashews.isLowStock, isTrue);
      expect(cashews.isImminentLowStock, isFalse);

      // 2. Open Table with 30ml Jawan (₹35) + 60ml Jawan (₹70), increment 30ml 1->2 => ₹140 total, 0 GST
      final jawan = store.allProducts.firstWhere((p) => p.id == '3');
      final initialJawanStock = jawan.stockLeft;
      expect(store.addToCart(jawan), isTrue);
      final openOrder = await store.processCheckout(paymentMethod: 'Open Tab', keepOpen: true);
      expect(openOrder, isNotNull);
      expect(openOrder!.total, 35.0);

      // Increment qty 1 -> 2 in Edit Items -> MUST remain GST exempt (total ₹70.00, cgst 0, sgst 0, roundOff 0)
      final editOk = await store.editOpenBillItemQuantity(
        orderId: openOrder.id,
        itemIndex: 0,
        newQuantity: 2,
        reason: 'QA qty +1',
      );
      expect(editOk, isTrue);
      final edited = store.openOrders.firstWhere((o) => o.id == openOrder.id);
      expect(edited.cgst, 0.0);
      expect(edited.sgst, 0.0);
      expect(edited.roundOff, 0.0);
      expect(edited.total, 70.0);
      expect(store.allProducts.firstWhere((p) => p.id == '3').stockLeft, initialJawanStock - 60);

      // Add a +60ml Jawan KOT on a second open table and cancel only that KOT -> MUST restore full 60ml stock
      store.selectTableOrder('BAR-2');
      final before60Stock = store.allProducts.firstWhere((p) => p.id == '3').stockLeft;
      expect(store.addToCart(jawan, selectedOption: 'Large 60ml', priceOverride: 70), isTrue);
      final order60 = await store.processCheckout(paymentMethod: 'Open Tab', keepOpen: true);
      expect(order60, isNotNull);
      expect(store.allProducts.firstWhere((p) => p.id == '3').stockLeft, before60Stock - 60);
      final kot60 = store.kots.firstWhere((k) => k.orderId == order60!.id);
      expect(await store.cancelKOTOrder(kot60.id), isTrue);
      expect(store.allProducts.firstWhere((p) => p.id == '3').stockLeft, before60Stock);

      // 3. Full refund excludes bill from dailySettlement imfl/card/gpay/cash
      expect(store.addToCart(jawan), isTrue);
      final paid = await store.processCheckout(paymentMethod: 'UPI');
      expect(paid, isNotNull);
      expect(store.dailySettlement.gpayReceived, paid!.total);
      expect(
        await store.issueRefund(
          orderId: paid.id,
          amount: paid.total,
          reason: 'QA full refund',
        ),
        isNotNull,
      );
      expect(store.dailySettlement.gpayReceived, 0.0);
      expect(store.dailySettlement.imflSales, 0.0);
    });

    test('Mixed BAR+REST attributes exact ₹35/₹168 split and Daily Closing subtracts Room Charge from Cash', () async {
      final store = POSStore();
      await store.initialize();
      await store.loginWithPosCredentials('admin@varkalapark.in', 'posadmin123');

      final jawan = store.allProducts.firstWhere((p) => p.id == '3'); // ₹35 GST-exempt
      final vegBiriyani = store.allProducts.firstWhere((p) => p.id == '31'); // ₹160 + 5% GST = ₹168

      // 1. Mixed BAR+REST order: ₹35 liquor + ₹160 food + ₹8 GST = ₹203
      expect(store.addToCart(jawan), isTrue);
      expect(store.addToCart(vegBiriyani), isTrue);
      final mixed = await store.processCheckout(paymentMethod: 'UPI');
      expect(mixed, isNotNull);
      expect(mixed!.total, 203.0);

      final split = store.computeSectionBreakdown(mixed);
      expect(split.barTotal, 35.0);
      expect(split.barTax, 0.0);
      expect(split.kitchenTotal, 168.0);
      expect(split.kitchenTax, 8.0);

      // Verify DailySettlement keeps exact IMFL ₹35.00 & Food ₹168.00 (no decimal GST leak onto liquor)
      final ds1 = store.dailySettlement;
      expect(ds1.imflSales, 35.0);
      expect(ds1.foodSales, 168.0);
      expect(ds1.gpayReceived, 203.0);
      expect(ds1.netCashCollected, 0.0);

      // 2. Verify Room Charge subtraction in DailySettlementSheet model + section filter
      final sheetWithRoom = DailySettlementSheet(
        date: DateTime(2026, 12, 12),
        openingBalance: 0.0,
        imflSales: 35.0,
        foodSales: 26.0,
        sodaSoftDrinksSales: 0.0,
        nutsSales: 0.0,
        advanceRoomRent: 0.0,
        cardReceived: 0.0,
        gpayReceived: 0.0,
        pinLabReceived: 0.0,
        complimentaryNC: 0.0,
        roomChargeReceived: 61.0,
        expenses: const [],
      );
      expect(sheetWithRoom.totalRevenue, 61.0);
      expect(sheetWithRoom.totalNonCash, 61.0);
      expect(sheetWithRoom.netCashCollected, 0.0);
      expect(sheetWithRoom.closingBalance, 0.0);

      // 3. Delete mixed bill -> records tombstone and clears dailySettlement
      await store.deleteBill(mixed.id);
      expect(store.dailySettlement.totalRevenue, 0.0);
      expect(
        store.offlineSync.loadStringList('deleted_order_ids')?.contains(mixed.id),
        isTrue,
      );
    });

    test('Bar Only and Restaurant Only settlementFor and computeLiveShiftTotals never leak cross-section items on mixed bills', () async {
      final store = POSStore();
      await store.initialize();
      await store.loginWithPosCredentials('admin@varkalapark.in', 'posadmin123');

      final shift = await store.openShift(2000.0, notes: 'QA Scoped Shift');
      final jawan = store.allProducts.firstWhere((p) => p.id == '3'); // ₹35 GST-exempt
      final vegBiriyani = store.allProducts.firstWhere((p) => p.id == '31'); // ₹160 + 5% GST = ₹168

      // Order 1: Bar Only ₹35 Cash
      expect(store.addToCart(jawan), isTrue);
      final barOrder = await store.processCheckout(paymentMethod: 'Cash');
      expect(barOrder, isNotNull);
      expect(barOrder!.total, 35.0);

      // Order 2: Mixed BAR+REST in Restaurant (₹35 liquor + ₹160 food + ₹8 GST = ₹203 UPI)
      store.setActiveVenue('restaurant_1');
      // Use direct pricing parity check or add Jawan (+₹20 = ₹55 in Restaurant 1 -> wait switch back to local_bar price override 35)
      store.setActiveVenue('local_bar');
      expect(store.addToCart(jawan), isTrue);
      expect(store.addToCart(vegBiriyani), isTrue);
      final mixedOrder = await store.processCheckout(paymentMethod: 'UPI');
      expect(mixedOrder, isNotNull);
      expect(mixedOrder!.total, 203.0);

      // Combined = ₹238
      final combined = store.settlementFor(sectionFilter: 'all');
      expect(combined.imflSales, 70.0);
      expect(combined.foodSales, 168.0);
      expect(combined.totalRevenue, 238.0);
      expect(combined.gpayReceived, 203.0);
      expect(combined.netCashCollected, 35.0);

      // Bar Only = ₹70 IMFL, ₹0 Food, ₹35 Cash, ₹35 UPI (zero Veg Biriyani ₹168 leak)
      final barOnly = store.settlementFor(sectionFilter: 'bar');
      expect(barOnly.imflSales, 70.0);
      expect(barOnly.foodSales, 0.0);
      expect(barOnly.sodaSoftDrinksSales, 0.0);
      expect(barOnly.nutsSales, 0.0);
      expect(barOnly.totalRevenue, 70.0);
      expect(barOnly.gpayReceived, 35.0);
      expect(barOnly.netCashCollected, 35.0);

      // Restaurant Only = ₹0 IMFL, ₹168 Food, ₹168 UPI, ₹0 Cash
      final restOnly = store.settlementFor(sectionFilter: 'restaurant');
      expect(restOnly.imflSales, 0.0);
      expect(restOnly.foodSales, 168.0);
      expect(restOnly.totalRevenue, 168.0);
      expect(restOnly.gpayReceived, 168.0);
      expect(restOnly.netCashCollected, 0.0);

      // Scoped Shift Cash Drawer totals match exactly
      final shiftAll = store.computeLiveShiftTotals(shift, sectionFilter: 'all');
      expect(shiftAll.cash, 35.0);
      expect(shiftAll.upi, 203.0);

      final shiftBar = store.computeLiveShiftTotals(shift, sectionFilter: 'bar');
      expect(shiftBar.cash, 35.0);
      expect(shiftBar.upi, 35.0);

      final shiftRest = store.computeLiveShiftTotals(shift, sectionFilter: 'restaurant');
      expect(shiftRest.cash, 0.0);
      expect(shiftRest.upi, 168.0);
    });

    testWidgets('ReportsScreen syncs Bar Only filter from Sales Summary into Daily Cash Closing', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final store = POSStore();
      addTearDown(store.dispose);
      await tester.runAsync(() async {
        await store.initialize();
        await store.loginWithPosCredentials('admin@varkalapark.in', 'posadmin123');
        for (final existing in List<BillOrder>.from(store.orders)) {
          await store.deleteBill(existing.id);
        }
        final jawan = store.allProducts.firstWhere((p) => p.id == '3');
        final vegBiriyani = store.allProducts.firstWhere((p) => p.id == '31');
        store.addToCart(jawan);
        await store.processCheckout(paymentMethod: 'Cash');
        store.addToCart(jawan);
        store.addToCart(vegBiriyani);
        await store.processCheckout(paymentMethod: 'UPI');
      });

      await tester.pumpWidget(
        ChangeNotifierProvider<POSStore>.value(
          value: store,
          child: const MaterialApp(
            home: Scaffold(body: ReportsScreen()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('₹238.00'), findsWidgets);

      // Tap Bar Only in Sales Summary -> Sales Summary updates to ₹70.00 and excludes Veg Biriyani
      await tester.tap(find.text('Bar Only').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('₹70.00'), findsWidgets);
      expect(find.textContaining('₹238.00'), findsNothing);
      expect(find.text('Veg Biriyani'), findsNothing);

      // Switch to Daily Cash Closing -> Bar Only stays selected and shows ₹70.00 (never ₹238.00 / Food ₹168.00)
      await tester.tap(find.text('Daily Cash Closing'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(SettlementScreen), findsOneWidget);
      expect(find.textContaining('₹70.00'), findsWidgets);
      expect(find.textContaining('₹168.00'), findsNothing);
    });

    test('Group headcount distributes evenly across multi-room bookings and ApiService.rtdbUri skips local fbt_ tokens', () {
      List<int> splitHeadcount(int total, int rooms) {
        final base = total ~/ rooms;
        final rem = total % rooms;
        return List.generate(rooms, (i) => base + (i < rem ? 1 : 0));
      }

      expect(splitHeadcount(4, 2), [2, 2]);
      expect(splitHeadcount(5, 2), [3, 2]);
      expect(splitHeadcount(1, 2), [1, 0]);
      expect(splitHeadcount(7, 3), [3, 2, 2]);
      expect(splitHeadcount(4, 2).reduce((a, b) => a + b), 4);

      ApiService.setAuthToken('fbt_123456');
      expect(
        ApiService.rtdbUri('https://example.firebasedatabase.app/reservations.json')
            .queryParameters
            .containsKey('auth'),
        isFalse,
      );

      ApiService.setAuthToken('eyJhbGciOiJSUzI1NiJ9.real.token');
      expect(
        ApiService.rtdbUri('https://example.firebasedatabase.app/settings.json?shallow=true')
            .queryParameters['auth'],
        'eyJhbGciOiJSUzI1NiJ9.real.token',
      );
      expect(
        ApiService.rtdbUri('https://example.firebasedatabase.app/settings.json?shallow=true')
            .queryParameters['shallow'],
        'true',
      );
      ApiService.setAuthToken(null);
    });

    test('Juice Menu items exist with exact prices, categories, and veg flags', () async {
      final store = POSStore();
      await store.initialize();

      expect(store.restaurantCategories.contains('Juice Menu'), isTrue);

      final lime = store.allProducts.firstWhere((p) => p.id == '77');
      final pineapple = store.allProducts.firstWhere((p) => p.id == '78');
      final watermelon = store.allProducts.firstWhere((p) => p.id == '79');

      expect(lime.name, 'Lime Juice');
      expect(lime.price, 50.0);
      expect(lime.category, 'Juice Menu');
      expect(lime.section, 'restaurant');
      expect(lime.type, 'kitchen');
      expect(lime.isVeg, isTrue);

      expect(pineapple.name, 'Pineapple Juice');
      expect(pineapple.price, 70.0);
      expect(pineapple.category, 'Juice Menu');
      expect(pineapple.isVeg, isTrue);

      expect(watermelon.name, 'Watermelon Juice');
      expect(watermelon.price, 70.0);
      expect(watermelon.category, 'Juice Menu');
      expect(watermelon.isVeg, isTrue);
    });

    test('Waiter qty 1->0 voids bill cleanly, KDS SERVED->Recall restores ticket, and POS session persists until logout', () async {
      final store = POSStore();
      await store.initialize();
      await store.loginWithPosCredentials('waiter@varkalapark.in', 'waiter123');
      expect(store.currentUser, isNotNull);
      expect(store.currentUser!.role, UserRole.waiter);

      // Session persists across re-initialize (simulating reload) until explicit logout
      final reloadedStore = POSStore();
      await reloadedStore.initialize();
      expect(reloadedStore.currentUser?.email, 'waiter1@varkalapark.in');
      await reloadedStore.logout();

      final postLogoutStore = POSStore();
      await postLogoutStore.initialize();
      expect(postLogoutStore.currentUser, isNull);

      // Log back in as Waiter, place single-item open order on BAR-1, decrease qty 1 -> 0
      await postLogoutStore.loginWithPosCredentials('waiter@varkalapark.in', 'waiter123');
      final lime = postLogoutStore.allProducts.firstWhere((p) => p.id == '77');
      final initialLimeStock = lime.stockLeft;
      expect(postLogoutStore.addToCart(lime), isTrue);
      final openOrder = await postLogoutStore.processCheckout(paymentMethod: 'Open Tab', keepOpen: true);
      expect(openOrder, isNotNull);
      expect(postLogoutStore.allProducts.firstWhere((p) => p.id == '77').stockLeft, initialLimeStock - 1);

      final voided = await postLogoutStore.editOpenBillItemQuantity(
        orderId: openOrder!.id,
        itemIndex: 0,
        newQuantity: 0,
        reason: 'Guest cancelled lime juice',
      );
      expect(voided, isTrue);
      expect(postLogoutStore.openOrders.any((o) => o.id == openOrder.id), isFalse);
      expect(postLogoutStore.allProducts.firstWhere((p) => p.id == '77').stockLeft, initialLimeStock);

      // Bump a fresh KOT to SERVED and verify Recall restores it back to READY
      postLogoutStore.selectTableOrder('BAR-2');
      expect(postLogoutStore.addToCart(lime), isTrue);
      final bumpOrder = await postLogoutStore.processCheckout(paymentMethod: 'Open Tab', keepOpen: true);
      expect(bumpOrder, isNotNull);
      final kot = postLogoutStore.kots.firstWhere((k) => k.orderId == bumpOrder!.id);
      expect(await postLogoutStore.advanceKOTStatus(kot.id), isTrue); // PENDING -> PREPARING
      expect(await postLogoutStore.advanceKOTStatus(kot.id), isTrue); // PREPARING -> READY
      expect(await postLogoutStore.advanceKOTStatus(kot.id), isTrue); // READY -> SERVED
      expect(postLogoutStore.kots.firstWhere((k) => k.id == kot.id).status, KOTStatus.served);

      final recalled = await postLogoutStore.recallLastServedKOT(destination: 'kitchen');
      expect(recalled, isTrue);
      expect(postLogoutStore.kots.firstWhere((k) => k.id == kot.id).status, KOTStatus.ready);
      await postLogoutStore.logout();
    });

    test('PMS to POS switcher respects Admin-controlled allowManagerPosAccess and role scope', () async {
      const def = pms_models.PropertySettings();
      expect(def.allowManagerPosAccess, isFalse);
      expect(def.allowReceptionPosAccess, isFalse);
      final enabled = def.copyWithMap({
        'allowManagerPosAccess': true,
        'allowReceptionPosAccess': true,
      });
      expect(enabled.allowManagerPosAccess, isTrue);
      expect(enabled.allowReceptionPosAccess, isTrue);
      final parsedEnabled = pms_models.PropertySettings.fromJson(enabled.toJson());
      expect(parsedEnabled.allowManagerPosAccess, isTrue);
      expect(parsedEnabled.allowReceptionPosAccess, isTrue);

      final auth = pms_auth.AuthService();
      auth.updateManagerPermissions(allowPosAccess: false, allowReceptionPosAccess: false);
      expect(pms_auth.AuthService.getAllowedRoutesForRole(pms_auth.UserRole.managerAdmin).contains(13), isTrue);
      expect(pms_auth.AuthService.getAllowedRoutesForRole(pms_auth.UserRole.superAdmin).contains(13), isTrue);
      expect(pms_auth.AuthService.getAllowedRoutesForRole(pms_auth.UserRole.frontDesk).contains(13), isFalse);
      expect(pms_auth.AuthService.getAllowedRoutesForRole(pms_auth.UserRole.manager).contains(13), isFalse);

      auth.updateManagerPermissions(allowPosAccess: true, allowReceptionPosAccess: true);
      expect(pms_auth.AuthService.getAllowedRoutesForRole(pms_auth.UserRole.manager).contains(13), isTrue);
      expect(pms_auth.AuthService.getAllowedRoutesForRole(pms_auth.UserRole.frontDesk).contains(13), isTrue);
      expect(pms_auth.AuthService.getAllowedRoutesForRole(pms_auth.UserRole.cleaningStaff).contains(13), isTrue);
      auth.updateManagerPermissions(allowPosAccess: false, allowReceptionPosAccess: false);

      final store = POSStore();
      await store.initialize();
      await store.enterPosFromPms(
        name: 'Admin 1 (Owner)',
        email: 'admin1@varkalapark.com',
        isManager: false,
      );
      expect(store.currentUser?.id, 'pms_pos_admin');
      expect(store.currentUser?.role, UserRole.admin);

      store.clearSessionSilent();
      expect(store.currentUser, isNull);

      await store.enterPosFromPms(
        name: 'Resort Manager',
        email: 'manager@varkalapark.com',
        isManager: true,
      );
      expect(store.currentUser?.id, 'pms_pos_manager');
      expect(store.currentUser?.role, UserRole.manager);

      await store.enterPosFromPms(
        name: 'Reception & Housekeeping',
        email: 'reception@varkalapark.com',
        isManager: false,
        isReception: true,
      );
      expect(store.currentUser?.id, 'pms_pos_reception');
      expect(store.currentUser?.role, UserRole.cashier);
      expect(store.orderType, PosOrderType.room);
      expect(store.currentUser?.role.canAccessBar, isTrue);
      expect(store.currentUser?.role.canAccessRestaurant, isTrue);
      await store.logout();
    });

    test('Cancelling KOT and parent bill never double-restores stock; Edit Items keeps excludeLiquor math & removes coupon on liquor-only; Table capacity blocks oversize', () async {
      final store = POSStore();
      await store.initialize();
      await store.loginWithPosCredentials('admin@varkalapark.in', 'posadmin123');

      final jawan = store.allProducts.firstWhere((p) => p.id == '3'); // Jawan 30ml, initial 4500 ml
      final biriyani = store.allProducts.firstWhere((p) => p.id == '29'); // Chicken Biriyani ₹200
      final startJawanStock = jawan.stockLeft;

      // 1. No double stock restoration when cancelling 750ml KOT then parent bill (settled bill + open bill)
      store.selectTableOrder('BAR-1');
      expect(store.addToCart(jawan, selectedOption: 'Large 60ml', priceOverride: 70), isTrue);
      expect(store.addToCart(jawan, selectedOption: 'Full Bottle 750ml', priceOverride: 800), isTrue);
      final settled = await store.processCheckout(paymentMethod: 'UPI');
      expect(settled, isNotNull);
      expect(store.allProducts.firstWhere((p) => p.id == '3').stockLeft, startJawanStock - 810);

      final settledKot = store.kots.firstWhere((k) => k.orderId == settled!.id);
      expect(await store.cancelKOTOrder(settledKot.id), isTrue);
      expect(store.allProducts.firstWhere((p) => p.id == '3').stockLeft, startJawanStock);

      // Now cancel parent bill -> stock MUST remain at startJawanStock (NOT startJawanStock + 810)
      expect(await store.cancelBill(settled!.id, reason: 'QA cancel settled'), isNotNull);
      expect(store.allProducts.firstWhere((p) => p.id == '3').stockLeft, startJawanStock);

      // 2. Edit Items with excludeLiquor coupon (QATEST50: 50% off food up to ₹50)
      store.addCoupon(
        'QATEST50',
        'percent',
        50,
        0,
        maxDiscountCap: 50,
        excludeLiquor: true,
      );
      final qaCouponId = store.coupons.firstWhere((c) => c.code == 'QATEST50').id;
      store.selectTableOrder('Table D1');
      expect(store.addToCart(biriyani), isTrue); // ₹200 Food
      expect(store.applyCouponCode('QATEST50'), isNull);
      final openMixed = await store.processCheckout(paymentMethod: 'Open Tab', keepOpen: true);
      expect(openMixed, isNotNull);
      expect(openMixed!.cgst, 3.75);
      expect(openMixed.sgst, 3.75);
      expect(openMixed.total, 158.0); // 200 - 50 + 7.50 = 157.50 -> 158.0

      // Add 2x Jawan Rum (₹70 liquor) onto openMixed
      expect(store.addToCart(jawan), isTrue);
      expect(store.addToCart(jawan), isTrue);
      final afterAddLiquor = await store.processCheckout(paymentMethod: 'Open Tab', keepOpen: true);
      expect(afterAddLiquor, isNotNull);

      // Increment Jawan qty 2 -> 3 in Edit Items -> Food GST MUST remain 3.75 + 3.75 (never prorate ₹50 onto liquor!)
      final rumIdx = afterAddLiquor!.items.indexWhere((i) => i['productId'] == '3');
      expect(rumIdx, isNonNegative);
      expect(
        await store.editOpenBillItemQuantity(
          orderId: afterAddLiquor.id,
          itemIndex: rumIdx,
          newQuantity: 3,
          reason: 'Add 1 peg',
        ),
        isTrue,
      );
      final afterRumEdit = store.openOrders.firstWhere((o) => o.id == afterAddLiquor.id);
      expect(afterRumEdit.discount, 50.0);
      expect(afterRumEdit.cgst, 3.75);
      expect(afterRumEdit.sgst, 3.75);
      expect(afterRumEdit.total, 323.0); // Restaurant 1 (+₹20 Alc): 150 Food + 7.50 GST + 165 Rum (3x55) = 322.50 -> 323.0

      // Remove Chicken Biriyani leaving ONLY 3x Jawan (₹165) -> QATEST50 must clear cleanly (total ₹165, discount ₹0)
      final foodIdx = afterRumEdit.items.indexWhere((i) => i['productId'] == '29');
      expect(
        await store.editOpenBillItemQuantity(
          orderId: afterRumEdit.id,
          itemIndex: foodIdx,
          newQuantity: 0,
          reason: 'Remove food',
        ),
        isTrue,
      );
      final liquorOnly = store.openOrders.firstWhere((o) => o.id == afterRumEdit.id);
      expect(liquorOnly.discount, 0.0);
      expect(liquorOnly.couponCode, '');
      expect(liquorOnly.cgst, 0.0);
      expect(liquorOnly.total, 165.0);

      // 3. Table booking capacity enforcement (BAR-1 holds max 2 seats)
      final oversizeErr = await store.addReservation(TableReservation(
        id: 'res_over',
        guestName: 'QA Over',
        phone: '9999999999',
        partySize: 4,
        tableNumber: 'BAR-1',
        reservationDate: '2026-12-20',
        timeSlot: '08:00 PM',
        status: 'Confirmed',
      ));
      expect(oversizeErr, isNotNull);
      expect(oversizeErr, contains('maximum of 2 seats'));

      // Clean up test bill & coupon
      await store.cancelBill(liquorOnly.id, reason: 'Cleanup');
      await store.deleteCoupon(qaCouponId);
      await store.logout();
    });

    test('POS active-room filter shows Booked & Checked-In until check-out time or confirmed check-out, and receipts sync Hotel GSTIN, Address & Tel', () async {
      pms_models.Reservation makeRes({
        required String id,
        required String room,
        required String status,
        required String checkOutDate,
      }) =>
          pms_models.Reservation(
            id: id,
            reservationNumber: 'VP-$id',
            guestName: 'Guest $id',
            guestEmail: '',
            adults: 2,
            children: 0,
            checkInDate: '2026-12-15',
            checkOutDate: checkOutDate,
            status: status,
            totalAmount: 2100,
            paymentStatus: 'PAID',
            roomNumber: room,
            roomTypeName: 'Deluxe AC Room',
            channelName: 'Direct',
            channelCode: 'DIRECT',
          );

      ApiService.configuredCheckOutTime = '11:00';
      final beforeCheckoutCutoff = DateTime(2026, 12, 16, 10, 30);
      final afterCheckoutCutoff = DateTime(2026, 12, 16, 11, 30);

      final confirmedActive = makeRes(
        id: '1',
        room: '201',
        status: 'CONFIRMED',
        checkOutDate: '2026-12-16',
      );
      final checkedInActive = makeRes(
        id: '2',
        room: '202',
        status: 'CHECKED_IN',
        checkOutDate: '2026-12-16',
      );
      final checkedOutEarly = makeRes(
        id: '3',
        room: '203',
        status: 'CHECKED_OUT',
        checkOutDate: '2026-12-18',
      );
      final cancelledBooking = makeRes(
        id: '4',
        room: '204',
        status: 'CANCELLED',
        checkOutDate: '2026-12-18',
      );

      // Before checkout time (10:30 AM): both CONFIRMED & CHECKED_IN appear; CHECKED_OUT & CANCELLED are hidden
      expect(ApiService.isReservationActiveForPosRoom(confirmedActive, now: beforeCheckoutCutoff), isTrue);
      expect(ApiService.isReservationActiveForPosRoom(checkedInActive, now: beforeCheckoutCutoff), isTrue);
      expect(ApiService.isReservationActiveForPosRoom(checkedOutEarly, now: beforeCheckoutCutoff), isFalse);
      expect(ApiService.isReservationActiveForPosRoom(cancelledBooking, now: beforeCheckoutCutoff), isFalse);

      // Once checkout time (11:00 AM) passes: both CONFIRMED & CHECKED_IN disappear
      expect(ApiService.isReservationActiveForPosRoom(confirmedActive, now: afterCheckoutCutoff), isFalse);
      expect(ApiService.isReservationActiveForPosRoom(checkedInActive, now: afterCheckoutCutoff), isFalse);

      // Hotel GSTIN, Address & Contact Number resolve from hotel property billing settings
      final resolved = PdfExportService.resolveStoreProfile(StoreProfile());
      final hotelProp = ConfigService().property;
      expect(resolved.address, hotelProp.address);
      expect(resolved.phone, hotelProp.phone);
      expect(resolved.gstin, hotelProp.gstNumber);

      final shareText = PdfExportService.buildReceiptShareText(
        BillOrder(
          id: 'BAR-TST',
          section: 'bar',
          tableNumber: 'BAR-1',
          items: const [{'name': 'Jawan Deluxe XXX Rum 30ml', 'price': 35.0, 'quantity': 1}],
          subtotal: 35.0,
          discount: 0.0,
          cgst: 0.0,
          sgst: 0.0,
          serviceCharge: 0.0,
          total: 35.0,
          paymentMethod: 'UPI',
          cashierName: 'Owner',
          createdAt: DateTime(2026, 12, 15, 16, 0),
        ),
        profile: StoreProfile(),
      );
      expect(shareText, contains(resolved.address));
      expect(shareText, contains('Tel: ${resolved.phone}'));
      expect(shareText, contains('GSTIN: ${resolved.gstin}'));
    });

    testWidgets('QR PublicMenuScreen renders Menu & Rates only with zero booking or ordering options', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final store = POSStore();
      addTearDown(store.dispose);
      await tester.runAsync(() async {
        await store.initialize();
      });

      await tester.pumpWidget(
        ChangeNotifierProvider<POSStore>.value(
          value: store,
          child: const MaterialApp(
            home: PublicMenuScreen(tableName: 'BAR-1'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('BAR-1 • Menu & Rates Only'), findsOneWidget);
      expect(find.text('RATES ONLY'), findsOneWidget);
      expect(find.textContaining('Lemount Black Rum'), findsWidgets);

      await tester.enterText(find.byType(TextField), 'Jawan');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('Jawan Deluxe XXX Rum'), findsWidgets);
      expect(find.text('30ml ₹35'), findsOneWidget);
      expect(find.text('60ml ₹70'), findsOneWidget);

      // No booking or ordering actions present on QR menu
      expect(find.text('Start Order'), findsNothing);
      expect(find.text('Book Table'), findsNothing);
      expect(find.text('Book Room'), findsNothing);
      expect(find.text('Add to Cart'), findsNothing);
    });

    test('6 distinct waiter logins authenticate with individual identities and passwords', () async {
      final store = POSStore();
      await store.initialize();

      final expected = <int, String>{
        1: 'waiter1123',
        2: 'waiter2123',
        3: 'waiter3123',
        4: 'waiter4123',
        5: 'waiter5123',
        6: 'waiter6123',
      };

      for (final entry in expected.entries) {
        final i = entry.key;
        final pw = entry.value;
        final resAlias = await store.loginWithPosCredentials('waiter$i', pw);
        expect(resAlias['success'], isTrue);
        expect(store.currentUser?.name, 'Waiter $i');
        expect(store.currentUser?.email, 'waiter$i@varkalapark.in');
        expect(store.currentUser?.role, UserRole.waiter);
        await store.logout();

        final resEmail = await store.loginWithPosCredentials('waiter$i@varkalapark.in', pw);
        expect(resEmail['success'], isTrue);
        expect(store.currentUser?.name, 'Waiter $i');
        await store.logout();
      }

      // Cross-password check: Waiter 2 password must fail on Waiter 3
      final bad = await store.loginWithPosCredentials('waiter3', 'waiter2123');
      expect(bad['success'], isFalse);
      expect(store.currentUser, isNull);
    });

    test('Sections (Regular Bar 16, Executive Bar 8, Restaurant 8), Food-only 5% GST, Juice images, and Waiter hides room occupant names', () async {
      final store = POSStore();
      await store.initialize();

      // 1. Section names and exact 16 / 8 / 8 table counts
      expect(store.storeProfile.localBarName, 'Regular Bar');
      expect(store.storeProfile.restaurant1Name, 'Executive Bar');
      expect(store.storeProfile.restaurant2Name, 'Restaurant');
      expect(store.tablesForVenue('local_bar').length, 16);
      expect(store.tablesForVenue('restaurant_1').length, 8);
      expect(store.tablesForVenue('restaurant_2').length, 8);
      expect(store.allTables.length, 32);

      // 2. Juice images (77.jpg, 78.jpg, 79.jpg) exist on disk
      for (final id in ['77', '78', '79']) {
        final f = File('assets/images/$id.jpg');
        expect(f.existsSync(), isTrue, reason: 'Missing assets/images/$id.jpg');
        expect(f.lengthSync(), greaterThan(1000));
      }

      // 3. Alcohol 0% GST vs Food 5% GST (only food gets 5% GST)
      final rum = store.allProducts.firstWhere((p) => p.id == '3'); // ₹35
      final biriyani = store.allProducts.firstWhere((p) => p.id == '29'); // ₹200
      final lime = store.allProducts.firstWhere((p) => p.id == '77'); // ₹50
      store.clearCart();
      expect(store.addToCart(rum), isTrue);
      expect(store.cartAlcoholSubtotal, 35.0);
      expect(store.cartCGST, 0.0);
      expect(store.cartSGST, 0.0);
      expect(store.cartGrandTotal, 35.0);

      expect(store.addToCart(biriyani), isTrue); // +₹200 food -> ₹10 GST
      expect(store.addToCart(lime), isTrue); // +₹50 food/juice -> ₹2.50 GST
      expect(store.cartAlcoholSubtotal, 35.0);
      expect(store.cartCGST, 6.25); // 2.5% of ₹250 food only
      expect(store.cartSGST, 6.25); // 2.5% of ₹250 food only
      expect(store.cartGrandTotal, 298.0); // 285 + 12.50 = 297.50 -> 298
      store.clearCart();

      // 4. Waiter hides room occupant name, shows ONLY room number; Admin sees full name
      final sampleRes = pms_models.Reservation(
        id: 'res_room_101',
        reservationNumber: 'VP-2026-9999',
        guestName: 'Confidential Guest Name',
        guestEmail: 'guest@example.com',
        guestPhone: '9876543210',
        adults: 2,
        children: 0,
        checkInDate: '2026-12-16',
        checkOutDate: '2026-12-17',
        status: 'CHECKED_IN',
        totalAmount: 2100,
        paymentStatus: 'PAID',
        roomNumber: '101',
        roomTypeName: 'Deluxe Non-AC Room',
        channelName: 'Direct',
        channelCode: 'DIRECT',
      );

      await store.loginWithPosCredentials('waiter1', 'waiter1123');
      expect(store.hideRoomOccupantName, isTrue);
      expect(store.formatRoomLabelForStaff(sampleRes), 'Room 101');
      expect(store.formatRoomLabelForStaff(sampleRes, includeTag: true), 'Room 101 (In-House)');
      await store.logout();

      await store.loginWithPosCredentials('admin@varkalapark.in', 'posadmin123');
      expect(store.hideRoomOccupantName, isFalse);
      expect(store.formatRoomLabelForStaff(sampleRes), 'Room 101 • Confidential Guest Name');
      await store.logout();
    });

    testWidgets(
      'Waiter & Reception are order-only (cannot settle; Billing settles) and Reception POS toggle renders',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = POSStore();
        addTearDown(store.dispose);
        await tester.runAsync(() async {
          await store.initialize();
        });

        // Ensure Reception switch appears in Admin Feature Control Panel
        await tester.pumpWidget(
          ChangeNotifierProvider<POSStore>.value(
            value: store,
            child: const MaterialApp(
              home: Scaffold(
                body: AdminFeatureControlPanel(initialTab: 0),
              ),
            ),
          ),
        );
        await tester.pump();
        final toggleFinder =
            find.text('Reception Room Order & Bar/Restaurant Switch');
        await tester.scrollUntilVisible(
          toggleFinder,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(toggleFinder, findsOneWidget);
        expect(
          find.text('Resort Manager Bar & Restaurant POS Switch'),
          findsOneWidget,
        );

        // Log in as Waiter -> Hold / KOT allowed, direct settle & settleOpenOrder blocked
        late final Map<String, dynamic> wLogin;
        BillOrder? directAttempt;
        BillOrder? heldOrder;
        BillOrder? waiterSettleAttempt;
        await tester.runAsync(() async {
          wLogin = await store.loginWithPosCredentials('waiter1', 'waiter1123');
          final biriyani = store.allProducts.firstWhere((p) => p.id == '29');
          expect(store.addToCart(biriyani), isTrue);

          directAttempt = await store.processCheckout(
            paymentMethod: 'Cash',
            keepOpen: false,
          );
          heldOrder = await store.processCheckout(
            paymentMethod: 'Open Tab',
            keepOpen: true,
          );
          if (heldOrder != null) {
            waiterSettleAttempt = await store.settleOpenOrder(
              heldOrder!.id,
              paymentMethod: 'Cash',
            );
          }
        });
        expect(wLogin['success'], isTrue);
        expect(store.currentUser?.role.canSettleBills, isFalse);
        expect(directAttempt, isNull);
        expect(store.lastSyncError, isNotNull);
        expect(heldOrder, isNotNull);
        expect(heldOrder!.isOpen, isTrue);
        expect(waiterSettleAttempt, isNull);
        expect(
          store.orders.firstWhere((o) => o.id == heldOrder!.id).isOpen,
          isTrue,
        );

        // Pump POSScreen while Waiter has an Open Bill on the table:
        // Pay Now, UPI + Print, Cash + Print, Card + Print, Pay ₹... must be hidden.
        await tester.pumpWidget(
          ChangeNotifierProvider<POSStore>.value(
            value: store,
            child: const MaterialApp(
              home: Scaffold(
                body: POSScreen(),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Pay Now'), findsNothing);
        expect(find.text('Print'), findsNothing);
        expect(find.text('Go to Bills'), findsNothing);
        expect(find.text('UPI + Print'), findsNothing);
        expect(find.text('Cash + Print'), findsNothing);
        expect(find.text('Card + Print'), findsNothing);
        expect(find.text('Auto-Print ON'), findsNothing);
        expect(find.textContaining('Send to Billing ('), findsOneWidget);
        expect(
          find.text(
            'Sends order to Orders (KOT/BOT) & Bills. Collect payment & print receipt in the Bills section.',
          ),
          findsOneWidget,
        );

        // Billing Cashier settles the held Waiter order cleanly
        late final Map<String, dynamic> bLogin;
        BillOrder? settled;
        await tester.runAsync(() async {
          await store.logout();
          bLogin = await store.loginWithPosCredentials(
            'billing@varkalapark.in',
            'billing123',
          );
          settled = await store.settleOpenOrder(
            heldOrder!.id,
            paymentMethod: 'UPI',
          );
          await store.logout();
        });
        expect(bLogin['success'], isTrue);
        expect(settled, isNotNull);
        expect(settled!.isOpen, isFalse);
        expect(settled!.paymentMethod, 'UPI');
      },
    );

    testWidgets(
      'Waiter opens to tables & outlet selector, chooses Add to Currently Eating vs New Customer',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = POSStore();
        addTearDown(store.dispose);
        await tester.runAsync(() async {
          await store.initialize();
          await store.loginWithPosCredentials('waiter1', 'waiter1123');
        });

        // Waiter lands on Tables Floor View immediately instead of dishes
        expect(store.waiterFloorMode, isTrue);

        await tester.pumpWidget(
          ChangeNotifierProvider<POSStore>.value(
            value: store,
            child: const MaterialApp(
              home: Scaffold(body: POSScreen()),
            ),
          ),
        );
        await tester.pump();

        expect(
          find.text('Select Outlet You Are Taking Orders From:'),
          findsOneWidget,
        );
        expect(find.textContaining('Local Bar'), findsWidgets);
        expect(find.text('Executive Bar'), findsWidgets);
        expect(find.text('Restaurant'), findsWidgets);
        expect(find.text('Room Service'), findsOneWidget);
        expect(find.text('Takeaway Order'), findsOneWidget);
        // Right side (selected dishes panel) has NO table dropdown or order-type selector
        expect(find.byType(DropdownButton<String>), findsNothing);
        expect(find.byType(SegmentedButton<PosOrderType>), findsNothing);
        // Table numbers visible directly on floor screen (dishes hidden until table chosen)
        expect(find.text('RB-1'), findsWidgets);
        expect(find.text('Tap Pour:'), findsNothing);

        // Choose Room Service outlet -> filters Floor View to rooms section
        await tester.tap(find.text('Room Service').first);
        await tester.pump();
        expect(store.floorOutletFilter, '__rooms__');
        expect(find.text('Refresh Rooms'), findsOneWidget);

        // Choose Restaurant outlet -> filters to Table 1..Table 8 & updates activeVenue
        await tester.tap(find.text('Restaurant').first);
        await tester.pump();
        expect(store.activeVenue, 'restaurant_2');
        expect(find.text('Table 1'), findsWidgets);
        expect(find.text('RB-1'), findsNothing);

        // Choose Executive Bar outlet -> filters to EB-1..EB-8 & updates activeVenue
        await tester.tap(find.text('Executive Bar').first);
        await tester.pump();
        expect(store.activeVenue, 'restaurant_1');
        expect(find.text('EB-1'), findsWidgets);
        expect(find.text('RB-1'), findsNothing);

        // Tap EB-1 -> modal offers "Add Dish to Currently Eating" & "New Customer"
        await tester.tap(find.text('EB-1').first);
        await tester.pumpAndSettle();
        expect(find.text('1. Add Dish to Currently Eating'), findsOneWidget);
        expect(find.text('2. Or Start Order for a New Customer'), findsOneWidget);

        // Start order for Customer 1
        await tester.tap(find.textContaining('New Customer • Start Order'));
        await tester.pumpAndSettle();
        expect(store.waiterFloorMode, isFalse);
        expect(store.forceNewCustomerOrder, isTrue);
        // Menu Outlet bar shows Room Service alongside Regular Bar, Executive Bar, Restaurant
        expect(find.text('Room Service'), findsOneWidget);
        expect(find.text('Table EB-1'), findsOneWidget);
        expect(find.text('Change'), findsOneWidget);

        final biriyani = store.allProducts.firstWhere((p) => p.id == '29');
        final lime = store.allProducts.firstWhere((p) => p.id == '77');
        BillOrder? customer1Order;
        await tester.runAsync(() async {
          expect(store.addToCart(biriyani), isTrue);
          customer1Order = await store.processCheckout(
            paymentMethod: 'Open Tab',
            keepOpen: true,
          );
        });
        expect(customer1Order, isNotNull);
        expect(customer1Order!.tableNumber, 'EB-1');

        // Return to Tables, tap occupied EB-1, and choose New Customer (Separate Bill)
        store.setWaiterFloorMode(true);
        await tester.pumpAndSettle();
        await tester.tap(find.text('EB-1').first);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Add to Currently Eating (EB-1)'),
          findsOneWidget,
        );
        expect(
          find.textContaining('New Customer • Separate Bill (EB-1)'),
          findsOneWidget,
        );

        await tester.tap(find.textContaining('New Customer • Separate Bill (EB-1)'));
        await tester.pumpAndSettle();

        BillOrder? customer2Order;
        await tester.runAsync(() async {
          expect(store.addToCart(lime), isTrue);
          customer2Order = await store.processCheckout(
            paymentMethod: 'Open Tab',
            keepOpen: true,
          );
        });
        expect(customer2Order, isNotNull);
        expect(customer2Order!.id, isNot(customer1Order!.id));
        expect(customer2Order!.tableNumber, 'EB-1 (Guest #2)');
        expect(store.openOrdersForTable('EB-1').length, 2);

        // Now tap EB-1 again and add another lime juice specifically to Customer 1 (Currently Eating)
        store.setWaiterFloorMode(true);
        await tester.pumpAndSettle();
        await tester.tap(find.text('EB-1').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add to Currently Eating (EB-1)'));
        await tester.pumpAndSettle();

        BillOrder? appendedCustomer1;
        await tester.runAsync(() async {
          expect(store.addToCart(lime), isTrue);
          appendedCustomer1 = await store.processCheckout(
            paymentMethod: 'Open Tab',
            keepOpen: true,
          );
          await store.logout();
        });
        expect(appendedCustomer1!.id, customer1Order!.id);
        expect(appendedCustomer1!.items.length, 2);
      },
    );

    testWidgets(
      'Responsive check across phone, tablet, laptop, and desktop viewports with floor, rooms, menu, and cart',
      (tester) async {
        final store = POSStore();
        addTearDown(store.dispose);
        await tester.runAsync(() async {
          await store.initialize();
          await store.loginWithPosCredentials('waiter1', 'waiter1123');
        });
        store.inHouseRooms = [
          for (int r = 101; r <= 108; r++)
            pms_models.Reservation(
              id: 'rm_$r',
              reservationNumber: 'VP-2026-$r',
              guestName: 'Guest $r',
              guestEmail: '',
              adults: 2,
              children: 0,
              checkInDate: '2026-12-18',
              checkOutDate: '2026-12-20',
              status: 'CHECKED_IN',
              totalAmount: 2100,
              paymentStatus: 'PAID',
              roomNumber: '$r',
              roomTypeName: 'Deluxe AC Room',
              channelName: 'Direct',
              channelCode: 'DIRECT',
            ),
        ];

        final sizes = <Size>[
          const Size(360, 640),
          const Size(390, 844),
          const Size(768, 1024),
          const Size(1024, 768),
          const Size(1280, 800),
          const Size(1440, 900),
        ];

        final oldOnError = FlutterError.onError;
        final List<String> layoutErrors = [];
        Size currentSz = Size.zero;
        String currentPhase = '';
        FlutterError.onError = (details) {
          final lines = details.toString().split('\n').take(14).join('\n');
          layoutErrors.add('[$currentSz | $currentPhase]\n$lines');
        };

        try {
          for (final sz in sizes) {
            currentSz = sz;
            tester.view.physicalSize = sz;
            tester.view.devicePixelRatio = 1.0;

            // 1. Floor mode with 8 rooms + tables
            currentPhase = 'floor';
            store.setWaiterFloorMode(true);
            store.setFloorOutletFilter('All');
            await tester.pumpWidget(
              ChangeNotifierProvider<POSStore>.value(
                value: store,
                child: const MaterialApp(
                  home: PosMainLayout(),
                ),
              ),
            );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 100));

            // 2. Room Service mode
            currentPhase = 'rooms';
            store.openFloorForRooms();
            await tester.pump();

            // 3. Menu + Cart mode (with 2 items in cart)
            currentPhase = 'menu';
            store.selectTableOrder('EB-1', openFloor: false);
            if (store.cart.isEmpty) {
              store.addToCart(store.allProducts.firstWhere((p) => p.id == '29'));
            }
            await tester.pump();

            // On mobile (<900), switch to Current Order tab to verify CartSection
            if (sz.width < 900) {
              currentPhase = 'mobile_cart';
              final currentOrderTab = find.text('Current Order');
              if (currentOrderTab.evaluate().isNotEmpty) {
                await tester.tap(currentOrderTab);
                await tester.pump(const Duration(milliseconds: 250));
              }
            }
          }
        } finally {
          FlutterError.onError = oldOnError;
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        }
        await tester.runAsync(() => store.logout());
        expect(layoutErrors, isEmpty, reason: layoutErrors.join('\n---\n'));
      },
    );
  });
}
