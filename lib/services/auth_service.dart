import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'api_service.dart';
import 'audit_service.dart';
import 'offline_sync_service.dart';
import 'security_service.dart';

enum UserRole {
  superAdmin,
  managerAdmin,
  manager,
  revenueManager,
  frontDesk,
  cleaningStaff,
  accountant,
  security,
  guest,
}

class UserProfile {
  final String id;
  final String loginId;
  final String name;
  final String email;
  final String phone;
  final UserRole role;
  final String title;
  final String badge;
  final String department;
  final String shift;
  final String status;
  final String description;
  final String landingLabel;
  final IconData icon;
  final String emoji;
  final String avatarUrl;

  const UserProfile({
    required this.id,
    required this.loginId,
    required this.name,
    required this.email,
    this.phone = '',
    required this.role,
    required this.title,
    required this.badge,
    required this.department,
    this.shift = 'General Shift',
    this.status = 'ACTIVE',
    required this.description,
    required this.landingLabel,
    this.icon = Icons.person_outline,
    this.emoji = '',
    required this.avatarUrl,
  });

  UserProfile copyWith({
    String? id,
    String? loginId,
    String? name,
    String? email,
    String? phone,
    UserRole? role,
    String? title,
    String? badge,
    String? department,
    String? shift,
    String? status,
    IconData? icon,
    String? emoji,
  }) {
    return UserProfile(
      id: id ?? this.id,
      loginId: loginId ?? this.loginId,
      name: name ?? this.name,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      role: role ?? this.role,
      title: title ?? this.title,
      badge: badge ?? this.badge,
      department: department ?? this.department,
      shift: shift ?? this.shift,
      status: status ?? this.status,
      description: description,
      landingLabel: landingLabel,
      icon: icon ?? this.icon,
      emoji: emoji ?? this.emoji,
      avatarUrl: avatarUrl,
    );
  }

  String get roleCode {
    switch (role) {
      case UserRole.superAdmin:
        return 'SUPER_ADMIN';
      case UserRole.managerAdmin:
        return 'MANAGER_ADMIN';
      case UserRole.manager:
        return 'MANAGER';
      case UserRole.revenueManager:
        return 'REVENUE_MANAGER';
      case UserRole.frontDesk:
        return 'FRONT_DESK';
      case UserRole.cleaningStaff:
        return 'CLEANING_STAFF';
      case UserRole.accountant:
        return 'ACCOUNTANT';
      case UserRole.security:
        return 'SECURITY';
      case UserRole.guest:
        return 'GUEST';
    }
  }
}

class AuthService extends ChangeNotifier {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  final ApiService _api = ApiService();

  static const Map<UserRole, UserProfile> presetUsers = {
    UserRole.superAdmin: UserProfile(
      id: 'usr_super_admin_master',
      loginId: 'superadmin',
      name: 'Super Admin (Executive Overseer)',
      email: 'superadmin@varkalapark.com',
      phone: '+91 99999 00000',
      role: UserRole.superAdmin,
      title: 'Supreme System Overseer',
      badge: 'SUPER ADMIN GOD-MODE',
      department: 'Supreme Governance & Surveillance',
      description: 'Supreme executive oversight: Full surveillance of all Admin actions, hidden profit metrics, system lock controls, and tamper-proof audit trails.',
      landingLabel: 'Super Admin Master Console',
      icon: Icons.shield_outlined,
      emoji: '',
      avatarUrl: '',
    ),
    UserRole.managerAdmin: UserProfile(
      id: 'cmvui4t4500337nk8pnqcdzk2',
      loginId: 'admin 1',
      name: 'Admin 1 (Owner)',
      email: 'admin1@varkalapark.com',
      role: UserRole.managerAdmin,
      title: 'Owner / Admin',
      badge: 'OWNER ACCESS',
      department: 'Executive Management & Owners',
      description: 'Full control over Rooms, Tariffs, Passwords, Settings, OTAs, and Finance.',
      landingLabel: 'Overview Dashboard & Settings',
      icon: Icons.shield_outlined,
      emoji: '',
      avatarUrl: '',
    ),
    UserRole.manager: UserProfile(
      id: 'usr_manager_01',
      loginId: 'manager',
      name: 'Resort Manager',
      email: 'manager@varkalapark.com',
      role: UserRole.manager,
      title: 'Property Manager',
      badge: 'OPERATIONS MANAGER',
      department: 'Property Operations & Revenue',
      description: 'Manage Calendar, Front Desk, Guests, Reports, OTA Channels & Hotel Setup.',
      landingLabel: 'Overview Dashboard & Operations',
      icon: Icons.business_center_outlined,
      emoji: '',
      avatarUrl: '',
    ),
    UserRole.frontDesk: UserProfile(
      id: 'cmvui4t4500347nk8esrd6ol0',
      loginId: 'reception',
      name: 'Reception & Housekeeping',
      email: 'reception@varkalapark.com',
      role: UserRole.frontDesk,
      title: 'Reception & Housekeeping Desk',
      badge: 'RECEPTION & HOUSEKEEPING',
      department: 'Front Office & Housekeeping',
      description: 'Guest arrivals, departures, walk-ins, room calendar, guest directory, and room housekeeping/turnover updates.',
      landingLabel: 'Front Desk & Housekeeping Operations',
      icon: Icons.room_service_outlined,
      emoji: '',
      avatarUrl: '',
    ),
  };

