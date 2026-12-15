import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'pos/pos_app.dart';
import 'pos/screens/public_menu_screen.dart';
import 'pos/state/pos_store.dart';
import 'theme/app_theme.dart';
import 'services/api_service.dart';
import 'services/auth_service.dart';
import 'services/audit_service.dart';
import 'services/backup_service.dart';
import 'services/config_service.dart';
import 'services/offline_sync_service.dart';
import 'services/realtime_service.dart';
import 'utils/session_close_listener.dart';
import 'screens/dashboard_screen.dart';
import 'screens/calendar_screen.dart';
import 'screens/front_desk_screen.dart';
import 'screens/guest_directory_screen.dart';
import 'screens/housekeeping_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/ota_connections_screen.dart';
import 'screens/audit_logs_screen.dart';
import 'screens/staff_directory_screen.dart';
import 'screens/booking_portal_screen.dart';
import 'screens/login_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/super_admin_screen.dart';
import 'widgets/new_reservation_dialog.dart';
import 'widgets/universal_search_bar.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await OfflineSyncService().init();
  final posStore = POSStore();
  await posStore.initialize();
  runApp(VarkalaParkApp(posStore: posStore));
}

class VarkalaParkApp extends StatelessWidget {
  final POSStore? posStore;
  const VarkalaParkApp({super.key, this.posStore});

  @override
  Widget build(BuildContext context) {
    final Widget app = MaterialApp(
      title: 'Varkala Park — Hotel PMS & Bar/Restaurant POS',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme,
      home: const MainShell(),
    );
    if (posStore != null) {
      return ChangeNotifierProvider<POSStore>.value(
        value: posStore!,
        child: app,
      );
    }
    return ChangeNotifierProvider<POSStore>(
      create: (_) => POSStore()..initialize(),
      child: app,
    );
  }
}

class _NavItemConfig {
  final int index;
  final IconData icon;
  final String label;

  const _NavItemConfig({
    required this.index,
    required this.icon,
    required this.label,
  });
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  final AuthService _auth = AuthService();
  final ConfigService _config = ConfigService();
  final RealtimeService _realtime = RealtimeService();
  final OfflineSyncService _offline = OfflineSyncService();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  // Starts on Login Screen (index 10) if not authenticated
  int _selectedIndex = 10;
  bool _wasAuthenticated = false;
  bool _showUserDropdown = false;
  String _selectedPropertyName = 'Hotel Varkala Park International';
  Timer? _autoCheckOutTimer;
  Timer? _idleLockTimer;
  static const Duration _idleTimeout = Duration(minutes: 60);

  // Exact match with Next.js Navbar.tsx sidebar navigation
  static const List<_NavItemConfig> _navConfigs = [
    _NavItemConfig(index: 0, icon: Icons.home_outlined, label: 'Dashboard'),
    _NavItemConfig(index: 1, icon: Icons.calendar_month, label: 'Calendar'),
    _NavItemConfig(index: 2, icon: Icons.how_to_reg, label: 'Front Desk'),
    _NavItemConfig(index: 3, icon: Icons.contacts, label: 'Guest Directory & CRM'),
    _NavItemConfig(index: 4, icon: Icons.cleaning_services, label: 'Housekeeping Hub'),
    _NavItemConfig(index: 5, icon: Icons.assessment, label: 'Reports & Finance'),
    _NavItemConfig(index: 6, icon: Icons.hub, label: 'OTA Connections'),
    _NavItemConfig(index: 8, icon: Icons.badge, label: 'Staff & Passwords'),
    _NavItemConfig(index: 11, icon: Icons.tune, label: 'Hotel Setup & Settings'),
    _NavItemConfig(index: 7, icon: Icons.security, label: 'Security & Audit Logs'),
    _NavItemConfig(index: 12, icon: Icons.admin_panel_settings_outlined, label: 'Super Admin Console'),
    _NavItemConfig(index: 13, icon: Icons.local_bar_outlined, label: 'Bar & Restaurant POS'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    registerWindowCloseListener(() {
      _auth.onWindowCloseWithoutLogout();
    });
    _auth.addListener(_onAuthChanged);
    _config.addListener(_onConfigChanged);
    _realtime.addListener(_onAuthChanged);
    _offline.addListener(_onAuthChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final store = context.read<POSStore>();
      store.onSnapshotCommit = () {
        BackupService().syncToLocalVault(posStore: store);
      };
    });
    _initApp();
  }

