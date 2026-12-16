import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:varkala_park/services/auth_service.dart';
import 'package:varkala_park/services/offline_sync_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('vpi_auth_persist_');
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (MethodCall methodCall) async {
      return tempDir.path;
    });
    await OfflineSyncService().init();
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

  test('AuthService stays logged in across old sessions and only clears on manual logout', () async {
    final thirtyDaysAgo = DateTime.now().subtract(const Duration(days: 30));
    await OfflineSyncService().saveCache('auth_session', {
      'id': 'usr_admin_1',
      'loginId': 'admin1',
      'name': 'Admin 1 (Owner)',
      'email': 'admin1@varkalapark.com',
      'role': 'MANAGER_ADMIN',
      'status': 'ACTIVE',
      'savedAt': thirtyDaysAgo.toIso8601String(),
    });

    final auth = AuthService();
    final restored = await auth.initSession();
    expect(restored, isTrue);
    expect(auth.isAuthenticated, isTrue);
    expect(auth.currentUser.loginId, equals('admin1'));

    await auth.logout();
    expect(auth.isAuthenticated, isFalse);
    expect(OfflineSyncService().readCache('auth_session'), isNull);
  });
}