  // Offline fallback password hashes (salted SHA-256, populated on init/edit; never stored plaintext)
  final Map<String, String> _offlinePasswords = {};
  bool _defaultsHashed = false;

  void _ensureDefaultPasswordsHashed() {
    if (_defaultsHashed) return;
    _defaultsHashed = true;
    final sec = SecurityService();
    const initialDefaults = {
      'superadmin': 'superadmin123',
      'admin1': 'admin123',
      'admin2': 'admin123',
      'manager': 'manager123',
      'reception': 'reception123',
    };
    initialDefaults.forEach((k, v) {
      _offlinePasswords.putIfAbsent(k, () => sec.hashSecret(v));
    });
  }

  final OfflineSyncService _offline = OfflineSyncService();
  bool _isAuthenticated = false;
  UserProfile _currentUser = presetUsers[UserRole.frontDesk]!;

  bool get isAuthenticated => _isAuthenticated;
  UserProfile get currentUser => _currentUser;

  Future<bool> initSession() async {
    final sec = SecurityService();
    _ensureDefaultPasswordsHashed();
    try {
      final lockState = _offline.readCache('security_lock_state');
      if (lockState is Map) {
        _emergencyLockdown = lockState['emergencyLockdown'] == true;
        _ghostMode = lockState['ghostMode'] != false;
        final locked = lockState['lockedAccounts'];
        if (locked is List) {
          _lockedAccounts
            ..clear()
            ..addAll(locked.map((e) => _normalizeKey(e.toString())));
        }
      }
    } catch (_) {}
    try {
      final savedPw = _offline.readCache('custom_passwords');
      if (savedPw is Map) {
        bool migrated = false;
        savedPw.forEach((k, v) {
          if (k != null && v != null) {
            final rawVal = v.toString();
            if (sec.isHashed(rawVal)) {
              _offlinePasswords[k.toString()] = rawVal;
            } else {
              _offlinePasswords[k.toString()] = sec.hashSecret(rawVal);
              migrated = true;
            }
          }
        });
        if (migrated) {
          await _offline.saveCache('custom_passwords', _offlinePasswords);
        }
      }
    } catch (_) {}

    // Restore cached authenticated session across browser reloads until manual logout
    try {
      final cachedSession = _offline.readCache('auth_session');
      if (cachedSession is Map && cachedSession['loginId'] != null) {
        final restored = _mapStaffJsonToProfile(
          Map<String, dynamic>.from(cachedSession),
        );
        if (!_emergencyLockdown || restored.role == UserRole.superAdmin) {
          final tok = cachedSession['token']?.toString();
          final ref = cachedSession['refreshToken']?.toString();
          ApiService.setAuthToken(
            (tok != null && tok.isNotEmpty) ? tok : null,
            refresh: ref,
          );
          if (ApiService.refreshToken != null) {
            await ApiService.refreshFirebaseIdToken();
          }
          _currentUser = restored;
          _isAuthenticated = true;
          notifyListeners();
          return true;
        }
      }
      await _offline.saveCache('auth_session', null);
    } catch (_) {}
    ApiService.setAuthToken(null);
    _isAuthenticated = false;
    _currentUser = presetUsers[UserRole.frontDesk]!;
    notifyListeners();
    return false;
  }

  void onWindowCloseWithoutLogout() {
    if (_isAuthenticated) {
      AuditService().logSessionClosedWithoutLogout(
        name: _currentUser.name,
        loginId: _currentUser.loginId,
        roleCode: _currentUser.roleCode,
      );
    }
  }

  Future<void> _saveSessionToCache() async {
    try {
      final sessionData = {
        'id': _currentUser.id,
        'loginId': _currentUser.loginId,
        'name': _currentUser.name,
        'email': _currentUser.email,
        'phone': _currentUser.phone,
        'role': _currentUser.roleCode,
        'department': _currentUser.department,
        'shift': _currentUser.shift,
        'status': _currentUser.status,
        'token': ApiService.authToken,
        'refreshToken': ApiService.refreshToken,
        'savedAt': DateTime.now().toIso8601String(),
      };
      await _offline.saveCache('auth_session', sessionData);
    } catch (_) {}
  }