  Future<void> _initApp() async {
    final authed = await _auth.initSession();
    _wasAuthenticated = authed;
    if (authed) {
      await AuditService().init();
    }
    if (mounted) {
      final posStore = context.read<POSStore>();
      if (posStore.currentUser != null) {
        posStore.syncRemoteAfterAuth();
      }
      setState(() {
        if (authed) {
          _selectedIndex = AuthService.getDefaultRouteForRole(_auth.currentUser.role);
        } else {
          _selectedIndex = 10;
        }
      });
    }
    if (authed) {
      _config.refresh();
      _auth.syncCurrentSession();
      final bindingName = WidgetsBinding.instance.runtimeType.toString();
      if (!bindingName.contains('Test')) {
        _realtime.connect(
          onSettingsChanged: () => _config.refresh(),
          onSyncReplay: () async {
            await _offline.syncPendingQueue(headers: ApiService.authHeaders());
          },
        );
      }
    }
    final bindingName = WidgetsBinding.instance.runtimeType.toString();
    if (!bindingName.contains('Test')) {
      _autoCheckOutTimer?.cancel();
      _autoCheckOutTimer = Timer.periodic(const Duration(seconds: 60), (_) {
        if (_auth.isAuthenticated) {
          ApiService().processDueAutoCheckOutsFromMemory();
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      _auth.onWindowCloseWithoutLogout();
    }
  }

  @override
  void dispose() {
    _autoCheckOutTimer?.cancel();
    _idleLockTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _auth.removeListener(_onAuthChanged);
    _config.removeListener(_onConfigChanged);
    _realtime.removeListener(_onAuthChanged);
    _offline.removeListener(_onAuthChanged);
    _realtime.disconnect();
    super.dispose();
  }

  void _showNotificationsDialog() {
    _realtime.markAllRead();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(
                  Icons.wifi,
                  size: 18,
                  color: _realtime.isConnected ? AppTheme.cleanGreen : Colors.amber,
                ),
                const SizedBox(width: 8),
                const Text('Live Resort Alerts', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ],
            ),
            if (_offline.pendingCount > 0)
              InkWell(
                onTap: () {
                  Navigator.pop(ctx);
                  _showOfflineQueueDialog();
                },
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade100,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${_offline.pendingCount} Queued Offline',
                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.amber.shade900),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.open_in_new, size: 12, color: Colors.amber.shade900),
                    ],
                  ),
                ),
              ),
          ],
        ),
        content: SizedBox(
          width: 380,
          child: _realtime.alerts.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'No live alerts yet. Real-time bookings, check-ins, ID uploads, and housekeeping updates appear here.',
                    style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                  ),
                )
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _realtime.alerts.length,
                    separatorBuilder: (_, __) => const Divider(height: 12),
                    itemBuilder: (_, i) {
                      final a = _realtime.alerts[i];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(a.message, style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
                        ],
                      );
                    },
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _showOfflineQueueDialog() {
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dlgCtx, setDlgState) {
          final items = _offline.getQueueItems();
          final bool isSyncing = _offline.isSyncing;

          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: items.isEmpty ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        items.isEmpty ? Icons.cloud_done : Icons.cloud_queue,
                        size: 20,
                        color: items.isEmpty ? const Color(0xFF16A34A) : const Color(0xFFD97706),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Offline Sync Queue',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                        ),
                        Text(
                          items.isEmpty ? 'All records synced with cloud' : '${items.length} pending offline actions',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: items.isEmpty ? const Color(0xFF16A34A) : const Color(0xFFB45309),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                if (items.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${items.length} Queued',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFB45309)),
                    ),
                  ),
              ],
            ),
            content: SizedBox(
              width: 520,
              child: items.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.check_circle, size: 48, color: Colors.green.shade400),
                          const SizedBox(height: 12),
                          const Text(
                            'Queue is completely clear!',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'All reservations, guest records, check-ins, and payments are safely saved to the cloud database.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFFDE68A)),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.info_outline, size: 16, color: Color(0xFFB45309)),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Actions queued due to network lag. If an entry is an accidental duplicate, click "Discard" to delete it before syncing.',
                                  style: TextStyle(fontSize: 11.5, color: Color(0xFF92400E)),
                                ),
                              ),
                            ],
                          ),
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 360),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: items.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final item = items[i];
                              final key = item['key'];
                              final label = (item['label'] ?? 'Queued Action').toString();
                              final method = (item['method'] ?? 'POST').toString().toUpperCase();
                              final queuedAt = (item['queuedAt'] ?? '').toString();
                              final body = item['body'] is Map ? Map<String, dynamic>.from(item['body'] as Map) : <String, dynamic>{};

                              final guestName = body['guestName']?.toString();
                              final roomNum = body['roomNumber']?.toString();
                              final totalAmt = body['totalAmount'];
                              final resNum = body['reservationNumber']?.toString();

                              String timeStr = '';
                              if (queuedAt.isNotEmpty) {
                                try {
                                  final dt = DateTime.parse(queuedAt);
                                  timeStr = '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                                } catch (_) {}
                              }

                              Color methodColor = const Color(0xFF0284C7);
                              if (method == 'PUT') methodColor = const Color(0xFF2563EB);
                              if (method == 'PATCH') methodColor = const Color(0xFFD97706);
                              if (method == 'DELETE') methodColor = const Color(0xFFDC2626);

                              return Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: const Color(0xFFE2E8F0)),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: methodColor.withValues(alpha: 0.12),
                                                  borderRadius: BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  method,
                                                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: methodColor),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  label,
                                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                              if (timeStr.isNotEmpty)
                                                Text(
                                                  timeStr,
                                                  style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                                                ),
                                            ],
                                          ),
                                          if (guestName != null || roomNum != null || totalAmt != null || resNum != null) ...[
                                            const SizedBox(height: 6),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 4,
                                              children: [
                                                if (resNum != null)
                                                  Text('#$resNum', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF475569))),
                                                if (guestName != null)
                                                  Text('Guest: $guestName', style: const TextStyle(fontSize: 11, color: Color(0xFF475569))),
                                                if (roomNum != null)
                                                  Text('Room $roomNum', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF0284C7))),
                                                if (totalAmt != null)
                                                  Text('₹$totalAmt', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF16A34A))),
                                              ],
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        // Sync Single Button
                                        IconButton(
                                          icon: const Icon(Icons.sync, size: 18, color: Color(0xFF0284C7)),
                                          tooltip: 'Sync this item now',
                                          onPressed: () async {
                                            final ok = await _offline.syncSingleItem(key, headers: ApiService.authHeaders());
                                            setDlgState(() {});
                                            if (mounted) {
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                SnackBar(
                                                  content: Text(ok ? 'Item synced successfully!' : 'Sync failed. Server unreachable or offline.'),
                                                  backgroundColor: ok ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                                                  duration: const Duration(seconds: 2),
                                                ),
                                              );
                                            }
                                          },
                                        ),
                                        // Discard / Delete from Queue
                                        IconButton(
                                          icon: const Icon(Icons.delete_outline, size: 18, color: Color(0xFFDC2626)),
                                          tooltip: 'Discard duplicate / entry from queue',
                                          onPressed: () async {
                                            final confirm = await showDialog<bool>(
                                              context: dlgCtx,
                                              builder: (c) => AlertDialog(
                                                title: const Text('Discard Queued Item?', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                                                content: Text(
                                                  'Are you sure you want to discard "$label"? It will NOT be sent to the cloud database.',
                                                  style: const TextStyle(fontSize: 12.5),
                                                ),
                                                actions: [
                                                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                                                  ElevatedButton(
                                                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
                                                    onPressed: () => Navigator.pop(c, true),
                                                    child: const Text('Discard'),
                                                  ),
                                                ],
                                              ),
                                            );
                                            if (confirm == true) {
                                              await _offline.deleteQueueItem(key);
                                              setDlgState(() {});
                                            }
                                          },
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
            ),
            actions: [
              if (items.isNotEmpty) ...[
                TextButton.icon(
                  onPressed: () async {
                    final confirm = await showDialog<bool>(
                      context: dlgCtx,
                      builder: (c) => AlertDialog(
                        title: const Text('Clear Entire Offline Queue?', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFFDC2626))),
                        content: const Text(
                          'Are you sure you want to discard all queued items? Any offline bookings or changes will be dropped and not synced.',
                          style: TextStyle(fontSize: 12.5),
                        ),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('Clear All'),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true) {
                      await _offline.clearAllQueue();
                      setDlgState(() {});
                    }
                  },
                  icon: const Icon(Icons.delete_sweep, size: 16, color: Color(0xFFDC2626)),
                  label: const Text('Clear Queue', style: TextStyle(color: Color(0xFFDC2626), fontSize: 12)),
                ),
                ElevatedButton.icon(
                  onPressed: isSyncing
                      ? null
                      : () async {
                          final count = await _offline.syncPendingQueue(headers: ApiService.authHeaders());
                          setDlgState(() {});
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('$count queued actions synced successfully!'),
                                backgroundColor: const Color(0xFF16A34A),
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          }
                        },
                  icon: const Icon(Icons.cloud_sync, size: 16, color: Colors.white),
                  label: Text(isSyncing ? 'Syncing...' : 'Sync All Now', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF004AC6),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _onConfigChanged() {
    if (mounted) {
      setState(() {
        if (_config.property.name.isNotEmpty) {
          _selectedPropertyName = _config.property.name;
        }
      });
    }
  }

  void _onAuthChanged() {
    if (mounted) {
      final justLoggedIn = _auth.isAuthenticated && !_wasAuthenticated;
      _wasAuthenticated = _auth.isAuthenticated;
      if (justLoggedIn) {
        AuditService().init();
        _config.refresh();
        context.read<POSStore>().syncRemoteAfterAuth();
        final bindingName = WidgetsBinding.instance.runtimeType.toString();
        if (!bindingName.contains('Test') && !_realtime.isConnected) {
          _realtime.connect(
            onSettingsChanged: () => _config.refresh(),
            onSyncReplay: () async {
              await _offline.syncPendingQueue(headers: ApiService.authHeaders());
            },
          );
        }
        final user = _auth.currentUser;
        final allowed = AuthService.getAllowedRoutesForRole(user.role);
        if (!allowed.contains(_selectedIndex)) {
          _selectedIndex = AuthService.getDefaultRouteForRole(user.role);
        }
      }
      setState(() {});
    }
  }

  void _navigateTo(int index) {
    try {
      if (_scaffoldKey.currentState?.isDrawerOpen == true) {
        _scaffoldKey.currentState?.closeDrawer();
      }
      Navigator.of(context, rootNavigator: true).maybePop();
    } catch (_) {}
    if (index == 13) {
      if (!_auth.canSwitchToPos) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Bar & Restaurant POS access for Manager is currently disabled by Admin.'),
            backgroundColor: AppTheme.errorRed,
          ),
        );
        return;
      }
      final user = _auth.currentUser;
      setState(() => _showUserDropdown = false);
      context.read<POSStore>().enterPosFromPms(
            name: user.name,
            email: user.email,
            isManager: user.role == UserRole.manager,
          );
      return;
    }
    setState(() {
      _selectedIndex = index;
      _showUserDropdown = false;
    });
  }

  void _openNewBookingModal() {
    showDialog(
      context: context,
      builder: (_) => NewReservationDialog(
        onBookingCreated: () {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Booking Created — Reservation successfully confirmed.'),
              backgroundColor: AppTheme.primaryContainer,
            ),
          );
          setState(() {});
        },
      ),
    );
  }


  void _showRoleSwitcherDialog() {
    setState(() => _showUserDropdown = !_showUserDropdown);
  }

  Widget _buildActiveScreen() {
    if (!_auth.isAuthorizedForRoute(_selectedIndex)) {
      return _buildAccessRestrictedGuard();
    }

    switch (_selectedIndex) {
      case 0:
        return DashboardScreen(onNavigate: _navigateTo);
      case 1:
        return const CalendarScreen();
      case 2:
        return const FrontDeskScreen();
      case 3:
        return const GuestDirectoryScreen();
      case 4:
        return const HousekeepingScreen();
      case 5:
        return const ReportsScreen();
      case 6:
        return const OtaConnectionsScreen();
      case 7:
        return const AuditLogsScreen();
      case 8:
        return StaffDirectoryScreen(auth: _auth, onRoleSwitched: _navigateTo);
      case 9:
        return const BookingPortalScreen();
      case 10:
        return LoginScreen(
          key: ValueKey('route_login_${_auth.isAuthenticated}'),
          auth: _auth,
          onAuthenticated: _navigateTo,
        );
      case 11:
        return const SettingsScreen();
      case 12:
        if (_auth.currentUser.role != UserRole.superAdmin) {
          return DashboardScreen(onNavigate: _navigateTo);
        }
        return SuperAdminConsoleScreen(onNavigate: _navigateTo);
      default:
        return DashboardScreen(onNavigate: _navigateTo);
    }
  }

  void _openChangePasswordDialog() {
    final nameCtrl = TextEditingController(text: _auth.currentUser.name);
    final currentPwCtrl = TextEditingController();
    final newPwCtrl = TextEditingController();
    final confirmPwCtrl = TextEditingController();
    bool showPw = false;
    bool saving = false;
    String? error;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Change My Password', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text('Login ID: ${_auth.currentUser.loginId}', style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace', color: AppTheme.primary)),
            ],
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (error != null) ...[
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: AppTheme.errorRedLight, borderRadius: BorderRadius.circular(8)),
                    child: Text(error!, style: const TextStyle(fontSize: 11.5, color: AppTheme.errorRed, fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Display Name')),
                const SizedBox(height: 10),
                TextField(
                  controller: currentPwCtrl,
                  obscureText: !showPw,
                  decoration: const InputDecoration(labelText: 'Current Password'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: newPwCtrl,
                  obscureText: !showPw,
                  decoration: InputDecoration(
                    labelText: 'New Password (min 4 chars)',
                    suffixIcon: IconButton(
                      icon: Icon(showPw ? Icons.visibility_off : Icons.visibility, size: 17),
                      onPressed: () => setModalState(() => showPw = !showPw),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: confirmPwCtrl,
                  obscureText: !showPw,
                  decoration: const InputDecoration(labelText: 'Confirm New Password'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (newPwCtrl.text.trim().length < 4) {
                        setModalState(() => error = 'New password must be at least 4 characters.');
                        return;
                      }
                      if (newPwCtrl.text != confirmPwCtrl.text) {
                        setModalState(() => error = 'New password and confirmation do not match.');
                        return;
                      }
                      final messenger = ScaffoldMessenger.of(context);
                      setModalState(() {
                        saving = true;
                        error = null;
                      });
                      final res = await _auth.changeOwnPassword(
                        currentPassword: currentPwCtrl.text,
                        newPassword: newPwCtrl.text.trim(),
                        displayName: nameCtrl.text.trim(),
                      );
                      if (!ctx.mounted) return;
                      if (res['success'] == true) {
                        Navigator.pop(ctx);
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text('Your password has been updated.'),
                            backgroundColor: AppTheme.primaryContainer,
                          ),
                        );
                      } else {
                        setModalState(() {
                          saving = false;
                          error = res['error']?.toString() ?? 'Failed to change password.';
                        });
                      }
                    },
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryContainer, foregroundColor: Colors.white),
              child: Text(saving ? 'Saving...' : 'Save Password'),
            ),
          ],
        ),
      ),
    );
  }


  Widget _buildAccessRestrictedGuard() {
    final user = _auth.currentUser;
    final defaultHome = AuthService.getDefaultRouteForRole(user.role);

    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        margin: const EdgeInsets.all(24),
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppTheme.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: AppTheme.errorRedLight,
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Icon(Icons.shield_outlined, color: AppTheme.errorRed, size: 30),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(color: AppTheme.errorRedLight, borderRadius: BorderRadius.circular(20)),
              child: const Text('ACCESS RESTRICTED TO AUTHORIZED ROLE', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppTheme.errorRed)),
            ),
            const SizedBox(height: 10),
            const Text('Privilege Level Required', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
            const SizedBox(height: 6),
            Text(
              'You are currently signed in as ${user.name} (${user.roleCode}). This view is restricted from your role profile.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: () => _navigateTo(defaultHome),
                  icon: const Icon(Icons.home, size: 15),
                  label: const Text('Return to My Workspace', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.cleanGreen, foregroundColor: Colors.white, elevation: 0),
                ),
                ElevatedButton.icon(
                  onPressed: () => _navigateTo(10),
                  icon: const Icon(Icons.key, size: 15),
                  label: const Text('Sign In with Authorized Account', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryContainer, foregroundColor: Colors.white, elevation: 0),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }


  void _resetIdleTimer() {
    _idleLockTimer?.cancel();
    final hasPosSession =
        mounted && context.read<POSStore>().currentUser != null;
    if (!_auth.isAuthenticated && !hasPosSession) return;
    _idleLockTimer = Timer(_idleTimeout, _lockDueToInactivity);
  }

  Future<void> _lockDueToInactivity() async {
    if (!mounted) return;
    final posStore = context.read<POSStore>();
    final wasAuthed = _auth.isAuthenticated || posStore.currentUser != null;
    if (!wasAuthed) return;

    final actor = posStore.currentUser?.email ?? _auth.currentUser.loginId;
    await AuditService().logEvent(
      actor: actor,
      action: 'SESSION_IDLE_AUTO_LOCK',
      entity: 'Terminal Auto-Lock',
      desc: 'Session automatically locked after 15 minutes of inactivity.',
      category: 'SECURITY',
    );
    await posStore.logout();
    await _auth.logout();
    if (!mounted) return;
    setState(() {
      _showUserDropdown = false;
      _selectedIndex = 10;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: Color(0xFFB45309),
        content: Text('Session locked after 15 minutes of inactivity for security.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      final qp = Uri.base.queryParameters;
      final isPublicQrMenu = qp['menu'] == '1' ||
          qp.containsKey('table') ||
          qp.containsKey('room');
      if (isPublicQrMenu) {
        return PublicMenuScreen(
          tableName: qp['table'],
          roomNumber: qp['room'],
        );
      }
    }
    final posStore = context.watch<POSStore>();
    if (_auth.isAuthenticated || posStore.currentUser != null) {
      _idleLockTimer ??= Timer(_idleTimeout, _lockDueToInactivity);
    } else {
      _idleLockTimer?.cancel();
      _idleLockTimer = null;
    }

    Widget wrapWithIdleReset(Widget child) {
      return Focus(
        onKeyEvent: (_, __) {
          _resetIdleTimer();
          return KeyEventResult.ignored;
        },
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _resetIdleTimer(),
          onPointerMove: (_) => _resetIdleTimer(),
          onPointerSignal: (_) => _resetIdleTimer(),
          child: child,
        ),
      );
    }

    if (posStore.currentUser?.id == 'pms_pos_manager' && !_auth.canSwitchToPos) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) posStore.clearSessionSilent();
      });
    }

    if (posStore.currentUser != null &&
        !(posStore.currentUser?.id == 'pms_pos_manager' && !_auth.canSwitchToPos)) {
      return wrapWithIdleReset(
        PosMainLayout(
          onSwitchToPms: _auth.isAuthenticated
              ? () {
                  posStore.clearSessionSilent();
                  _navigateTo(
                    AuthService.getDefaultRouteForRole(_auth.currentUser.role),
                  );
                }
              : null,
          onSignOut: () async {
            await posStore.logout();
            await _auth.logout();
            if (mounted) {
              setState(() => _selectedIndex = 10);
            }
          },
        ),
      );
    }

    if (!_auth.isAuthenticated) {
      return Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          leading: Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Image.asset(
              'assets/images/logo.png',
              width: 32,
              height: 32,
              errorBuilder: (_, __, ___) => Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppTheme.primaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.villa, color: Colors.white, size: 19),
              ),
            ),
          ),
          title: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Hotel Varkala Park International', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
              Text('Hotel PMS & Operations Portal', style: TextStyle(fontSize: 10.5, color: AppTheme.textSecondary)),
            ],
          ),
        ),
        body: Center(
          child: LoginScreen(
            key: ValueKey('gate_login_${_auth.isAuthenticated}_${posStore.currentUser?.id ?? 'none'}'),
            auth: _auth,
            onAuthenticated: (route) {
              setState(() {
                _selectedIndex = route;
              });
            },
          ),
        ),
      );
    }

    final user = _auth.currentUser;
    final allowedRoutes = AuthService.getAllowedRoutesForRole(user.role);
    final homeIndex = AuthService.getDefaultRouteForRole(user.role);

    return Focus(
      onKeyEvent: (_, __) {
        _resetIdleTimer();
        return KeyEventResult.ignored;
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _resetIdleTimer(),
        onPointerSignal: (_) => _resetIdleTimer(),
        child: LayoutBuilder(
        builder: (context, constraints) {
        final isDesktop = constraints.maxWidth > 960;

        return Scaffold(
          key: _scaffoldKey,
          backgroundColor: AppTheme.background,
          drawer: isDesktop
              ? null
              : Drawer(
                  width: 248,
                  backgroundColor: AppTheme.surface,
                  child: SafeArea(child: _buildSidebarContent(allowedRoutes, homeIndex)),
                ),
          body: SafeArea(
            bottom: false,
            child: Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Stitch Windows 11 Fluent Fixed Top Header (h = 52)
                    _buildTopHeader(constraints.maxWidth, isDesktop, homeIndex, user),

                    // 2. Sidebar + Active Canvas
                    Expanded(
                      child: Row(
                        children: [
                          if (isDesktop)
                            Container(
                              width: 240,
                              decoration: const BoxDecoration(
                                color: AppTheme.surface,
                                border: Border(right: BorderSide(color: AppTheme.border, width: 1)),
                              ),
                              child: _buildSidebarContent(allowedRoutes, homeIndex),
                            ),
                          Expanded(
                            child: Container(
                              color: AppTheme.background,
                              alignment: Alignment.topCenter,
                              child: SelectionArea(child: _buildActiveScreen()),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                // Top-Right Profile Switch & User Account Dropdown
                if (_showUserDropdown) ...[
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _showUserDropdown = false),
                    ),
                  ),
                  Positioned(
                    top: 54,
                    right: constraints.maxWidth < 600 ? 8 : 14,
                    width: constraints.maxWidth < 360 ? (constraints.maxWidth - 16) : 280,
                    child: _buildUserDropdownMenu(user),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
    ),
    );
  }


  Widget _buildTopHeader(double viewportWidth, bool isDesktop, int homeIndex, UserProfile user) {
    final isMobile = viewportWidth < 600;

    return Container(
      width: double.infinity,
      height: 52,
      padding: EdgeInsets.symmetric(horizontal: isMobile ? 8 : 16),
      decoration: const BoxDecoration(
        color: AppTheme.surface,
        border: Border(bottom: BorderSide(color: AppTheme.borderStrong, width: 1)),
        boxShadow: [BoxShadow(color: Color(0x06000000), blurRadius: 4, offset: Offset(0, 1))],
      ),
      child: Row(
        children: [
          // Left Side: Hamburger + Brand + Online Badge
          Flexible(
            flex: 4,
            fit: FlexFit.loose,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isDesktop)
                  IconButton(
                    icon: const Icon(Icons.menu, size: 22, color: AppTheme.textPrimary),
                    tooltip: 'Open navigation menu',
                    onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                  ),
                Flexible(
                  fit: FlexFit.loose,
                  child: InkWell(
                    onTap: () => _navigateTo(homeIndex),
                    borderRadius: BorderRadius.circular(8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Image.asset(
                          'assets/images/logo.png',
                          semanticLabel: 'Hotel Varkala Park International Logo',
                          width: 26,
                          height: 26,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: AppTheme.primaryContainer,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: const Icon(Icons.villa, color: Colors.white, size: 15),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          fit: FlexFit.loose,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: viewportWidth < 380
                                  ? 100
                                  : (viewportWidth < 500
                                      ? 130
                                      : (viewportWidth < 700
                                          ? 170
                                          : (viewportWidth < 1200 ? 180 : 240))),
                            ),
                            child: Text(
                              viewportWidth < 400
                                  ? 'Varkala Park'
                                  : (viewportWidth < 600
                                      ? 'Hotel Varkala Park'
                                      : 'Hotel Varkala Park International'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textPrimary,
                                  letterSpacing: -0.2),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (viewportWidth >= 560) ...[
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: _showOfflineQueueDialog,
                    borderRadius: BorderRadius.circular(20),
                    child: Tooltip(
                      message: _offline.pendingCount > 0
                          ? '${_offline.pendingCount} offline actions queued. Click to view or discard duplicates.'
                          : 'Offline Sync Queue: Clear. Click to inspect.',
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: (_offline.pendingCount > 0
                              ? Colors.amber.shade100
                              : AppTheme.secondaryContainer.withValues(alpha: 0.55)),
                          borderRadius: BorderRadius.circular(20),
                          border: _offline.pendingCount > 0
                              ? Border.all(color: Colors.amber.shade400, width: 1)
                              : null,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircleAvatar(
                              radius: 3,
                              backgroundColor: _offline.pendingCount > 0
                                  ? Colors.amber.shade700
                                  : (_realtime.isConnected
                                      ? AppTheme.cleanGreen
                                      : AppTheme.primaryContainer),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _offline.pendingCount > 0
                                  ? 'Queued (${_offline.pendingCount})'
                                  : (_realtime.isConnected ? 'Live Sync' : 'Online'),
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: _offline.pendingCount > 0
                                    ? Colors.amber.shade900
                                    : AppTheme.onSecondaryContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Center: Flexible Search Bar on Desktop
          if (_auth.canSearch && isDesktop)
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Align(
                  alignment: Alignment.center,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                        maxWidth: viewportWidth < 1320 ? 220 : 300),
                    child: UniversalSearchBar(
                      auth: _auth,
                      onNavigate: _navigateTo,
                      onOpenNewReservation: _openNewBookingModal,
                      onOpenRoleSwitcher: () =>
                          setState(() => _showUserDropdown = !_showUserDropdown),
                    ),
                  ),
                ),
              ),
            )
          else
            const Spacer(),

          // Right Side: Bell, My Account, Sign Out
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Live Notifications Bell
              Stack(
                clipBehavior: Clip.none,
                children: [
                  IconButton(
                    onPressed: _showNotificationsDialog,
                    icon: const Icon(Icons.notifications_none, size: 20, color: AppTheme.textSecondary),
                    tooltip: 'Live System Notifications',
                    padding: EdgeInsets.zero,
                    constraints: BoxConstraints(
                        minWidth: isMobile ? 34 : 38,
                        minHeight: isMobile ? 34 : 38),
                  ),
                  if (_realtime.unreadCount > 0)
                    Positioned(
                      right: 4,
                      top: 4,
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(
                            color: AppTheme.errorRed,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${_realtime.unreadCount}',
                            style: const TextStyle(
                                fontSize: 8.5,
                                color: Colors.white,
                                fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 4),

              // User Avatar / My Account
              Tooltip(
                message: '${user.name} (${user.title}) — My Account',
                child: InkWell(
                  onTap: () => setState(() => _showUserDropdown = !_showUserDropdown),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                        horizontal: viewportWidth >= 1100 ? 8 : 4, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFCBD5E1), width: 1.2),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          user.icon,
                          size: 15,
                          color: const Color(0xFF1E293B),
                        ),
                        if (viewportWidth >= 1100) ...[
                          const SizedBox(width: 5),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 110),
                            child: Text(
                              user.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF1E293B)),
                            ),
                          ),
                          const SizedBox(width: 2),
                          const Icon(Icons.keyboard_arrow_down,
                              size: 15, color: Color(0xFF475569)),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (viewportWidth >= 900) ...[
                const SizedBox(width: 6),
                Tooltip(
                  message: 'Lock Screen & Sign Out',
                  child: InkWell(
                    onTap: () async {
                      await context.read<POSStore>().logout();
                      await _auth.logout();
                      if (mounted) {
                        setState(() {
                          _showUserDropdown = false;
                          _selectedIndex = 10;
                        });
                      }
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFCA5A5)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.lock_outline, size: 14, color: Color(0xFFC62828)),
                          if (viewportWidth >= 1060) ...[
                            const SizedBox(width: 4),
                            const Text(
                              'Lock / Sign Out',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFC62828),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }


  Widget _buildSidebarContent(List<int> allowedRoutes, int homeIndex) {
    final visibleItems = _navConfigs.where((c) => allowedRoutes.contains(c.index)).toList();

    return Column(
      children: [
        // Role-Filtered Navigation List
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            children: [
              ...visibleItems.where((item) => item.index != 13).map((item) => _navItem(item.index, item.icon, item.label)),
              if (visibleItems.any((item) => item.index == 13)) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Divider(height: 1, color: AppTheme.border),
                ),
                _navItem(13, Icons.local_bar_outlined, 'Bar & Restaurant POS', accentIcon: true),
              ],
            ],
          ),
        ),
      ],
    );
  }


  Widget _buildUserDropdownMenu(UserProfile user) {
    return Container(
      padding: const EdgeInsets.all(8),
      constraints: const BoxConstraints(maxHeight: 460),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.borderStrong),
        boxShadow: const [
          BoxShadow(
            color: Color(0x22000000),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // User info header
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceLow.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFCBD5E1), width: 1.2),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        user.icon,
                        size: 16,
                        color: const Color(0xFF1E293B),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.name,
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 1),
                          Row(
                            children: [
                              Text(
                                'ID: ${user.loginId.toUpperCase()}',
                                style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppTheme.primary),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(
                                  color: AppTheme.primaryContainer.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  user.roleCode,
                                  style: const TextStyle(fontSize: 8.5, fontWeight: FontWeight.w700, color: AppTheme.textSecondary),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 8),

              // Prominent Immediate Sign Out Button
              InkWell(
                onTap: () async {
                  setState(() => _showUserDropdown = false);
                  await _auth.logout();
                  if (!mounted) return;
                  setState(() {
                    _selectedIndex = 10;
                  });
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppTheme.errorRedLight,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.errorRed.withValues(alpha: 0.3)),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.logout, size: 15, color: AppTheme.errorRed),
                          SizedBox(width: 8),
                          Text('Sign Out', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.errorRed)),
                        ],
                      ),
                      Text('End Session', style: TextStyle(fontSize: 10, color: AppTheme.errorRed)),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 6),
              const Divider(height: 1, color: AppTheme.border),
              const SizedBox(height: 4),

              // Change Password
              InkWell(
                onTap: () {
                  setState(() => _showUserDropdown = false);
                  _openChangePasswordDialog();
                },
                borderRadius: BorderRadius.circular(8),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                  child: Row(
                    children: [
                      Icon(Icons.lock_outline, size: 15, color: AppTheme.primary),
                      SizedBox(width: 8),
                      Text('Change My Password', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                    ],
                  ),
                ),
              ),

              if (_auth.currentUser.role == UserRole.superAdmin) ...[
                const SizedBox(height: 6),
                InkWell(
                  onTap: () {
                    setState(() => _showUserDropdown = false);
                    _navigateTo(12);
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.admin_panel_settings_outlined, size: 15, color: Color(0xFF38BDF8)),
                        SizedBox(width: 8),
                        Text('Super Admin Master Console', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.white)),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }


  Widget _navItem(int index, IconData icon, String label, {bool accentIcon = false}) {
    final isSelected = _selectedIndex == index;
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Material(
        color: isSelected ? AppTheme.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: () {
            try {
              if (_scaffoldKey.currentState?.isDrawerOpen == true) {
                _scaffoldKey.currentState?.closeDrawer();
              }
              Navigator.of(context, rootNavigator: true).maybePop();
            } catch (_) {}
            _navigateTo(index);
          },
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: isSelected
                      ? Colors.white
                      : (accentIcon ? AppTheme.primary : AppTheme.textSecondary),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                      color: isSelected ? Colors.white : AppTheme.textSecondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

}
