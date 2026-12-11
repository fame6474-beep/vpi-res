import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/config_service.dart';
import '../theme/app_theme.dart';

class SearchResultItem {
  final String id;
  final String category;
  final String title;
  final String subtitle;
  final IconData icon;
  final String iconName;
  final List<String> keywords;
  final int? routeIndex;
  final VoidCallback? onTrigger;

  const SearchResultItem({
    required this.id,
    required this.category,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.iconName,
    required this.keywords,
    this.routeIndex,
    this.onTrigger,
  });
}

class UniversalSearchBar extends StatefulWidget {
  final AuthService auth;
  final void Function(int routeIndex) onNavigate;
  final VoidCallback onOpenNewReservation;
  final VoidCallback onOpenRoleSwitcher;

  const UniversalSearchBar({
    super.key,
    required this.auth,
    required this.onNavigate,
    required this.onOpenNewReservation,
    required this.onOpenRoleSwitcher,
  });

  @override
  State<UniversalSearchBar> createState() => _UniversalSearchBarState();
}

class _UniversalSearchBarState extends State<UniversalSearchBar> {
  final ApiService _api = ApiService();
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final LayerLink _layerLink = LayerLink();
  OverlayEntry? _overlayEntry;

  List<Room> _rooms = [];
  List<Reservation> _reservations = [];
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadSearchIndex();
    _focusNode.addListener(_onFocusChange);
  }

  Future<void> _loadSearchIndex() async {
    final rooms = await _api.getRooms();
    final bookings = await _api.getReservations();
    if (!mounted) return;
    setState(() {
      _rooms = rooms;
      _reservations = bookings;
    });
  }

  void _onFocusChange() {
    if (_focusNode.hasFocus) {
      _showOverlay();
    }
  }

  void _showOverlay() {
    if (_overlayEntry != null) {
      _overlayEntry!.markNeedsBuild();
      return;
    }
    _overlayEntry = OverlayEntry(
      builder: (context) => _buildOverlay(context),
    );
    Overlay.of(context).insert(_overlayEntry!);
  }

  void _hideOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  @override
  void dispose() {
    _hideOverlay();
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  List<SearchResultItem> _buildAllItems() {
    final items = <SearchResultItem>[
      const SearchResultItem(
        id: 'page-dashboard',
        category: 'PAGES & TABS',
        title: 'Dashboard Overview',
        subtitle: 'Property occupancy, arrivals queue, and revenue summary',
        icon: Icons.home_outlined,
        iconName: 'villa home dashboard',
        routeIndex: 0,
        keywords: ['dashboard', 'home', 'villa', 'overview', 'summary', 'occupancy', 'stats'],
      ),
      const SearchResultItem(
        id: 'page-calendar',
        category: 'PAGES & TABS',
        title: 'Tape Chart & Calendar',
        subtitle: 'Visual room booking timeline, dates & live pax graph',
        icon: Icons.calendar_month,
        iconName: 'calendar_month calendar',
        routeIndex: 1,
        keywords: ['calendar', 'tape chart', 'dates', 'timeline', 'grid', 'schedule', 'pax'],
      ),
      const SearchResultItem(
        id: 'page-front-desk',
        category: 'PAGES & TABS',
        title: 'Front Desk Operations',
        subtitle: 'Guest check-in, keycards, departures & walk-ins',
        icon: Icons.how_to_reg,
        iconName: 'how_to_reg front desk key',
        routeIndex: 2,
        keywords: ['front desk', 'reception', 'check in', 'check out', 'arrivals', 'departures', 'keys'],
      ),
      const SearchResultItem(
        id: 'page-guests',
        category: 'PAGES & TABS',
        title: 'Guest Directory & CRM',
        subtitle: 'Full customer records, past stays & phone directory',
        icon: Icons.contacts,
        iconName: 'contacts guest crm',
        routeIndex: 3,
        keywords: ['guest directory', 'crm', 'guests', 'customers', 'contacts', 'phone', 'email', 'past'],
      ),
      const SearchResultItem(
        id: 'page-housekeeping',
        category: 'PAGES & TABS',
        title: 'Housekeeping Hub',
        subtitle: 'Room cleanliness board: Clean, Dirty, Inspected, Maintenance',
        icon: Icons.cleaning_services,
        iconName: 'cleaning_services clean',
        routeIndex: 4,
        keywords: ['housekeeping', 'clean', 'dirty', 'inspected', 'maintenance', 'cleaning', 'turnover'],
      ),
      const SearchResultItem(
        id: 'page-analytics',
        category: 'PAGES & TABS',
        title: 'Reports & Financial Analytics',
        subtitle: 'Total revenue, ADR, RevPAR, ${AppTheme.gstPercent}% GST ledgers & CSV exports',
        icon: Icons.assessment,
        iconName: 'assessment reports analytics',
        routeIndex: 5,
        keywords: ['reports', 'finance', 'analytics', 'revenue', 'adr', 'revpar', 'gst', 'tax', 'csv'],
      ),
      const SearchResultItem(
        id: 'page-ota',
        category: 'PAGES & TABS',
        title: 'OTA Connections & Channel Manager',
        subtitle: 'Booking.com, Agoda, Treebo, Airbnb live 2-way channel sync',
        icon: Icons.hub,
        iconName: 'hub ota',
        routeIndex: 6,
        keywords: ['ota', 'channel manager', 'hub', 'booking.com', 'airbnb', 'agoda', 'treebo', 'expedia'],
      ),
      const SearchResultItem(
        id: 'page-security',
        category: 'PAGES & TABS',
        title: 'Security & Audit Logs',
        subtitle: 'System audit logs, keycard overrides, access logs',
        icon: Icons.security,
        iconName: 'security audit',
        routeIndex: 7,
        keywords: ['security', 'audit', 'logs', 'safety', 'overrides'],
      ),
      const SearchResultItem(
        id: 'page-staff',
        category: 'PAGES & TABS',
        title: 'Staff & Passwords',
        subtitle: 'Create users, edit Login IDs (admin 1, admin 2, manager, reception) & passwords',
        icon: Icons.badge,
        iconName: 'badge staff password',
        routeIndex: 8,
        keywords: ['staff', 'employees', 'badge', 'roles', 'team', 'password', 'login id', 'users'],
      ),
      const SearchResultItem(
        id: 'page-settings',
        category: 'PAGES & TABS',
        title: 'Hotel Setup & Settings (Rooms, Rates, GST, Policies)',
        subtitle: 'Configure room categories, tariffs, maintenance rooms, GST %, Wi-Fi & OTAs',
        icon: Icons.tune,
        iconName: 'tune settings setup',
        routeIndex: 11,
        keywords: ['settings', 'setup', 'tune', 'tariff', 'rate', 'ac', 'non ac', 'maintenance', 'disabled', 'gst', 'wifi'],
      ),
      SearchResultItem(
        id: 'action-new-booking',
        category: 'ACTIONS & SHORTCUTS',
        title: '+ New Reservation / Walk-In',
        subtitle: 'Create booking for walk-in or future dates with rate protection',
        icon: Icons.add_circle,
        iconName: 'add add_circle new',
        onTrigger: widget.onOpenNewReservation,
        keywords: ['new reservation', 'walk in', 'add', 'create booking', 'reserve', '+'],
      ),
      SearchResultItem(
        id: 'action-account',
        category: 'ACTIONS & SHORTCUTS',
        title: 'Change My Password / Account Menu',
        subtitle: 'Edit your login password or manage signed-in profile',
        icon: Icons.lock_outline,
        iconName: 'lock password account',
        onTrigger: widget.onOpenRoleSwitcher,
        keywords: ['change password', 'edit password', 'password', 'profile', 'account'],
      ),
      const SearchResultItem(
        id: 'action-login',
        category: 'ACTIONS & SHORTCUTS',
        title: 'Staff Sign In / Switch Account Page',
        subtitle: 'Sign in with Login ID & password',
        icon: Icons.key,
        iconName: 'key login password',
        routeIndex: 10,
        keywords: ['login', 'key', 'password', 'credentials', 'sign in', 'admin 1', 'manager', 'reception'],
      ),
      SearchResultItem(
        id: 'info-wifi',
        category: 'HOTEL SETTINGS & POLICIES',
        title: 'Resort Wi-Fi Network & Password',
        subtitle: 'SSID: ${ConfigService().property.wifiSsid} • Password: ${ConfigService().property.wifiPassword}',
        icon: Icons.wifi,
        iconName: 'wifi wlan internet',
        onTrigger: () {
          final prop = ConfigService().property;
          Clipboard.setData(ClipboardData(text: prop.wifiPassword));
          _showSnack('Wi-Fi: ${prop.wifiSsid} | Password: ${prop.wifiPassword} (Copied)');
        },
        keywords: ['wifi', 'wi-fi', 'internet', 'password', 'network', 'ssid'],
      ),
      SearchResultItem(
        id: 'info-timings',
        category: 'HOTEL SETTINGS & POLICIES',
        title: 'Check-In & Check-Out Timings',
        subtitle: 'Check-In: ${ConfigService().property.checkInTime} • Check-Out: ${ConfigService().property.checkOutTime}',
        icon: Icons.schedule,
        iconName: 'schedule clock time',
        onTrigger: () {
          final prop = ConfigService().property;
          _showSnack('Check-In: ${prop.checkInTime} | Check-Out: ${prop.checkOutTime}');
        },
        keywords: ['check in time', 'check out time', 'timings', 'hours', 'schedule'],
      ),
      SearchResultItem(
        id: 'info-gst',
        category: 'HOTEL SETTINGS & POLICIES',
        title: 'Tax & GST Regulation (${ConfigService().gstPercent.toStringAsFixed(ConfigService().gstPercent % 1 == 0 ? 0 : 1)}%)',
        subtitle: '${ConfigService().gstPercent}% GST (${ConfigService().gstInclusive ? "Inclusive" : "Exclusive"} • CGST ${(ConfigService().gstPercent / 2).toStringAsFixed(2)}% + SGST ${(ConfigService().gstPercent / 2).toStringAsFixed(2)}%)',
        icon: Icons.receipt_long,
        iconName: 'receipt_long gst tax',
        onTrigger: () => _showSnack('${ConfigService().gstPercent}% GST active across folios.'),
        keywords: ['gst', 'tax', '5%', 'receipt', 'cgst', 'sgst', 'invoice', 'billing'],
      ),
      SearchResultItem(
        id: 'info-contact',
        category: 'HOTEL SETTINGS & POLICIES',
        title: 'Front Desk Direct Hotline',
        subtitle: '${ConfigService().property.phone} • ${ConfigService().property.email}',
        icon: Icons.call,
        iconName: 'call phone mobile',
        onTrigger: () {
          final prop = ConfigService().property;
          Clipboard.setData(ClipboardData(text: prop.phone));
          _showSnack('Front Desk Hotline: ${prop.phone} (Copied)');
        },
        keywords: ['phone', 'call', 'contact', 'hotline', 'mobile'],
      ),
      SearchResultItem(
        id: 'info-address',
        category: 'HOTEL SETTINGS & POLICIES',
        title: 'Property Address & Location',
        subtitle: '${ConfigService().property.address}, ${ConfigService().property.city}, ${ConfigService().property.country}',
        icon: Icons.location_on,
        iconName: 'location_on address map',
        onTrigger: () {
          final prop = ConfigService().property;
          _showSnack('${prop.address}, ${prop.city}, ${prop.country}');
        },
        keywords: ['address', 'location', 'map', 'north cliff', 'varkala', 'kerala'],
      ),
    ];

    if (widget.auth.currentUser.role == UserRole.managerAdmin) {
      for (final p in AuthService.presetUsers.values) {
        items.add(SearchResultItem(
          id: 'staff-${p.id}',
          category: 'STAFF & ROLES',
          title: '${p.name} (${p.title})',
          subtitle: 'Login ID: ${p.loginId} • Owner preview',
          icon: Icons.badge,
          iconName: 'badge person staff',
          onTrigger: () {
            final target = widget.auth.loginWithRole(p.role);
            widget.onNavigate(target);
            _showSnack('Owner view preview: ${p.name} (${p.title})');
          },
          keywords: [p.name.toLowerCase(), p.loginId.toLowerCase(), p.title.toLowerCase(), p.roleCode.toLowerCase(), 'staff', 'user', 'profile'],
        ));
      }
    }

    for (final b in _reservations) {
      items.add(SearchResultItem(
        id: 'booking-${b.id}',
        category: 'GUESTS & RESERVATIONS',
        title: '${b.guestName} (#${b.reservationNumber})',
        subtitle: 'Room ${b.roomNumber} • ₹${b.totalAmount.toInt()} • ${b.status}',
        icon: Icons.person,
        iconName: 'person guest',
        routeIndex: 2,
        keywords: [
          b.guestName.toLowerCase(),
          b.roomNumber.toLowerCase(),
          b.reservationNumber.toLowerCase(),
          (b.guestPhone ?? '').toLowerCase(),
          'guest',
          'booking',
        ],
      ));
    }

    for (final rm in _rooms) {
      items.add(SearchResultItem(
        id: 'room-${rm.id}',
        category: 'ROOMS & INVENTORY',
        title: 'Room ${rm.roomNumber} — ${rm.roomTypeName}',
        subtitle: 'Floor ${rm.floor} • Status: ${rm.status} • ₹${rm.basePrice.toInt()}/night',
        icon: Icons.hotel,
        iconName: 'hotel room bed',
        routeIndex: 1,
        keywords: ['room ${rm.roomNumber}'.toLowerCase(), rm.roomNumber.toLowerCase(), rm.roomTypeName.toLowerCase(), rm.status.toLowerCase(), 'room', 'bed'],
      ));
    }

    return items;
  }

  List<SearchResultItem> _getFilteredItems() {
    final all = _buildAllItems();
    final q = _query.toLowerCase().trim();
    if (q.isEmpty) {
      return all.take(6).toList();
    }
    return all.where((item) {
      return item.title.toLowerCase().contains(q) ||
          item.subtitle.toLowerCase().contains(q) ||
          item.category.toLowerCase().contains(q) ||
          item.iconName.toLowerCase().contains(q) ||
          item.keywords.any((k) => k.contains(q) || q.contains(k));
    }).toList();
  }

  void _handleSelect(SearchResultItem item) {
    _hideOverlay();
    _focusNode.unfocus();
    if (item.onTrigger != null) {
      item.onTrigger!();
    } else if (item.routeIndex != null) {
      widget.onNavigate(item.routeIndex!);
    }
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: AppTheme.primaryContainer),
    );
  }

  Widget _buildOverlay(BuildContext context) {
    final matches = _getFilteredItems();

    return Stack(
      children: [
        // Dismiss barrier
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () {
              _hideOverlay();
              _focusNode.unfocus();
            },
          ),
        ),
        CompositedTransformFollower(
          link: _layerLink,
          showWhenUnlinked: false,
          offset: const Offset(0, 40),
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 440,
              constraints: const BoxConstraints(maxHeight: 460),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.borderStrong),
                boxShadow: const [
                  BoxShadow(color: Color(0x24000000), blurRadius: 20, offset: Offset(0, 8)),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Header
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    color: AppTheme.surfaceLow,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.manage_search, size: 15, color: AppTheme.primary),
                            SizedBox(width: 6),
                            Text('Universal Settings Search', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppTheme.primary)),
                          ],
                        ),
                        Text(
                          _query.trim().isEmpty ? 'Quick Access' : '${matches.length} matches',
                          style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),

                  Flexible(
                    child: matches.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.search_off, size: 28, color: AppTheme.textMuted),
                                const SizedBox(height: 8),
                                Text('No exact match for "$_query"', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                                const SizedBox(height: 4),
                                const Text(
                                  'Try searching by icon name (wifi, villa, clean), guest name, or room #.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                                ),
                              ],
                            ),
                          )
                        : ListView.builder(
                            shrinkWrap: true,
                            padding: const EdgeInsets.all(8),
                            itemCount: matches.length,
                            itemBuilder: (context, index) {
                              final item = matches[index];
                              return InkWell(
                                onTap: () => _handleSelect(item),
                                borderRadius: BorderRadius.circular(10),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 30,
                                        height: 30,
                                        decoration: BoxDecoration(
                                          color: AppTheme.surfaceContainer,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Icon(item.icon, size: 17, color: AppTheme.primary),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(item.title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.textPrimary), overflow: TextOverflow.ellipsis),
                                            Text(item.subtitle, style: const TextStyle(fontSize: 10.5, color: AppTheme.textSecondary), overflow: TextOverflow.ellipsis),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(color: AppTheme.surfaceLow, borderRadius: BorderRadius.circular(5)),
                                        child: Text(item.category.split(' ').first, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: AppTheme.textSecondary)),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),

                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: const BoxDecoration(
                      color: AppTheme.surfaceLow,
                      border: Border(top: BorderSide(color: AppTheme.border)),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Search by icon name, room #, guest, or policy', style: TextStyle(fontSize: 10, color: AppTheme.textSecondary)),
                        Text('Tap or Enter', style: TextStyle(fontSize: 10, color: AppTheme.textSecondary, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _layerLink,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SizedBox(
          width: double.infinity,
          height: 34,
          child: TextField(
          controller: _controller,
          focusNode: _focusNode,
          style: const TextStyle(fontSize: 12, color: AppTheme.textPrimary),
          onChanged: (v) {
            setState(() => _query = v);
            _showOverlay();
          },
          onSubmitted: (_) {
            final matches = _getFilteredItems();
            if (matches.isNotEmpty) {
              _handleSelect(matches.first);
            }
          },
          decoration: InputDecoration(
            hintText: 'Search anything: pages, icons, guests, rooms, settings...',
            hintStyle: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
            filled: true,
            fillColor: AppTheme.surfaceLow,
            contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 10),
            // Single magnifying glass icon on the left ONLY (no right search icon, no shortcut badge!)
            prefixIcon: const Icon(Icons.search, size: 17, color: AppTheme.textSecondary),
            suffixIcon: _query.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.close, size: 14, color: AppTheme.textSecondary),
                    onPressed: () {
                      _controller.clear();
                      setState(() => _query = '');
                      _showOverlay();
                    },
                    tooltip: 'Clear text',
                  )
                : null,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: AppTheme.primaryContainer, width: 1.2)),
          ),
        ),
        ),
      ),
    );
  }
}