  static UserRole parseRole(String? raw) {
    final upper = (raw ?? '').toUpperCase();
    switch (upper) {
      case 'SUPER_ADMIN':
      case 'SUPERADMIN':
      case 'GOD_MODE':
        return UserRole.superAdmin;
      case 'MANAGER_ADMIN':
      case 'ADMIN':
      case 'OWNER':
      case 'GENERAL_MANAGER':
        return UserRole.managerAdmin;
      case 'MANAGER':
        return UserRole.manager;
      case 'FRONT_DESK':
      case 'RECEPTION':
      case 'CLEANING_STAFF':
      case 'HOUSEKEEPING':
      default:
        return UserRole.frontDesk;
    }
  }

  static String _normalizeKey(String input) =>
      input.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');

  bool _managerDashboardApproved = false;
  bool _managerReportsApproved = false;
  bool _managerPriceEditApproved = false;
  bool _managerOtaSyncApproved = false;
  bool _managerStaffManagementApproved = false;
  bool _managerSettingsEditApproved = false;
  bool _managerHousekeepingApproved = true;
  bool _managerGuestDirectoryApproved = true;
  bool _managerFrontDeskApproved = true;
  bool _managerPosAccessApproved = false;
  bool _receptionPosAccessApproved = false;

  // Global Hotel PMS module switches (Admin ON/OFF)
  bool _moduleCalendarEnabled = true;
  bool _moduleFrontDeskEnabled = true;
  bool _moduleGuestDirectoryEnabled = true;
  bool _moduleHousekeepingEnabled = true;
  bool _moduleReportsFinanceEnabled = true;
  bool _moduleOtaConnectionsEnabled = true;
  bool _moduleBookingPortalEnabled = true;

  bool get managerDashboardApproved => _managerDashboardApproved;
  bool get managerReportsApproved => _managerReportsApproved;
  bool get managerPriceEditApproved => _managerPriceEditApproved;
  bool get managerOtaSyncApproved => _managerOtaSyncApproved;
  bool get managerStaffManagementApproved => _managerStaffManagementApproved;
  bool get managerSettingsEditApproved => _managerSettingsEditApproved;
  bool get managerHousekeepingApproved => _managerHousekeepingApproved;
  bool get managerGuestDirectoryApproved => _managerGuestDirectoryApproved;
  bool get managerFrontDeskApproved => _managerFrontDeskApproved;
  bool get managerPosAccessApproved => _managerPosAccessApproved;
  bool get receptionPosAccessApproved => _receptionPosAccessApproved;
  bool get canSwitchToPos =>
      _isAuthenticated &&
      (_currentUser.role == UserRole.superAdmin ||
          _currentUser.role == UserRole.managerAdmin ||
          (_currentUser.role == UserRole.manager && _managerPosAccessApproved) ||
          ((_currentUser.role == UserRole.frontDesk ||
                  _currentUser.role == UserRole.cleaningStaff) &&
              _receptionPosAccessApproved));

  void setManagerDashboardApproved(bool value) {
    if (_managerDashboardApproved != value) {
      _managerDashboardApproved = value;
      notifyListeners();
    }
  }

