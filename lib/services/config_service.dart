import 'package:flutter/material.dart';
import '../models/models.dart';
import 'api_service.dart';
import 'auth_service.dart';
import 'offline_sync_service.dart';

/// Singleton configuration store synchronized with Next.js `/api/settings`.
class ConfigService extends ChangeNotifier {
  static final ConfigService _instance = ConfigService._internal();
  factory ConfigService() => _instance;
  ConfigService._internal() {
    ApiService.onRoomUpdated = (room) => updateRoom(room);
    ApiService.onRoomsUpdated = (roomsList) => setRooms(roomsList);
    ApiService.onChannelsUpdated = (channelsList) => setChannels(channelsList);
  }

  final ApiService _api = ApiService();

  PropertySettings _property = const PropertySettings();
  List<RoomCatalogItem> _roomCatalog = List.from(ApiService.roomCatalog);
  List<Room> _rooms = List.from(ApiService.fallbackRooms);
  List<OtaChannel> _channels = List.from(ApiService.defaultChannels);

  PropertySettings get property => _property;
  List<RoomCatalogItem> get roomCatalog => _roomCatalog;
  List<Room> get rooms => _rooms;
  List<OtaChannel> get channels => _channels;
  List<OtaChannel> get activeChannels => _channels.where((c) => c.isActive).toList();

  double get gstPercent => _property.gstPercent;
  double get gstRate => _property.gstPercent / 100.0;
  bool get gstInclusive => _property.gstInclusive;
  String get gstNumber => _property.gstNumber;
  int get nextInvoiceSequence => _property.nextInvoiceSequence;
  String get invoicePrefix => _property.invoicePrefix;
  bool get allowRateReduction => _property.allowRateReduction;
  bool get allowManagerDashboard => _property.allowManagerDashboard;
  bool get allowManagerReports => _property.allowManagerReports;
  bool get allowManagerPriceEdit => _property.allowManagerPriceEdit;
  bool get allowManagerOtaSync => _property.allowManagerOtaSync;
  bool get allowManagerStaffManagement => _property.allowManagerStaffManagement;
  bool get allowManagerSettingsEdit => _property.allowManagerSettingsEdit;
  bool get allowManagerHousekeeping => _property.allowManagerHousekeeping;
  bool get allowManagerGuestDirectory => _property.allowManagerGuestDirectory;
  bool get allowManagerFrontDesk => _property.allowManagerFrontDesk;
  bool get allowManagerPosAccess => _property.allowManagerPosAccess;
  bool get allowReceptionPosAccess => _property.allowReceptionPosAccess;

  void _syncAuthPermissions(PropertySettings p) {
    ApiService.configuredCheckOutTime = p.checkOutTime;
    ApiService.configuredGstPercent = p.gstPercent;
    AuthService().updateManagerPermissions(
      allowDashboard: p.allowManagerDashboard,
      allowReports: p.allowManagerReports,
      allowPriceEdit: p.allowManagerPriceEdit,
      allowOtaSync: p.allowManagerOtaSync,
      allowStaffManagement: p.allowManagerStaffManagement,
      allowSettingsEdit: p.allowManagerSettingsEdit,
      allowHousekeeping: p.allowManagerHousekeeping,
      allowGuestDirectory: p.allowManagerGuestDirectory,
      allowFrontDesk: p.allowManagerFrontDesk,
      allowPosAccess: p.allowManagerPosAccess,
      allowReceptionPosAccess: p.allowReceptionPosAccess,
    );
    AuthService().updateModuleToggles(
      calendarEnabled: p.calendarEnabled,
      frontDeskEnabled: p.frontDeskEnabled,
      guestDirectoryEnabled: p.guestDirectoryEnabled,
      housekeepingEnabled: p.housekeepingEnabled,
      reportsFinanceEnabled: p.reportsFinanceEnabled,
      otaConnectionsEnabled: p.otaConnectionsEnabled,
      bookingPortalEnabled: p.bookingPortalEnabled,
    );
  }

  double calculateTax(double subtotal) {
    final rate = gstPercent / 100.0;
    if (rate <= 0) return 0;
    if (gstInclusive) {
      return (subtotal - (subtotal / (1 + rate))).roundToDouble();
    }
    return (subtotal * rate).roundToDouble();
  }

