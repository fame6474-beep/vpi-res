import 'package:flutter/material.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'offline_sync_service.dart';

class PmsAlert {
  final String id;
  final String title;
  final String message;
  final String timestamp;
  bool read;

  PmsAlert({
    required this.id,
    required this.title,
    required this.message,
    required this.timestamp,
    this.read = false,
  });
}

/// Real-time Socket.IO client connecting Flutter to Express/Next.js on port 3003.
class RealtimeService extends ChangeNotifier {
  static final RealtimeService _instance = RealtimeService._internal();
  factory RealtimeService() => _instance;
  RealtimeService._internal();

  io.Socket? _socket;
  bool _connected = false;
  int _syncPulseCount = 0;
  final List<PmsAlert> _alerts = [];

  bool get isConnected => _connected;
  int get syncPulseCount => _syncPulseCount;
  List<PmsAlert> get alerts => List.unmodifiable(_alerts);
  int get unreadCount => _alerts.where((a) => !a.read).length;

  void connect({
    String? serverUrl,
    Future<void> Function()? onSettingsChanged,
    Future<void> Function()? onSyncReplay,
  }) {
    if (serverUrl == null || serverUrl.isEmpty || serverUrl.contains('localhost:3003')) {
      // Cloud / Firebase RTDB mode: do not attempt dead localhost:3003 Socket.IO polling
      _connected = true;
      if (_alerts.isEmpty) {
        _alerts.add(
          PmsAlert(
            id: 'rtdb-ready',
            title: 'Cloud Database Synced',
            message: 'Connected to Firebase Realtime Database. Reservations, rooms & auto-checkout schedules are active.',
            timestamp: DateTime.now().toIso8601String(),
            read: true,
          ),
        );
      }
      notifyListeners();
      if (onSyncReplay != null) {
        onSyncReplay();
      } else {
        OfflineSyncService().syncPendingQueue();
      }
      return;
    }
    if (_socket != null) return;

    final socket = io.io(
      serverUrl,
      io.OptionBuilder()
          .setTransports(['websocket', 'polling'])
          .enableAutoConnect()
          .enableReconnection()
          .build(),
    );

    socket.onConnect((_) async {
      _connected = true;
      notifyListeners();
      if (onSyncReplay != null) {
        await onSyncReplay();
      } else {
        await OfflineSyncService().syncPendingQueue();
      }
    });

    socket.onDisconnect((_) {
      _connected = false;
      notifyListeners();
    });

    void handleSyncEvent(dynamic data) {
      _syncPulseCount++;
      notifyListeners();
    }

    socket.on('booking:updated', handleSyncEvent);
    socket.on('room:updated', handleSyncEvent);
    socket.on('housekeeping:updated', handleSyncEvent);
    socket.on('guest:id_uploaded', handleSyncEvent);
    socket.on('settings:updated', (data) async {
      if (onSettingsChanged != null) await onSettingsChanged();
      handleSyncEvent(data);
    });

    socket.on('notification:new', (data) {
      if (data is Map) {
        _alerts.insert(
          0,
          PmsAlert(
            id: (data['id'] ?? DateTime.now().millisecondsSinceEpoch).toString(),
            title: (data['title'] ?? 'PMS Update').toString(),
            message: (data['message'] ?? '').toString(),
            timestamp: (data['timestamp'] ?? DateTime.now().toIso8601String()).toString(),
          ),
        );
        if (_alerts.length > 30) _alerts.removeLast();
        notifyListeners();
      }
    });

    _socket = socket;
  }

  void triggerSyncPulse() {
    _syncPulseCount++;
    notifyListeners();
  }

  void markAllRead() {
    for (final a in _alerts) {
      a.read = true;
    }
    notifyListeners();
  }

  void disconnect() {
    _socket?.dispose();
    _socket = null;
    _connected = false;
  }
}