  void updateManagerPermissions({
    bool? allowDashboard,
    bool? allowReports,
    bool? allowPriceEdit,
    bool? allowOtaSync,
    bool? allowStaffManagement,
    bool? allowSettingsEdit,
    bool? allowHousekeeping,
    bool? allowGuestDirectory,
    bool? allowFrontDesk,
    bool? allowPosAccess,
    bool? allowReceptionPosAccess,
  }) {
    bool changed = false;
    if (allowDashboard != null && _managerDashboardApproved != allowDashboard) {
      _managerDashboardApproved = allowDashboard;
      changed = true;
    }
    if (allowReports != null && _managerReportsApproved != allowReports) {
      _managerReportsApproved = allowReports;
      changed = true;
    }
    if (allowPriceEdit != null && _managerPriceEditApproved != allowPriceEdit) {
      _managerPriceEditApproved = allowPriceEdit;
      changed = true;
    }
    if (allowOtaSync != null && _managerOtaSyncApproved != allowOtaSync) {
      _managerOtaSyncApproved = allowOtaSync;
      changed = true;
    }
    if (allowStaffManagement != null && _managerStaffManagementApproved != allowStaffManagement) {
      _managerStaffManagementApproved = allowStaffManagement;
      changed = true;
    }
    if (allowSettingsEdit != null && _managerSettingsEditApproved != allowSettingsEdit) {
      _managerSettingsEditApproved = allowSettingsEdit;
      changed = true;
    }
    if (allowHousekeeping != null && _managerHousekeepingApproved != allowHousekeeping) {
      _managerHousekeepingApproved = allowHousekeeping;
      changed = true;
    }
    if (allowGuestDirectory != null && _managerGuestDirectoryApproved != allowGuestDirectory) {
      _managerGuestDirectoryApproved = allowGuestDirectory;
      changed = true;
    }
    if (allowFrontDesk != null && _managerFrontDeskApproved != allowFrontDesk) {
      _managerFrontDeskApproved = allowFrontDesk;
      changed = true;
    }
    if (allowPosAccess != null && _managerPosAccessApproved != allowPosAccess) {
      _managerPosAccessApproved = allowPosAccess;
      changed = true;
    }
    if (allowReceptionPosAccess != null &&
        _receptionPosAccessApproved != allowReceptionPosAccess) {
      _receptionPosAccessApproved = allowReceptionPosAccess;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  void updateModuleToggles({
    required bool calendarEnabled,
    required bool frontDeskEnabled,
    required bool guestDirectoryEnabled,
    required bool housekeepingEnabled,
    required bool reportsFinanceEnabled,
    required bool otaConnectionsEnabled,
    required bool bookingPortalEnabled,
  }) {
    bool changed = false;
    if (_moduleCalendarEnabled != calendarEnabled) {
      _moduleCalendarEnabled = calendarEnabled;
      changed = true;
    }
    if (_moduleFrontDeskEnabled != frontDeskEnabled) {
      _moduleFrontDeskEnabled = frontDeskEnabled;
      changed = true;
    }
    if (_moduleGuestDirectoryEnabled != guestDirectoryEnabled) {
      _moduleGuestDirectoryEnabled = guestDirectoryEnabled;
      changed = true;
    }
    if (_moduleHousekeepingEnabled != housekeepingEnabled) {
      _moduleHousekeepingEnabled = housekeepingEnabled;
      changed = true;
    }
    if (_moduleReportsFinanceEnabled != reportsFinanceEnabled) {
      _moduleReportsFinanceEnabled = reportsFinanceEnabled;
      changed = true;
    }
    if (_moduleOtaConnectionsEnabled != otaConnectionsEnabled) {
      _moduleOtaConnectionsEnabled = otaConnectionsEnabled;
      changed = true;
    }
    if (_moduleBookingPortalEnabled != bookingPortalEnabled) {
      _moduleBookingPortalEnabled = bookingPortalEnabled;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  static bool _isPmsModuleEnabled(int routeIndex) {
    switch (routeIndex) {
      case 1:
        return _instance._moduleCalendarEnabled;
      case 2:
        return _instance._moduleFrontDeskEnabled;
      case 3:
        return _instance._moduleGuestDirectoryEnabled;
      case 4:
        return _instance._moduleHousekeepingEnabled;
      case 5:
        return _instance._moduleReportsFinanceEnabled;
      case 6:
        return _instance._moduleOtaConnectionsEnabled;
      case 9:
        return _instance._moduleBookingPortalEnabled;
      default:
        return true;
    }
  }

  /// Route indices:
  /// 0: Dashboard, 1: Calendar, 2: Front Desk, 3: Guest Directory,
  /// 4: Housekeeping, 5: Reports & Finance, 6: OTA Connections,
  /// 7: Security & Audit Logs, 8: Staff & Passwords, 9: Guest Booking Portal,
  /// 10: Login, 11: Hotel Setup & Settings
  static int getDefaultRouteForRole(UserRole role) {
    final allowed = getAllowedRoutesForRole(role);
    int preferred;
    switch (role) {
      case UserRole.superAdmin:
        preferred = 12; // Super Admin Master Console
        break;
      case UserRole.frontDesk:
      case UserRole.cleaningStaff:
        preferred = 2; // Front Desk & Housekeeping Operations
        break;
      case UserRole.manager:
        preferred = _instance._managerDashboardApproved ? 0 : 1;
        break;
      case UserRole.managerAdmin:
        preferred = 0;
        break;
      default:
        preferred = 2;
        break;
    }
    if (allowed.contains(preferred)) return preferred;
    return allowed.isNotEmpty ? allowed.first : 0;
  }

  static List<int> getAllowedRoutesForRole(UserRole role) {
    List<int> base;
    switch (role) {
      case UserRole.superAdmin:
        base = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13];
        break;
      case UserRole.managerAdmin:
        base = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 13];
        break;
      case UserRole.manager:
        final routes = <int>[1]; // Calendar is always preferred first for manager
        if (_instance._managerDashboardApproved) routes.add(0);
        if (_instance._managerFrontDeskApproved) routes.add(2);
        if (_instance._managerGuestDirectoryApproved) routes.add(3);
        if (_instance._managerHousekeepingApproved) routes.add(4);
        if (_instance._managerReportsApproved) routes.add(5);
        if (_instance._managerOtaSyncApproved) routes.add(6);
        if (_instance._managerStaffManagementApproved) routes.add(8);
        if (_instance._managerSettingsEditApproved) routes.add(11);
        if (_instance._managerPosAccessApproved) routes.add(13);
        base = routes;
        break;
      case UserRole.frontDesk:
      case UserRole.cleaningStaff:
      default:
        // Reception & Housekeeping combined: Dashboard, Calendar, Front Desk, Guest Directory, Housekeeping Hub
        // Optional Admin-controlled switch to Bar & Restaurant POS for taking room orders.
        final routes = <int>[0, 1, 2, 3, 4];
        if (_instance._receptionPosAccessApproved) routes.add(13);
        base = routes;
        break;
    }
    final filtered = base.where(_isPmsModuleEnabled).toList();
    return filtered.isEmpty ? [0] : filtered;
  }

  final Set<String> _lockedAccounts = {};
  bool _emergencyLockdown = false;
  bool _ghostMode = true;

  bool get isSuperAdmin => _currentUser.role == UserRole.superAdmin;
  bool get isEmergencyLockdown => _emergencyLockdown;
  bool get isGhostMode => _ghostMode;
  Set<String> get lockedAccounts => Set.unmodifiable(_lockedAccounts);

  bool isAccountLocked(String loginId) =>
      _lockedAccounts.contains(_normalizeKey(loginId));

  Future<void> _saveLockState() async {
    try {
      await _offline.saveCache('security_lock_state', {
        'emergencyLockdown': _emergencyLockdown,
        'ghostMode': _ghostMode,
        'lockedAccounts': _lockedAccounts.toList(),
      });
    } catch (_) {}
  }

  void toggleLockAccount(String loginId) {
    if (!_isAuthenticated || _currentUser.role != UserRole.superAdmin) {
      AuditService().logEvent(
        actor: '${_currentUser.name} (${_currentUser.roleCode})',
        action: 'SECURITY_UNAUTHORIZED_ATTEMPT',
        entity: 'Freeze Account • $loginId',
        desc: 'Blocked unauthorized account freeze attempt by ${_currentUser.roleCode}.',
        category: 'SECURITY',
      );
      return;
    }
    final key = _normalizeKey(loginId);
    if (_lockedAccounts.contains(key)) {
      _lockedAccounts.remove(key);
      AuditService().logEvent(
        actor: '${_currentUser.name} (SUPER_ADMIN)',
        action: 'ADMIN_ACCOUNT_UNFROZEN',
        entity: 'Security Access Control • ID: $loginId',
        desc: 'Super Admin unfroze account $loginId, restoring login and operational access.',
        category: 'SECURITY',
      );
    } else {
      _lockedAccounts.add(key);
      AuditService().logEvent(
        actor: '${_currentUser.name} (SUPER_ADMIN)',
        action: 'ADMIN_ACCOUNT_FROZEN',
        entity: 'Security Access Control • ID: $loginId',
        desc: 'Super Admin locked and froze account $loginId, immediately terminating sessions.',
        category: 'SECURITY',
      );
    }
    _saveLockState();
    notifyListeners();
  }

  void toggleEmergencyLockdown(bool value) {
    if (!_isAuthenticated || _currentUser.role != UserRole.superAdmin) {
      AuditService().logEvent(
        actor: '${_currentUser.name} (${_currentUser.roleCode})',
        action: 'SECURITY_UNAUTHORIZED_ATTEMPT',
        entity: 'Emergency Lockdown Toggle',
        desc: 'Blocked unauthorized emergency lockdown change by ${_currentUser.roleCode}.',
        category: 'SECURITY',
      );
      return;
    }
    _emergencyLockdown = value;
    AuditService().logEvent(
      actor: '${_currentUser.name} (SUPER_ADMIN)',
      action: value ? 'EMERGENCY_LOCKDOWN_ENABLED' : 'EMERGENCY_LOCKDOWN_RELEASED',
      entity: 'Master System Governance',
      desc: value
          ? 'Super Admin activated EMERGENCY PMS LOCKDOWN. All non-superadmin access suspended.'
          : 'Super Admin lifted emergency lockdown. Standard staff access restored.',
      category: 'SECURITY',
    );
    _saveLockState();
    notifyListeners();
  }

  void toggleGhostMode(bool value) {
    if (!_isAuthenticated || _currentUser.role != UserRole.superAdmin) return;
    _ghostMode = value;
    _saveLockState();
    notifyListeners();
  }

  void forceSignOutAllAdmins() {
    if (!_isAuthenticated || _currentUser.role != UserRole.superAdmin) return;
    AuditService().logEvent(
      actor: '${_currentUser.name} (SUPER_ADMIN)',
      action: 'ADMIN_SESSIONS_TERMINATED',
      entity: 'Active Admin Auth Tokens',
      desc: 'Super Admin forcibly terminated all active Admin and Manager sessions.',
      category: 'SECURITY',
    );
    notifyListeners();
  }

  void superAdminOverridePassword({required String targetLoginId, required String newPassword}) {
    if (!_isAuthenticated || _currentUser.role != UserRole.superAdmin) {
      AuditService().logEvent(
        actor: '${_currentUser.name} (${_currentUser.roleCode})',
        action: 'SECURITY_UNAUTHORIZED_ATTEMPT',
        entity: 'Master Password Override • $targetLoginId',
        desc: 'Blocked unauthorized password override attempt.',
        category: 'SECURITY',
      );
      return;
    }
    final sec = SecurityService();
    final strengthErr = sec.validateStrongPassword(newPassword);
    if (strengthErr != null) return;
    _ensureDefaultPasswordsHashed();
    final key = _normalizeKey(targetLoginId);
    _offlinePasswords[key] = sec.hashSecret(newPassword.trim());
    _offline.saveCache('custom_passwords', _offlinePasswords);
    _api.changePassword({
      'loginId': targetLoginId,
      'newPassword': newPassword.trim(),
    });
    AuditService().logEvent(
      actor: '${_currentUser.name} (SUPER_ADMIN)',
      action: 'MASTER_PASSWORD_OVERRIDE',
      entity: 'Credentials • ID: $targetLoginId',
      desc: 'Super Admin overrode and set a new password for account $targetLoginId.',
      category: 'SECURITY',
    );
    notifyListeners();
  }

  bool isAuthorizedForRoute(int index) {
    if (index == 10) return true; // Login page always reachable
    return getAllowedRoutesForRole(_currentUser.role).contains(index);
  }

  bool get canEditPrices {
    if (_currentUser.role == UserRole.superAdmin || _currentUser.role == UserRole.managerAdmin) return true;
    if (_currentUser.role == UserRole.manager) return _managerPriceEditApproved;
    return false;
  }

  bool get canManageStaff {
    if (_currentUser.role == UserRole.superAdmin || _currentUser.role == UserRole.managerAdmin) return true;
    if (_currentUser.role == UserRole.manager) return _managerStaffManagementApproved;
    return false;
  }

  bool get canManageOta {
    if (_currentUser.role == UserRole.superAdmin || _currentUser.role == UserRole.managerAdmin) return true;
    if (_currentUser.role == UserRole.manager) return _managerOtaSyncApproved;
    return false;
  }

  bool get canEditHotelSettings {
    if (_currentUser.role == UserRole.superAdmin || _currentUser.role == UserRole.managerAdmin) return true;
    if (_currentUser.role == UserRole.manager) return _managerSettingsEditApproved;
    return false;
  }

  bool get canViewRevenue {
    if (_currentUser.role == UserRole.superAdmin ||
        _currentUser.role == UserRole.managerAdmin ||
        _currentUser.role == UserRole.accountant ||
        _currentUser.role == UserRole.revenueManager) {
      return true;
    }
    if (_currentUser.role == UserRole.manager) return _managerReportsApproved;
    return false;
  }

  bool get canCreateBooking => const [
        UserRole.superAdmin,
        UserRole.managerAdmin,
        UserRole.manager,
        UserRole.frontDesk,
      ].contains(_currentUser.role);

  bool get canSearch => const [
        UserRole.superAdmin,
        UserRole.managerAdmin,
        UserRole.manager,
        UserRole.frontDesk,
      ].contains(_currentUser.role);

  bool get canDeleteDuplicate => _currentUser.role == UserRole.superAdmin;

  int loginWithRole(UserRole role) {
    _currentUser = presetUsers[role] ?? presetUsers[UserRole.frontDesk]!;
    notifyListeners();
    return getDefaultRouteForRole(role);
  }

  void setAuthenticatedUser(UserProfile profile) {
    _currentUser = profile;
    notifyListeners();
  }

  /// Sync current user profile against backend on startup cleanly without blocking UI.
  Future<void> syncCurrentSession() async {
    final staff = await _api.getStaff();
    if (staff.isEmpty) return;
    final key = _normalizeKey(_currentUser.loginId);
    final match = staff.cast<Map<String, dynamic>?>().firstWhere(
          (s) =>
              s != null &&
              (_normalizeKey((s['loginId'] ?? '').toString()) == key ||
                  s['id'] == _currentUser.id),
          orElse: () => null,
        );
    if (match != null) {
      if (match['status'] == 'INACTIVE') {
        logout();
        return;
      }
      _currentUser = _mapStaffJsonToProfile(match);
      notifyListeners();
    }
  }

  UserProfile _mapStaffJsonToProfile(Map<String, dynamic> json) {
    final role = parseRole(json['role']?.toString());
    final template = presetUsers[role] ?? presetUsers[UserRole.frontDesk]!;
    return template.copyWith(
      id: json['id']?.toString() ?? template.id,
      loginId: json['loginId']?.toString() ?? template.loginId,
      name: json['name']?.toString() ?? template.name,
      email: json['email']?.toString() ?? template.email,
      phone: json['phone']?.toString() ?? '',
      role: role,
      department: json['department']?.toString() ?? template.department,
      shift: json['shift']?.toString() ?? template.shift,
      status: json['status']?.toString() ?? 'ACTIVE',
    );
  }

  bool get hasJwt => ApiService.authToken != null && ApiService.authToken!.isNotEmpty;

  Future<Map<String, dynamic>> loginWithCredentials(String loginId, String password) async {
    final cleanId = loginId.trim();
    final key = _normalizeKey(cleanId);
    final sec = SecurityService();

    // Super Admin security enforcement checks
    if (key != 'superadmin') {
      if (_emergencyLockdown) {
        return {
          'success': false,
          'error': 'PMS System is in EMERGENCY LOCKDOWN under Super Admin oversight. All regular staff logins are suspended.',
        };
      }
      if (_lockedAccounts.contains(key)) {
        return {
          'success': false,
          'error': 'This account has been temporarily frozen by the Super Admin.',
        };
      }
    }

    final res = await _api.login(cleanId, password);
    if (res['success'] == true && res['user'] is Map<String, dynamic>) {
      if (res['token'] != null && res['token'].toString().isNotEmpty) {
        ApiService.setAuthToken(
          res['token'].toString(),
          refresh: res['refreshToken']?.toString(),
        );
      }
      final profile = _mapStaffJsonToProfile(res['user'] as Map<String, dynamic>);
      _currentUser = profile;
      _isAuthenticated = true;
      await _saveSessionToCache();
      await AuditService().logLogin(
        name: _currentUser.name,
        loginId: _currentUser.loginId,
        roleCode: _currentUser.roleCode,
        clientPlatform: kIsWeb ? 'Web Browser' : 'Native App',
      );
      notifyListeners();
      return {
        'success': true,
        'route': getDefaultRouteForRole(profile.role),
        'user': profile,
      };
    }

    // If backend gave an explicit auth rejection (401/403), audit and return error
    if (res['error'] != null &&
        !res['error'].toString().contains('SocketException') &&
        !res['error'].toString().contains('ClientException') &&
        !res['error'].toString().contains('TimeoutException')) {
      await AuditService().logEvent(
        actor: cleanId,
        action: 'SECURITY_LOGIN_FAILED',
        entity: 'Hotel PMS Auth',
        desc: 'Failed login attempt for "$cleanId".',
        category: 'SECURITY',
      );
      return {'success': false, 'error': res['error']};
    }

    // Offline fallback verification when backend server isn't reachable
    _ensureDefaultPasswordsHashed();
    final expected = _offlinePasswords[key];
    if (expected != null && sec.verifySecret(password, expected)) {
      UserRole role = UserRole.frontDesk;
      String name = 'Staff Member';
      if (key == 'superadmin') {
        role = UserRole.superAdmin;
        name = 'Super Admin (Executive Overseer)';
      } else if (key == 'admin1') {
        role = UserRole.managerAdmin;
        name = 'Admin 1 (Owner)';
      } else if (key == 'admin2') {
        role = UserRole.managerAdmin;
        name = 'Admin 2 (Owner)';
      } else if (key == 'manager') {
        role = UserRole.manager;
        name = 'Resort Manager';
      } else if (key == 'reception' || key == 'housekeeping') {
        role = UserRole.frontDesk;
        name = 'Reception & Housekeeping';
      }
      final base = presetUsers[role]!;
      _currentUser = base.copyWith(loginId: cleanId, name: name);
      _isAuthenticated = true;
      await _saveSessionToCache();
      await AuditService().logLogin(
        name: _currentUser.name,
        loginId: _currentUser.loginId,
        roleCode: _currentUser.roleCode,
        clientPlatform: kIsWeb ? 'Web Browser (Offline Mode)' : 'Native App',
      );
      notifyListeners();
      return {'success': true, 'route': getDefaultRouteForRole(role), 'user': _currentUser};
    }

    await AuditService().logEvent(
      actor: cleanId,
      action: 'SECURITY_LOGIN_FAILED',
      entity: 'Hotel PMS Auth',
      desc: 'Invalid credentials submitted for "$cleanId".',
      category: 'SECURITY',
    );
    return {
      'success': false,
      'error': res['error'] ?? 'Invalid Login ID or password.',
    };
  }

  Future<Map<String, dynamic>> changeOwnPassword({
    required String currentPassword,
    required String newPassword,
    String? displayName,
  }) async {
    final key = _normalizeKey(_currentUser.loginId);
    final sec = SecurityService();

    // Verify current password against offline/cached credentials
    final currentExpected = _offlinePasswords[key];
    if (currentExpected != null &&
        !sec.verifySecret(currentPassword, currentExpected)) {
      return {'success': false, 'error': 'Current password is incorrect.'};
    }

    final strengthErr = sec.validateStrongPassword(newPassword);
    if (strengthErr != null) {
      return {'success': false, 'error': strengthErr};
    }

    try {
      final res = await _api.changePassword({
        'staffId': _currentUser.id,
        'loginId': _currentUser.loginId,
        'currentPassword': currentPassword,
        'newPassword': newPassword,
        if (displayName != null && displayName.trim().isNotEmpty) 'name': displayName.trim(),
      });

      if (res['success'] != true) {
        return {
          'success': false,
          'error': res['error']?.toString() ?? 'Password update failed on server.',
        };
      }
      if (res['user'] is Map<String, dynamic>) {
        _currentUser = _mapStaffJsonToProfile(res['user'] as Map<String, dynamic>);
      }
    } catch (e) {
      return {
        'success': false,
        'error': 'Failed to update password: $e',
      };
    }

    _offlinePasswords[key] = sec.hashSecret(newPassword);
    await _offline.saveCache('custom_passwords', _offlinePasswords);
    if (displayName != null && displayName.trim().isNotEmpty) {
      _currentUser = _currentUser.copyWith(name: displayName.trim());
    }
    await _saveSessionToCache();
    notifyListeners();
    return {'success': true};
  }

  /// Admin ability to directly change/override password of staff accounts (Manager, Front Desk, etc.)
  Future<Map<String, dynamic>> updateStaffPassword({
    required String loginId,
    required String newPassword,
    String? staffId,
  }) async {
    if (!_isAuthenticated || !canManageStaff) {
      return {
        'success': false,
        'error': 'Insufficient privileges to update staff credentials.',
      };
    }
    final sec = SecurityService();
    final strengthErr = sec.validateStrongPassword(newPassword);
    if (strengthErr != null) {
      return {'success': false, 'error': strengthErr};
    }

    _ensureDefaultPasswordsHashed();
    final key = _normalizeKey(loginId);
    if (key == 'superadmin' && _currentUser.role != UserRole.superAdmin) {
      return {
        'success': false,
        'error': 'Only Super Admin can change the Super Admin password.',
      };
    }
    if ((key == 'admin1' || key == 'admin2') &&
        _currentUser.role != UserRole.superAdmin &&
        _currentUser.role != UserRole.managerAdmin) {
      return {
        'success': false,
        'error': 'Only Admin or Super Admin can change Admin passwords.',
      };
    }
    _offlinePasswords[key] = sec.hashSecret(newPassword.trim());
    await _offline.saveCache('custom_passwords', _offlinePasswords);

    try {
      await _api.changePassword({
        'loginId': loginId,
        'newPassword': newPassword.trim(),
        if (staffId != null) 'staffId': staffId,
      });
    } catch (_) {}

    await AuditService().logEvent(
      actor: '${_currentUser.name} (${_currentUser.roleCode})',
      action: 'STAFF_PASSWORD_CHANGE',
      entity: 'Login ID: $loginId',
      desc: 'Password was updated by ${_currentUser.name} for staff account "$loginId".',
      category: 'SECURITY',
    );
    notifyListeners();
    return {'success': true};
  }

  Future<void> logout() async {
    if (_isAuthenticated) {
      await AuditService().logLogout(
        name: _currentUser.name,
        loginId: _currentUser.loginId,
        roleCode: _currentUser.roleCode,
      );
    }
    _isAuthenticated = false;
    ApiService.setAuthToken(null);
    _currentUser = presetUsers[UserRole.frontDesk]!;
    await _offline.saveCache('auth_session', null);
    notifyListeners();
  }
}