  double calculateGrossTotal(double subtotal) {
    if (gstInclusive) return subtotal.roundToDouble();
    return (subtotal + calculateTax(subtotal)).roundToDouble();
  }

  double extractTaxPortion(double grossTotal) {
    final rate = gstPercent / 100.0;
    if (rate <= 0) return 0;
    return (grossTotal - (grossTotal / (1 + rate))).roundToDouble();
  }

  double extractNetPortion(double grossTotal) {
    return (grossTotal - extractTaxPortion(grossTotal)).roundToDouble();
  }

  Future<String> allocateInvoiceNumber() async {
    final seq = _property.nextInvoiceSequence;
    final invNumber = _property.formatInvoiceNumber(seq);
    await updateSettings({'nextInvoiceSequence': seq + 1});
    return invNumber;
  }

  Future<void> _saveToLocalCache() async {
    try {
      await OfflineSyncService().saveCache('settings', {
        'success': true,
        'property': _property.toJson(),
        'roomTypes': _roomCatalog.map((r) => r.toJson()).toList(),
      });
      await OfflineSyncService().saveCache(
        'rooms',
        _rooms.map((r) => r.toJson()).toList(),
      );
    } catch (_) {}
  }

  void updateRoom(Room updated) {
    final idx = _rooms.indexWhere((r) => r.id == updated.id || r.roomNumber == updated.roomNumber);
    if (idx != -1) {
      _rooms[idx] = updated;
    } else {
      _rooms.add(updated);
    }
    _saveToLocalCache();
    notifyListeners();
  }

  void setRooms(List<Room> newRooms) {
    _rooms = List.from(newRooms);
    _saveToLocalCache();
    notifyListeners();
  }

  void setChannels(List<OtaChannel> newChannels) {
    _channels = List.from(newChannels);
    notifyListeners();
  }

  Future<void> applySnapshot({
    PropertySettings? property,
    List<RoomCatalogItem>? roomCatalog,
    List<Room>? rooms,
    List<OtaChannel>? channels,
  }) async {
    if (property != null) {
      _property = property;
      _syncAuthPermissions(_property);
    }
    if (roomCatalog != null && roomCatalog.isNotEmpty) {
      _roomCatalog = List.from(roomCatalog);
    }
    if (rooms != null && rooms.isNotEmpty) {
      _rooms = List.from(rooms);
    }
    if (channels != null && channels.isNotEmpty) {
      _channels = List.from(channels);
    }
    await _saveToLocalCache();
    notifyListeners();
  }

  Future<void> refresh() async {
    try {
      final cached = OfflineSyncService().readCache('settings');
      if (cached is Map<String, dynamic>) {
        if (cached['property'] is Map<String, dynamic>) {
          _property = PropertySettings.fromJson(cached['property']);
        } else if (cached.containsKey('name')) {
          _property = PropertySettings.fromJson(cached);
        }
        _syncAuthPermissions(_property);
        if (cached['roomTypes'] is List && (cached['roomTypes'] as List).isNotEmpty) {
          _roomCatalog = (cached['roomTypes'] as List)
              .map((rt) => RoomCatalogItem.fromJson(rt as Map<String, dynamic>))
              .toList();
        }
      }
      final cachedRooms = OfflineSyncService().readCache('rooms');
      if (cachedRooms is List && cachedRooms.isNotEmpty) {
        _rooms = cachedRooms.map((r) => Room.fromJson(Map<String, dynamic>.from(r as Map))).toList();
      }
      notifyListeners();
    } catch (_) {}

    try {
      final data = await _api.getSettings();
      if (data.isNotEmpty) {
        if (data['property'] is Map<String, dynamic>) {
          _property = PropertySettings.fromJson(data['property']);
        } else if (data.containsKey('name')) {
          _property = PropertySettings.fromJson(data);
        }
        _syncAuthPermissions(_property);
        if (data['roomTypes'] is List && (data['roomTypes'] as List).isNotEmpty) {
          _roomCatalog = (data['roomTypes'] as List)
              .map((rt) => RoomCatalogItem.fromJson(rt as Map<String, dynamic>))
              .toList();
        }
        if (data['rooms'] is List && (data['rooms'] as List).isNotEmpty) {
          final parsed = (data['rooms'] as List)
              .map((rm) => Room.fromJson(rm as Map<String, dynamic>))
              .toList();
          _rooms = parsed;
        }
        if (data['channels'] is List && (data['channels'] as List).isNotEmpty) {
          _channels = (data['channels'] as List)
              .map((ch) => OtaChannel.fromJson(ch as Map<String, dynamic>))
              .toList();
        }
      }
    } catch (_) {}

    try {
      final freshRooms = await _api.getRooms();
      if (freshRooms.isNotEmpty) {
        _rooms = freshRooms;
      }
    } catch (_) {}

    try {
      final freshChannels = await _api.getChannelIntegrations();
      if (freshChannels.isNotEmpty) {
        _channels = freshChannels;
      }
    } catch (_) {}

    _saveToLocalCache();
    notifyListeners();
  }

