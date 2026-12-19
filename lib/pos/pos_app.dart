import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'models/models.dart';
import 'screens/billing_screen.dart';
import 'screens/crm_tables_screen.dart';
import 'screens/inventory_screen.dart';
import 'screens/kot_screen.dart';
import 'screens/pos_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/settlement_screen.dart';
import 'state/pos_store.dart';
import 'widgets/receipt_dialog.dart';

class PosTheme {
  static ThemeData get theme => ThemeData(
        brightness: Brightness.light,
        useMaterial3: true,
        fontFamily: 'Roboto',
        scaffoldBackgroundColor: const Color(0xFFF5F6F8),
        primaryColor: const Color(0xFFC62828),
        colorScheme: const ColorScheme.light(
          primary: Color(0xFFC62828), // Deep Crimson Red (high contrast)
          onPrimary: Colors.white,
          secondary: Color(0xFFFFC107), // Warm Golden Yellow (use with black text)
          onSecondary: Color(0xFF111827),
          surface: Colors.white,
          onSurface: Color(0xFF111827),
          surfaceContainerHighest: Color(0xFFECEFF4),
          outline: Color(0xFFCBD5E1),
        ),
        textTheme: const TextTheme(
          headlineLarge: TextStyle(color: Color(0xFF111827), fontSize: 28, fontWeight: FontWeight.w800),
          headlineMedium: TextStyle(color: Color(0xFF111827), fontSize: 24, fontWeight: FontWeight.w800),
          titleLarge: TextStyle(color: Color(0xFF111827), fontSize: 20, fontWeight: FontWeight.bold),
          titleMedium: TextStyle(color: Color(0xFF111827), fontSize: 17, fontWeight: FontWeight.w700),
          bodyLarge: TextStyle(color: Color(0xFF111827), fontSize: 16, fontWeight: FontWeight.w500),
          bodyMedium: TextStyle(color: Color(0xFF1F2937), fontSize: 15, fontWeight: FontWeight.w500),
          bodySmall: TextStyle(color: Color(0xFF374151), fontSize: 14),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Color(0xFF111827),
          elevation: 0,
          scrolledUnderElevation: 1,
          surfaceTintColor: Colors.white,
          iconTheme: IconThemeData(color: Color(0xFF111827), size: 26),
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 1,
          surfaceTintColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xFFCBD5E1), width: 1.5),
          ),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xFFCBD5E1), width: 1.5),
          ),
          titleTextStyle: const TextStyle(color: Color(0xFF111827), fontSize: 22, fontWeight: FontWeight.bold),
          contentTextStyle: const TextStyle(color: Color(0xFF1F2937), fontSize: 16),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          labelStyle: const TextStyle(color: Color(0xFF374151), fontSize: 16, fontWeight: FontWeight.w600),
          hintStyle: const TextStyle(color: Color(0xFF4B5563), fontSize: 15),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF94A3B8), width: 1.5),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFF94A3B8), width: 1.5),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFC62828), width: 2.2),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(0, 48),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 48),
            foregroundColor: const Color(0xFF111827),
            side: const BorderSide(color: Color(0xFF94A3B8), width: 1.5),
            textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        navigationRailTheme: const NavigationRailThemeData(
          backgroundColor: Colors.white,
          indicatorColor: Color(0xFFC62828),
          selectedIconTheme: IconThemeData(color: Colors.white, size: 28),
          unselectedIconTheme: IconThemeData(color: Color(0xFF374151), size: 26),
        ),
        segmentedButtonTheme: SegmentedButtonThemeData(
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size(0, 46)),
            textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            side: const WidgetStatePropertyAll(BorderSide(color: Color(0xFF94A3B8), width: 1.5)),
            backgroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return const Color(0xFFFFC107);
              }
              return Colors.white;
            }),
            foregroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return const Color(0xFF111827);
              }
              return const Color(0xFF1F2937);
            }),
          ),
        ),
        dividerTheme: const DividerThemeData(color: Color(0xFFCBD5E1), thickness: 1.2),
      );
}

