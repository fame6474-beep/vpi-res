import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/audit_service.dart';
import '../../services/auth_service.dart';
import '../../services/config_service.dart';
import '../models/models.dart';
import '../state/pos_store.dart';

/// Shared Admin ON/OFF Control Center for every POS feature, Hotel PMS module,
/// menu category, and individual dish / bar drink.
class AdminFeatureControlPanel extends StatefulWidget {
  final bool isModal;
  final int initialTab;

  const AdminFeatureControlPanel({
    super.key,
    this.isModal = false,
    this.initialTab = 0,
  });

  static Future<void> showModal(BuildContext context, {int initialTab = 0}) {
    return showDialog(
      context: context,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 940, maxHeight: 740),
          child: AdminFeatureControlPanel(
            isModal: true,
            initialTab: initialTab,
          ),
        ),
      ),
    );
  }

  @override
  State<AdminFeatureControlPanel> createState() =>
      _AdminFeatureControlPanelState();
}

class _AdminFeatureControlPanelState extends State<AdminFeatureControlPanel>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  String _dishQuery = '';
  String _dishSection = 'all'; // 'all' | 'restaurant' | 'bar'
  String _dishStatus = 'all'; // 'all' | 'on' | 'off'

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(
      length: 4,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 3),
    );
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Widget _buildSectionHeader({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    List<Widget> actions = const [],
  }) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 8,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF111827),
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF475569),
                  ),
                ),
              ],
            ),
          ],
        ),
        if (actions.isNotEmpty) Wrap(spacing: 8, runSpacing: 6, children: actions),
      ],
    );
  }

  Widget _buildSwitchCard({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
    Color activeColor = const Color(0xFF15803D),
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: value ? const Color(0xFFF0FDF4) : const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: value ? const Color(0xFF86EFAC) : const Color(0xFFFCA5A5),
          width: 1.2,
        ),
      ),
      child: SwitchListTile(
        dense: true,
        value: value,
        activeThumbColor: activeColor,
        title: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF111827),
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: value
                    ? const Color(0xFFDCFCE7)
                    : const Color(0xFFFEE2E2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                value ? 'ON' : 'OFF',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  color: value
                      ? const Color(0xFF166534)
                      : const Color(0xFFB91C1C),
                ),
              ),
            ),
          ],
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(fontSize: 12, color: Color(0xFF334155)),
        ),
        onChanged: onChanged,
      ),
    );
  }

  Future<void> _setPortalPosSwitch({
    required bool isReception,
    required bool enabled,
  }) async {
    final cfg = ConfigService();
    final auth = AuthService();
    if (isReception) {
      auth.updateManagerPermissions(allowReceptionPosAccess: enabled);
      await cfg.updateSettings({'allowReceptionPosAccess': enabled});
      await AuditService().logEvent(
        actor: '${auth.currentUser.name} (${auth.currentUser.roleCode})',
        action: enabled
            ? 'RECEPTION_POS_ACCESS_ENABLED'
            : 'RECEPTION_POS_ACCESS_DISABLED',
        entity: 'Reception Portal Permissions',
        desc: enabled
            ? 'Admin enabled Reception switching to Bar & Restaurant POS for room orders.'
            : 'Admin disabled Reception switching to Bar & Restaurant POS.',
        category: 'SECURITY',
      );
    } else {
      auth.updateManagerPermissions(allowPosAccess: enabled);
      await cfg.updateSettings({'allowManagerPosAccess': enabled});
      await AuditService().logEvent(
        actor: '${auth.currentUser.name} (${auth.currentUser.roleCode})',
        action: enabled
            ? 'MANAGER_POS_ACCESS_ENABLED'
            : 'MANAGER_POS_ACCESS_DISABLED',
        entity: 'Manager Portal Permissions',
        desc: enabled
            ? 'Admin enabled Resort Manager switching to Bar & Restaurant POS.'
            : 'Admin disabled Resort Manager switching to Bar & Restaurant POS.',
        category: 'SECURITY',
      );
    }
  }

  Widget _buildPosFeaturesTab(POSStore store) {
    final p = store.storeProfile;
    final items = <(String, String, bool, StoreProfile Function(bool))>[
      (
        'Kitchen / Restaurant Food Billing',
        'Food Menu ordering, Kitchen counter & restaurant bills',
        p.kitchenBillingEnabled,
        (v) => p.copyWith(kitchenBillingEnabled: v),
      ),
      (
        'Bar Drinks & Liquor Counter',
        'Bar Drinks menu, 30/60/90ml & 750ml bottle billing',
        p.barBillingEnabled,
        (v) => p.copyWith(barBillingEnabled: v),
      ),
      (
        'Dine-In Tables & Floor Map',
        'Floor Map view, Table order mode, Shift/Merge tables & table QRs',
        p.tableServiceEnabled,
        (v) => p.copyWith(tableServiceEnabled: v),
      ),
      (
        'Hotel Room Charge Integration',
        'Room order mode & posting Bar/Kitchen bills onto checked-in rooms',
        p.roomChargeEnabled,
        (v) => p.copyWith(roomChargeEnabled: v),
      ),
      (
        'Takeaway & Parcel Orders',
        'Takeaway order mode for counter parcel pickup',
        p.takeawayEnabled,
        (v) => p.copyWith(takeawayEnabled: v),
      ),
      (
        'Live Kitchen / Bar Display (KDS / BDS)',
        'Orders screen with KOT/BOT prep queue, hold/fire & item bump',
        p.kdsEnabled,
        (v) => p.copyWith(kdsEnabled: v),
      ),
      (
        'Bills & Receipt History',
        'Bills screen with history, CSV export & re-printing',
        p.billingHistoryEnabled,
        (v) => p.copyWith(billingHistoryEnabled: v),
      ),
      (
        'Stock & Inventory Management',
        'Stock Register, Low-Stock alerts & adjustment logs',
        p.inventoryEnabled,
        (v) => p.copyWith(inventoryEnabled: v),
      ),
      (
        'AI Stock-Up & Invoice Scanner',
        'AI camera/photo invoice scan & automated inventory update',
        p.aiStockScanEnabled,
        (v) => p.copyWith(aiStockScanEnabled: v),
      ),
      (
        'Suppliers, Purchase Orders & PO Receiving',
        'Suppliers & Orders tab inside Stock Register',
        p.suppliersPoEnabled,
        (v) => p.copyWith(suppliersPoEnabled: v),
      ),
      (
        'Tables, Bookings, QR Posters & Guest CRM',
        'Tables & Guests navigation tab, QR generator & table reservations',
        p.reservationsCrmEnabled,
        (v) => p.copyWith(reservationsCrmEnabled: v),
      ),
      (
        'Cash Drawer Shift Open / Close & Z-Report',
        'Top bar Open/Close Drawer button & blind closing cash reconciliation',
        p.cashDrawerEnabled,
        (v) => p.copyWith(cashDrawerEnabled: v),
      ),
      (
        'POS Daily Sales & Analytics Reports',
        'Daily Sales tab with item COGS, staff breakdown & category sales',
        p.posReportsEnabled,
        (v) => p.copyWith(posReportsEnabled: v),
      ),
      (
        'Coupons, Manager Discounts & 100% Comp',
        'Promo codes, Manager %/₹ discount & complimentary bill options',
        p.discountsEnabled,
        (v) => p.copyWith(discountsEnabled: v),
      ),
      (
        'Manual Happy Hour Override',
        'One-click Happy Hour discount chip on Bar Counter toolbar',
        p.happyHourOverrideEnabled,
        (v) => p.copyWith(happyHourOverrideEnabled: v),
      ),
      (
        'Refunds & Bill Cancellations',
        'Partial/full Refund & Cancel Bill buttons in Billing History',
        p.refundsEnabled,
        (v) => p.copyWith(refundsEnabled: v),
      ),
      (
        'Email & SMS Receipt Sharing',
        'Share customer receipts via Email or SMS from Bill Preview',
        p.receiptSharingEnabled,
        (v) => p.copyWith(receiptSharingEnabled: v),
      ),
    ];

    final cfg = ConfigService();

    Widget buildPortalSwitchCards() {
      return ListenableBuilder(
        listenable: cfg,
        builder: (context, _) {
          final s = cfg.property;
          return Column(
            children: [
              _buildSwitchCard(
                title: 'Reception Room Order & Bar/Restaurant Switch',
                subtitle:
                    'Allow Reception & Housekeeping to switch into Bar & Restaurant POS to take room service orders (Admin-controlled).',
                value: s.allowReceptionPosAccess,
                activeColor: const Color(0xFF0F766E),
                onChanged: (v) =>
                    _setPortalPosSwitch(isReception: true, enabled: v),
              ),
              _buildSwitchCard(
                title: 'Resort Manager Bar & Restaurant POS Switch',
                subtitle:
                    'Allow Resort Manager to switch into Bar & Restaurant POS without signing out (Admin-controlled).',
                value: s.allowManagerPosAccess,
                activeColor: const Color(0xFF1D4ED8),
                onChanged: (v) =>
                    _setPortalPosSwitch(isReception: false, enabled: v),
              ),
            ],
          );
        },
      );
    }

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _buildSectionHeader(
          icon: Icons.power_settings_new,
          color: const Color(0xFFC62828),
          title: 'POS Feature & Module Switches',
          subtitle: 'Turn any POS station feature, tab, or action ON or OFF immediately.',
          actions: [
            OutlinedButton.icon(
              onPressed: () => store.updateStoreProfile(
                p.copyWith(
                  kitchenBillingEnabled: true,
                  barBillingEnabled: true,
                  tableServiceEnabled: true,
                  roomChargeEnabled: true,
                  takeawayEnabled: true,
                  kdsEnabled: true,
                  billingHistoryEnabled: true,
                  inventoryEnabled: true,
                  suppliersPoEnabled: true,
                  reservationsCrmEnabled: true,
                  cashDrawerEnabled: true,
                  posReportsEnabled: true,
                  discountsEnabled: true,
                  happyHourOverrideEnabled: true,
                  refundsEnabled: true,
                  receiptSharingEnabled: true,
                  aiStockScanEnabled: true,
                ),
              ),
              icon: const Icon(Icons.check_circle_outline, size: 16),
              label: const Text('Turn All POS Features ON'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        buildPortalSwitchCards(),
        for (final item in items)
          _buildSwitchCard(
            title: item.$1,
            subtitle: item.$2,
            value: item.$3,
            onChanged: (v) => store.updateStoreProfile(item.$4(v)),
          ),
      ],
    );
  }

  Widget _buildPmsModulesTab() {
    final cfg = ConfigService();
    return ListenableBuilder(
      listenable: cfg,
      builder: (context, _) {
        final s = cfg.property;
        final modules = <(String, String, String, bool)>[
          (
            'Calendar & Bookings Grid',
            'Interactive room availability grid & calendar bookings timeline',
            'calendarEnabled',
            s.calendarEnabled,
          ),
          (
            'Front Desk Operations',
            'Check-in, check-out, split folios, ID KYC verification & room moves',
            'frontDeskEnabled',
            s.frontDeskEnabled,
          ),
          (
            'Guest Directory & CRM',
            'Guest profiles, stay history & VIP lookup directory',
            'guestDirectoryEnabled',
            s.guestDirectoryEnabled,
          ),
          (
            'Housekeeping Hub',
            'Clean / Dirty / Inspect / Maintenance room status tracker',
            'housekeepingEnabled',
            s.housekeepingEnabled,
          ),
          (
            'Reports & Finance',
            'Combined Hotel + Bar + Kitchen financial reports & exports',
            'reportsFinanceEnabled',
            s.reportsFinanceEnabled,
          ),
          (
            'OTA Connections & Channel Manager',
            'External OTA channel sync & rate availability management',
            'otaConnectionsEnabled',
            s.otaConnectionsEnabled,
          ),
          (
            'Guest Booking Portal',
            'Direct booking portal preview & instant room reservation form',
            'bookingPortalEnabled',
            s.bookingPortalEnabled,
          ),
        ];

        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            _buildSectionHeader(
              icon: Icons.hotel,
              color: const Color(0xFF1D4ED8),
              title: 'Hotel PMS Module Switches',
              subtitle:
                  'Dashboard, Settings, Staff & Security Logs remain accessible so Admin can always restore modules.',
              actions: [
                OutlinedButton.icon(
                  onPressed: () => cfg.updateSettings({
                    'calendarEnabled': true,
                    'frontDeskEnabled': true,
                    'guestDirectoryEnabled': true,
                    'housekeepingEnabled': true,
                    'reportsFinanceEnabled': true,
                    'otaConnectionsEnabled': true,
                    'bookingPortalEnabled': true,
                  }),
                  icon: const Icon(Icons.check_circle_outline, size: 16),
                  label: const Text('Enable All PMS Modules'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (final m in modules)
              _buildSwitchCard(
                title: m.$1,
                subtitle: m.$2,
                value: m.$4,
                activeColor: const Color(0xFF1D4ED8),
                onChanged: (v) => cfg.updateSettings({m.$3: v}),
              ),
            _buildSwitchCard(
              title: 'Reception Room Order & Bar/Restaurant Switch',
              subtitle:
                  'Allow Reception & Housekeeping to switch into Bar & Restaurant POS to take room service orders (Admin-controlled).',
              value: s.allowReceptionPosAccess,
              activeColor: const Color(0xFF0F766E),
              onChanged: (v) =>
                  _setPortalPosSwitch(isReception: true, enabled: v),
            ),
            _buildSwitchCard(
              title: 'Resort Manager Bar & Restaurant POS Switch',
              subtitle:
                  'Allow Resort Manager to switch into Bar & Restaurant POS without signing out (Admin-controlled).',
              value: s.allowManagerPosAccess,
              activeColor: const Color(0xFF1D4ED8),
              onChanged: (v) =>
                  _setPortalPosSwitch(isReception: false, enabled: v),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCategoriesTab(POSStore store) {
    final restCats = store.restaurantCategories.where((c) => c != 'All').toList();
    final barCats = store.barCategories.where((c) => c != 'All').toList();

    Widget buildCatGroup(
        String section, String heading, Color accent, List<String> cats) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                heading,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: () async {
                  for (final c in cats) {
                    if (!store.storeProfile.isCategoryEnabled(section, c)) {
                      await store.toggleCategoryEnabled(section, c, true);
                    }
                  }
                },
                child: const Text('All ON'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final cat in cats)
            Builder(builder: (context) {
              final count = store.allProducts
                  .where((p) => p.section == section && p.category == cat)
                  .length;
              final onCount = store.allProducts
                  .where((p) =>
                      p.section == section &&
                      p.category == cat &&
                      p.isAvailable)
                  .length;
              final enabled = store.storeProfile.isCategoryEnabled(section, cat);
              return _buildSwitchCard(
                title: cat,
                subtitle: '$onCount of $count items active in $cat',
                value: enabled,
                activeColor: accent,
                onChanged: (v) => store.toggleCategoryEnabled(section, cat, v),
              );
            }),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _buildSectionHeader(
          icon: Icons.category_outlined,
          color: const Color(0xFF7C3AED),
          title: 'Categories ON / OFF',
          subtitle:
              'Turning a category OFF hides that entire category tab and all its items from billing.',
        ),
        const SizedBox(height: 12),
        buildCatGroup(
          'restaurant',
          'Kitchen / Food Categories (${restCats.length})',
          const Color(0xFFC62828),
          restCats,
        ),
        const SizedBox(height: 14),
        buildCatGroup(
          'bar',
          'Bar & Beverage Categories (${barCats.length})',
          const Color(0xFFB45309),
          barCats,
        ),
      ],
    );
  }

  Widget _buildDishesTab(POSStore store) {
    final q = _dishQuery.trim().toLowerCase();
    final filtered = store.allProducts.where((p) {
      if (_dishSection != 'all' && p.section != _dishSection) return false;
      if (_dishStatus == 'on' && !p.isAvailable) return false;
      if (_dishStatus == 'off' && p.isAvailable) return false;
      if (q.isNotEmpty &&
          !p.name.toLowerCase().contains(q) &&
          !p.category.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();

    final restOnCount = store.allProducts
        .where((p) => p.section == 'restaurant' && p.isAvailable)
        .length;
    final restTotal =
        store.allProducts.where((p) => p.section == 'restaurant').length;
    final barOnCount =
        store.allProducts.where((p) => p.section == 'bar' && p.isAvailable).length;
    final barTotal = store.allProducts.where((p) => p.section == 'bar').length;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: () =>
                        store.setSectionDishesEnabled('restaurant', true),
                    child: Text('All Kitchen ON ($restOnCount/$restTotal)'),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFC62828),
                    ),
                    onPressed: () =>
                        store.setSectionDishesEnabled('restaurant', false),
                    child: const Text('All Kitchen OFF'),
                  ),
                  OutlinedButton(
                    onPressed: () => store.setSectionDishesEnabled('bar', true),
                    child: Text('All Bar ON ($barOnCount/$barTotal)'),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFB45309),
                    ),
                    onPressed: () => store.setSectionDishesEnabled('bar', false),
                    child: const Text('All Bar OFF'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 240,
                    child: TextField(
                      onChanged: (v) => setState(() => _dishQuery = v),
                      decoration: const InputDecoration(
                        hintText: 'Search dish or drink...',
                        prefixIcon: Icon(Icons.search, size: 18),
                        isDense: true,
                      ),
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('All Sections'),
                    selected: _dishSection == 'all',
                    onSelected: (_) => setState(() => _dishSection = 'all'),
                  ),
                  ChoiceChip(
                    label: const Text('Kitchen Food'),
                    selected: _dishSection == 'restaurant',
                    onSelected: (_) =>
                        setState(() => _dishSection = 'restaurant'),
                  ),
                  ChoiceChip(
                    label: const Text('Bar Drinks'),
                    selected: _dishSection == 'bar',
                    onSelected: (_) => setState(() => _dishSection = 'bar'),
                  ),
                  ChoiceChip(
                    label: const Text('Active Only'),
                    selected: _dishStatus == 'on',
                    onSelected: (_) => setState(
                        () => _dishStatus = _dishStatus == 'on' ? 'all' : 'on'),
                  ),
                  ChoiceChip(
                    label: const Text('Turned OFF Only'),
                    selected: _dishStatus == 'off',
                    onSelected: (_) => setState(
                        () => _dishStatus = _dishStatus == 'off' ? 'all' : 'off'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No matching dishes or drinks found.'))
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, idx) {
                    final p = filtered[idx];
                    final catEnabled =
                        store.storeProfile.isCategoryEnabled(p.section, p.category);
                    final isBar = p.section == 'bar';
                    return Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: p.isAvailable
                            ? Colors.white
                            : const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: p.isAvailable
                              ? const Color(0xFFE2E8F0)
                              : const Color(0xFFFCA5A5),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isBar ? Icons.local_bar : Icons.restaurant,
                            size: 18,
                            color: isBar
                                ? const Color(0xFFB45309)
                                : const Color(0xFFC62828),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.name,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                    color: const Color(0xFF111827),
                                    decoration: p.isAvailable
                                        ? null
                                        : TextDecoration.lineThrough,
                                  ),
                                ),
                                Text(
                                  '${isBar ? 'Bar' : 'Kitchen'} • ${p.category} • ₹${p.price.toStringAsFixed(0)} • Stock: ${p.stockLeft} ${p.unit}${catEnabled ? '' : ' • CATEGORY OFF'}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: catEnabled
                                        ? const Color(0xFF475569)
                                        : const Color(0xFFB91C1C),
                                    fontWeight: catEnabled
                                        ? FontWeight.w500
                                        : FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: p.isAvailable
                                  ? const Color(0xFFDCFCE7)
                                  : const Color(0xFFFEE2E2),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              p.isAvailable ? 'ON' : 'OFF',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: p.isAvailable
                                    ? const Color(0xFF166534)
                                    : const Color(0xFFB91C1C),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Switch(
                            value: p.isAvailable,
                            activeThumbColor: const Color(0xFF15803D),
                            onChanged: (v) =>
                                store.updateProduct(p.copyWith(isAvailable: v)),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<POSStore>();
    final activeDishes = store.allProducts.where((p) => p.isAvailable).length;
    final totalDishes = store.allProducts.length;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
            decoration: const BoxDecoration(
              color: Color(0xFFF8FAFC),
              borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
              border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.toggle_on,
                    color: Color(0xFFC62828),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Admin Master Switchboard (ON / OFF Controls)',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF111827),
                        ),
                      ),
                      Text(
                        'Every POS feature, Hotel PMS module, menu category & individual dish ($activeDishes/$totalDishes active)',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.isModal)
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
          ),
          TabBar(
            controller: _tabCtrl,
            isScrollable: true,
            labelColor: const Color(0xFFC62828),
            unselectedLabelColor: const Color(0xFF475569),
            indicatorColor: const Color(0xFFC62828),
            labelStyle:
                const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
            tabs: const [
              Tab(
                icon: Icon(Icons.point_of_sale, size: 18),
                text: 'POS Features (17)',
              ),
              Tab(
                icon: Icon(Icons.hotel, size: 18),
                text: 'Hotel PMS Modules (7)',
              ),
              Tab(
                icon: Icon(Icons.category, size: 18),
                text: 'Categories ON/OFF',
              ),
              Tab(
                icon: Icon(Icons.restaurant_menu, size: 18),
                text: 'Dishes & Drinks ON/OFF',
              ),
            ],
          ),
          const Divider(height: 1),
          Expanded(
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                _buildPosFeaturesTab(store),
                _buildPmsModulesTab(),
                _buildCategoriesTab(store),
                _buildDishesTab(store),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