  Future<Map<String, dynamic>> updateSettings(Map<String, dynamic> updates) async {
    // 1. Optimistically update local property so changes take effect immediately
    _property = _property.copyWithMap(updates);
    _syncAuthPermissions(_property);
    _saveToLocalCache();
    notifyListeners();

    // 2. Persist to API / offline mutation queue
    final res = await _api.saveSettings({'id': _property.id, ...updates});
    if (res['success'] == true && res['property'] is Map<String, dynamic>) {
      _property = PropertySettings.fromJson(res['property']);
      _syncAuthPermissions(_property);
      _saveToLocalCache();
      notifyListeners();
    }
    return res;
  }

  Future<Map<String, dynamic>> saveRoomType(Map<String, dynamic> payload) async {
    final name = payload['name']?.toString() ?? '';
    final code = payload['code']?.toString() ?? '';
    final basePrice = (payload['basePrice'] as num?)?.toDouble() ?? 2000.0;
    final maxOcc = (payload['maxOccupancy'] as num?)?.toInt() ?? 2;
    final units = (payload['totalUnits'] as num?)?.toInt() ?? 3;
    final desc = payload['description']?.toString() ?? '';
    final id = payload['id']?.toString();

    // Optimistically update in _roomCatalog and ApiService.roomCatalog
    int existingIdx = -1;
    if (id != null && id.isNotEmpty) {
      existingIdx = _roomCatalog.indexWhere((r) => r.id == id);
    }
    if (existingIdx == -1 && code.isNotEmpty) {
      existingIdx = _roomCatalog.indexWhere((r) => r.code.toUpperCase() == code.toUpperCase());
    }
    if (existingIdx == -1 && name.isNotEmpty) {
      existingIdx = _roomCatalog.indexWhere((r) => r.name.toLowerCase() == name.toLowerCase());
    }

    if (existingIdx >= 0) {
      final old = _roomCatalog[existingIdx];
      final updated = old.copyWith(
        name: name.isNotEmpty ? name : old.name,
        code: code.isNotEmpty ? code : old.code,
        price: basePrice,
        maxOccupancy: maxOcc,
        totalUnits: units,
        description: desc.isNotEmpty ? desc : old.description,
      );
      _roomCatalog[existingIdx] = updated;
      final apiIdx = ApiService.roomCatalog.indexWhere((r) => r.code == updated.code || r.name == updated.name);
      if (apiIdx >= 0) {
        ApiService.roomCatalog[apiIdx] = updated;
      }
    } else {
      final newItem = RoomCatalogItem(
        id: id ?? 'rc_${DateTime.now().millisecondsSinceEpoch}',
        code: code.isNotEmpty ? code : 'RC',
        name: name,
        description: desc,
        price: basePrice,
        maxOccupancy: maxOcc,
        totalUnits: units,
        imageUrl: 'https://images.unsplash.com/photo-1590490360182-c33d57733427?auto=format&fit=crop&w=800&q=80',
        amenities: ['Air Conditioning', 'Free Wi-Fi', 'Hot Shower'],
      );
      _roomCatalog.add(newItem);
      ApiService.roomCatalog.add(newItem);
    }
    _saveToLocalCache();
    notifyListeners();

    final res = await _api.saveRoomType(payload);
    return res.isNotEmpty ? res : {'success': true};
  }

  Future<bool> deleteRoomType(String id) async {
    _roomCatalog.removeWhere((r) => r.id == id);
    ApiService.roomCatalog.removeWhere((r) => r.id == id);
    _saveToLocalCache();
    notifyListeners();
    return await _api.deleteRoomType(id);
  }
}