class PosMainLayout extends StatelessWidget {
  final Future<void> Function()? onSignOut;
  final VoidCallback? onSwitchToPms;
  const PosMainLayout({super.key, this.onSignOut, this.onSwitchToPms});

  void _showNotificationsDialog(BuildContext context, POSStore store) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Notifications & Alerts'),
            TextButton(
              onPressed: () {
                store.markAllNotificationsRead();
                Navigator.pop(ctx);
              },
              child: const Text(
                'Mark All Read',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 520,
          height: 440,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (store.urgentStockAlertCount > 0) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: store.outOfStockProducts.isNotEmpty
                          ? const Color(0xFFFEF2F2)
                          : const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: store.outOfStockProducts.isNotEmpty
                            ? const Color(0xFFC62828)
                            : const Color(0xFFD97706),
                        width: 1.5,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'IMMINENT STOCK ALERTS (${store.urgentStockAlertCount})',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w900,
                                color: store.outOfStockProducts.isNotEmpty
                                    ? const Color(0xFFB91C1C)
                                    : const Color(0xFFB45309),
                              ),
                            ),
                            if (store.currentUser?.role.canViewStock == true &&
                                store.storeProfile.inventoryEnabled)
                              TextButton.icon(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  store.setNavKey('stock');
                                },
                                icon: const Icon(Icons.inventory_2, size: 15),
                                label: const Text('Stock & AI Scan',
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800)),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ...[
                          ...store.outOfStockProducts.map((p) => (
                                '${p.name} — OUT OF STOCK (0 ${p.unit})',
                                const Color(0xFFB91C1C),
                              )),
                          ...store.lowStockProducts.map((p) => (
                                '${p.name} — CRITICAL LOW (${p.stockLeft} ${p.unit} / Alert ≤ ${p.effectiveReorderThreshold})',
                                const Color(0xFFC2410C),
                              )),
                          ...store.approachingLowStockProducts.map((p) => (
                                '${p.name} — Running Low Soon (${p.stockLeft} ${p.unit})',
                                const Color(0xFFB45309),
                              )),
                          ...store.lowRawMaterials.map((r) => (
                                '${r.name} (Raw) — ${r.currentStock.toStringAsFixed(1)} ${r.unit} left',
                                const Color(0xFFC2410C),
                              )),
                        ].take(10).map((row) => Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Row(
                                children: [
                                  Icon(Icons.warning_amber_rounded,
                                      size: 16, color: row.$2),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      row.$1,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: row.$2,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (store.notifications.isEmpty && store.urgentStockAlertCount == 0)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: Text(
                        'No alerts right now.',
                        style: TextStyle(color: Color(0xFF4B5563), fontSize: 16),
                      ),
                    ),
                  )
                else
                  ...store.notifications.take(15).map((n) {
                    return Column(
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            backgroundColor: n.type == 'low_stock'
                                ? const Color(0xFFFEE2E2)
                                : const Color(0xFFFEF3C7),
                            child: Icon(
                              n.type == 'low_stock'
                                  ? Icons.warning_amber_rounded
                                  : n.type == 'ai_reorder'
                                      ? Icons.auto_awesome
                                      : Icons.notifications_active,
                              color: n.type == 'low_stock'
                                  ? const Color(0xFFC62828)
                                  : const Color(0xFFB45309),
                            ),
                          ),
                          title: Text(
                            n.title,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: Color(0xFF111827),
                            ),
                          ),
                          subtitle: Text(
                            '${n.body}\n${DateFormat('hh:mm a').format(n.createdAt)}',
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xFF374151),
                            ),
                          ),
                        ),
                        const Divider(height: 8),
                      ],
                    );
                  }),
              ],
            ),
          ),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFC62828),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _showOpenTablesDialog(
      BuildContext context, POSStore store, List<BillOrder> openOrders) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Unpaid Open Tables (${openOrders.length})'),
        content: SizedBox(
          width: 500,
          height: 360,
          child: openOrders.isEmpty
              ? const Center(
                  child: Text(
                    'All tables are settled. No open bills right now.',
                    style: TextStyle(color: Color(0xFF4B5563), fontSize: 16),
                  ),
                )
              : ListView.separated(
                  itemCount: openOrders.length,
                  separatorBuilder: (_, _) => const Divider(),
                  itemBuilder: (_, i) {
                    final o = openOrders[i];
                    final itemQty = o.items.fold<int>(
                        0, (s, it) => s + ((it['quantity'] as num?)?.toInt() ?? 1));
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                          vertical: 6, horizontal: 4),
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFFEF3C7),
                        child: Icon(Icons.table_restaurant,
                            color: Color(0xFFB45309)),
                      ),
                      title: Text(
                        '${o.tableNumber} • ₹${o.total.toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                          color: Color(0xFF111827),
                        ),
                      ),
                      subtitle: Text(
                        'Bill ${o.id} • $itemQty item(s) • ${DateFormat('hh:mm a').format(o.createdAt)}',
                        style: const TextStyle(
                          fontSize: 14,
                          color: Color(0xFF374151),
                        ),
                      ),
                      trailing: Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: () {
                              Navigator.pop(ctx);
                              store.setActiveSection(o.section);
                              store.setTable(o.tableNumber);
                              store.setNavKey(o.section == 'bar' ? 'bar' : 'restaurant');
                            },
                            child: const Text('+ Add Items'),
                          ),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFFFC107),
                              foregroundColor: const Color(0xFF111827),
                            ),
                            onPressed: () {
                              Navigator.pop(ctx);
                              ReceiptPreviewDialog.show(context, o);
                            },
                            child: const Text('Bill / Pay'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFC62828),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    final user = store.currentUser!;
    final isBar = store.activeSection == 'bar';
    final width = MediaQuery.of(context).size.width;
    final isMobile = width < 760;
    final isCompact = width < 1260;

    final profile = store.storeProfile;
    final visibleOpenOrders = store.openOrders
        .where((o) =>
            (user.role.canAccessBar && o.section == 'bar') ||
            (user.role.canAccessRestaurant && o.section == 'restaurant'))
        .toList();
    final List<({String key, Widget page, NavigationRailDestination dest})>
        navItems = [
      if (user.role.canTakeOrders) ...[
        if (profile.barBillingEnabled && user.role.canAccessBar)
          (
            key: 'bar',
            page: const POSScreen(),
            dest: const NavigationRailDestination(
              icon: Icon(Icons.local_bar_outlined),
              selectedIcon: Icon(Icons.local_bar, color: Colors.white),
              label: Text('Bar Drinks'),
            ),
          ),
        if (profile.kitchenBillingEnabled && user.role.canAccessRestaurant)
          (
            key: 'restaurant',
            page: const POSScreen(),
            dest: const NavigationRailDestination(
              icon: Icon(Icons.restaurant_outlined),
              selectedIcon: Icon(Icons.restaurant, color: Colors.white),
              label: Text('Food Menu'),
            ),
          ),
        if ((!profile.barBillingEnabled || !user.role.canAccessBar) &&
            (!profile.kitchenBillingEnabled || !user.role.canAccessRestaurant))
          (
            key: 'paused',
            page: const POSScreen(),
            dest: const NavigationRailDestination(
              icon: Icon(Icons.pause_circle_outline),
              selectedIcon: Icon(Icons.pause_circle, color: Colors.white),
              label: Text('POS Paused'),
            ),
          ),
        if (user.role.canSettleBills && profile.billingHistoryEnabled)
          (
            key: 'bills',
            page: const BillingScreen(),
            dest: const NavigationRailDestination(
              icon: Icon(Icons.receipt_outlined),
              selectedIcon: Icon(Icons.receipt, color: Colors.white),
              label: Text('Bills'),
            ),
          ),
      ],
      if (profile.kdsEnabled)
        (
          key: 'orders',
          page: const KOTScreen(),
          dest: NavigationRailDestination(
            icon: Badge(
              isLabelVisible: store.activeKotsCount > 0,
              backgroundColor: const Color(0xFFC62828),
              textColor: Colors.white,
              label: Text('${store.activeKotsCount}'),
              child: const Icon(Icons.kitchen_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: store.activeKotsCount > 0,
              backgroundColor: const Color(0xFFFFC107),
              textColor: const Color(0xFF111827),
              label: Text('${store.activeKotsCount}'),
              child: const Icon(Icons.kitchen, color: Colors.white),
            ),
            label: const Text('Orders'),
          ),
        ),
      if (user.role.canViewStock && profile.inventoryEnabled)
        (
          key: 'stock',
          page: const InventoryScreen(),
          dest: const NavigationRailDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2, color: Colors.white),
            label: Text('Stock'),
          ),
        ),
      if (user.role.canTakeOrders && profile.reservationsCrmEnabled)
        (
          key: 'tables',
          page: const CrmTablesScreen(),
          dest: const NavigationRailDestination(
            icon: Icon(Icons.table_bar_outlined),
            selectedIcon: Icon(Icons.table_bar, color: Colors.white),
            label: Text('Tables & Guests'),
          ),
        ),
      if (user.role.canViewAnalytics && profile.posReportsEnabled)
        (
          key: 'reports',
          page: const ReportsScreen(),
          dest: const NavigationRailDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart, color: Colors.white),
            label: Text('Daily Sales'),
          ),
        ),
      if (user.role.canManageSettings)
        (
          key: 'settings',
          page: const SettingsScreen(),
          dest: const NavigationRailDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings, color: Colors.white),
            label: Text('Settings'),
          ),
        ),
    ];

    int safeIndex = navItems.indexWhere((e) => e.key == store.activeNavKey);
    if (safeIndex < 0) {
      safeIndex = navItems.isEmpty
          ? 0
          : store.navIndex.clamp(0, navItems.length - 1);
    }

    void onSelectNav(int idx) {
      if (idx < 0 || idx >= navItems.length) return;
      final selectedKey = navItems[idx].key;
      if (selectedKey == 'bar') {
        store.setActiveSection('bar');
        store.setWaiterFloorMode(false);
      } else if (selectedKey == 'restaurant') {
        store.setActiveSection('restaurant');
        store.setWaiterFloorMode(false);
      }
      store.setNavKey(selectedKey);
      store.setNavIndex(idx);
    }

    return Theme(
      data: PosTheme.theme,
      child: Scaffold(
      drawer: isMobile
          ? Drawer(
              backgroundColor: Colors.white,
              child: SafeArea(
                child: Column(
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      color: const Color(0xFFC62828),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            store.storeProfile.hotelName,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${user.name} (${user.role.label})',
                            style: const TextStyle(
                              color: Color(0xFFFEF3C7),
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: navItems.length,
                        itemBuilder: (ctx, idx) {
                          final item = navItems[idx];
                          final selected = idx == safeIndex;
                          return ListTile(
                            selected: selected,
                            selectedTileColor: const Color(0xFFFEE2E2),
                            leading: selected
                                ? item.dest.selectedIcon
                                : item.dest.icon,
                            title: DefaultTextStyle(
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: selected
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: selected
                                    ? const Color(0xFFC62828)
                                    : const Color(0xFF111827),
                              ),
                              child: item.dest.label,
                            ),
                            onTap: () {
                              Navigator.pop(ctx);
                              onSelectNav(idx);
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF111827),
        toolbarHeight: 68,
        titleSpacing: isMobile ? 10 : null,
        elevation: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1.5),
          child: Container(height: 1.5, color: const Color(0xFFCBD5E1)),
        ),
        title: Row(
          children: [
            Container(
              padding: EdgeInsets.all(isMobile ? 5 : 8),
              decoration: BoxDecoration(
                color: isBar ? const Color(0xFFFFC107) : const Color(0xFFC62828),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                isBar ? Icons.local_bar : Icons.restaurant,
                color: isBar ? const Color(0xFF111827) : Colors.white,
                size: isMobile ? 17 : 22,
              ),
            ),
            SizedBox(width: isMobile ? 6 : 10),
            Expanded(
              child: Text(
                isMobile
                    ? (width < 460 ? 'VPI POS' : 'Varkala Park POS')
                    : (isCompact ? 'Hotel Varkala Park' : store.storeProfile.hotelName),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: isMobile ? 13.5 : (isCompact ? 16 : 19),
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF111827),
                ),
              ),
            ),
            if (!isCompact) ...[
              const SizedBox(width: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: isBar
                      ? const Color(0xFFFEF3C7)
                      : const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isBar
                        ? const Color(0xFFB45309)
                        : const Color(0xFFC62828),
                    width: 1.5,
                  ),
                ),
                child: Text(
                  isBar ? 'BAR COUNTER' : 'RESTAURANT',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: isBar
                        ? const Color(0xFF92400E)
                        : const Color(0xFFB91C1C),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: const Color(0xFF15803D),
                    width: 1.2,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.check_circle_outline,
                      size: 15,
                      color: Color(0xFF15803D),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      store.firebase.isConnected ? 'Live Sync On' : 'POS Ready',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF15803D),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        actions: [
        if (user.role.canSettleBills && store.storeProfile.cashDrawerEnabled)
          Padding(
            padding: EdgeInsets.only(right: isMobile ? 4 : 6),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: store.activeShift != null
                    ? const Color(0xFF15803D)
                    : const Color(0xFFC2410C),
                backgroundColor: store.activeShift != null
                    ? const Color(0xFFDCFCE7)
                    : const Color(0xFFFFEDD5),
                side: BorderSide(
                  color: store.activeShift != null
                      ? const Color(0xFF15803D)
                      : const Color(0xFFC2410C),
                ),
                minimumSize: Size(0, isMobile ? 36 : 40),
                padding: EdgeInsets.symmetric(
                    horizontal: isMobile ? 7 : 10, vertical: 4),
              ),
              icon: Icon(Icons.point_of_sale, size: isMobile ? 15 : 17),
              label: Text(
                isMobile
                    ? (store.activeShift != null ? 'Shift' : 'Open')
                    : (store.activeShift != null
                        ? 'Shift Open'
                        : 'Open Drawer'),
                style: TextStyle(
                    fontSize: isMobile ? 11.5 : 12.5,
                    fontWeight: FontWeight.w800),
              ),
              onPressed: () => SettlementScreen.showShiftDrawerDialog(context),
            ),
          ),
        if (visibleOpenOrders.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(right: isMobile ? 4 : 6),
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFFC107),
                  foregroundColor: const Color(0xFF111827),
                  minimumSize: Size(0, isMobile ? 36 : 40),
                  padding: EdgeInsets.symmetric(
                      horizontal: isMobile ? 7 : 10, vertical: 4),
                ),
                icon: Icon(Icons.table_restaurant, size: isMobile ? 15 : 18),
                label: Text(
                  isMobile
                      ? '${visibleOpenOrders.length}'
                      : '${visibleOpenOrders.length} Open',
                  style: TextStyle(
                      fontSize: isMobile ? 12 : 13, fontWeight: FontWeight.w800),
                ),
                onPressed: () =>
                    _showOpenTablesDialog(context, store, visibleOpenOrders),
              ),
            ),
          if (store.urgentStockAlertCount > 0 && !isMobile)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: store.outOfStockProducts.isNotEmpty
                      ? const Color(0xFFC62828)
                      : const Color(0xFFD97706),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 38),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
                icon: const Icon(Icons.warning_amber_rounded, size: 17),
                label: Text(
                  store.outOfStockProducts.isNotEmpty
                      ? 'OUT/LOW STOCK (${store.urgentStockAlertCount})'
                      : 'LOW STOCK (${store.urgentStockAlertCount})',
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w800),
                ),
                onPressed: () => _showNotificationsDialog(context, store),
              ),
            ),
          Stack(
            alignment: Alignment.center,
            children: [
              IconButton(
                icon: Icon(
                  store.urgentStockAlertCount > 0
                      ? Icons.notifications_active
                      : Icons.notifications_outlined,
                  size: 26,
                  color: store.urgentStockAlertCount > 0
                      ? const Color(0xFFC62828)
                      : const Color(0xFF111827),
                ),
                tooltip: 'Alerts (${store.urgentStockAlertCount} stock alerts)',
                onPressed: () => _showNotificationsDialog(context, store),
              ),
              if (store.unreadNotifications > 0 ||
                  store.urgentStockAlertCount > 0)
                Positioned(
                  right: 6,
                  top: 6,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(
                      color: Color(0xFFC62828),
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${store.unreadNotifications > 0 ? store.unreadNotifications : store.urgentStockAlertCount}',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (!isMobile) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFF3F4F6),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFCBD5E1)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.person, size: 17, color: Color(0xFFC62828)),
                  const SizedBox(width: 5),
                  Text(
                    isCompact
                        ? user.role.label
                        : '${user.name} (${user.role.label})',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF111827),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(width: 4),
          if (onSwitchToPms != null) ...[
            isMobile
                ? IconButton(
                    tooltip: 'Switch to Hotel PMS',
                    style: IconButton.styleFrom(
                      foregroundColor: const Color(0xFF1E3A8A),
                      backgroundColor: const Color(0xFFEFF6FF),
                      side: const BorderSide(color: Color(0xFF93C5FD), width: 1.2),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.hotel_outlined, size: 18),
                    onPressed: onSwitchToPms,
                  )
                : OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 40),
                      foregroundColor: const Color(0xFF1E3A8A),
                      backgroundColor: const Color(0xFFEFF6FF),
                      side: const BorderSide(color: Color(0xFF93C5FD), width: 1.2),
                      padding: EdgeInsets.symmetric(
                          horizontal: isCompact ? 8 : 10, vertical: 6),
                    ),
                    icon: const Icon(Icons.hotel_outlined, size: 17),
                    label: Text(
                      isCompact ? 'PMS' : 'Hotel PMS',
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    onPressed: onSwitchToPms,
                  ),
            const SizedBox(width: 4),
          ],
          isMobile
              ? IconButton(
                  tooltip: 'Sign Out',
                  style: IconButton.styleFrom(
                    foregroundColor: const Color(0xFFB91C1C),
                    side: const BorderSide(color: Color(0xFFC62828), width: 1.5),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.logout, size: 18),
                  onPressed: () => onSignOut != null ? onSignOut!() : store.logout(),
                )
              : OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    foregroundColor: const Color(0xFFB91C1C),
                    side: const BorderSide(color: Color(0xFFC62828), width: 1.5),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  icon: const Icon(Icons.logout, size: 17),
                  label: const Text('Sign Out', style: TextStyle(fontSize: 13)),
                  onPressed: () => onSignOut != null ? onSignOut!() : store.logout(),
                ),
          const SizedBox(width: 6),
        ],
      ),
      body: isMobile
          ? navItems[safeIndex].page
          : Row(
              children: [
                NavigationRail(
                  minWidth: isCompact ? 80 : 108,
                  backgroundColor: Colors.white,
                  indicatorColor: const Color(0xFFC62828),
                  selectedIndex: safeIndex,
                  onDestinationSelected: onSelectNav,
                  selectedIconTheme:
                      const IconThemeData(color: Colors.white, size: 28),
                  selectedLabelTextStyle: const TextStyle(
                    color: Color(0xFFB71C1C),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                  unselectedIconTheme:
                      const IconThemeData(color: Color(0xFF374151), size: 26),
                  unselectedLabelTextStyle: const TextStyle(
                    color: Color(0xFF1F2937),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                  labelType: NavigationRailLabelType.all,
                  destinations: navItems.map((e) => e.dest).toList(),
                ),
                const VerticalDivider(
                  thickness: 1.5,
                  width: 1.5,
                  color: Color(0xFFCBD5E1),
                ),
                Expanded(child: navItems[safeIndex].page),
              ],
            ),
      ),
    );
  }
}
