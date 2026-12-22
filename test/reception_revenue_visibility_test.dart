import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:varkala_park/screens/dashboard_screen.dart';
import 'package:varkala_park/services/auth_service.dart';

void main() {
  group('Reception Revenue Visibility', () {
    test('AuthService.canViewRevenue denies Reception & Housekeeping and allows Admin', () {
      final auth = AuthService();

      auth.loginWithRole(UserRole.frontDesk);
      expect(auth.canViewRevenue, isFalse);

      auth.loginWithRole(UserRole.cleaningStaff);
      expect(auth.canViewRevenue, isFalse);

      auth.loginWithRole(UserRole.managerAdmin);
      expect(auth.canViewRevenue, isTrue);

      auth.loginWithRole(UserRole.superAdmin);
      expect(auth.canViewRevenue, isTrue);

      auth.loginWithRole(UserRole.frontDesk);
    });

    testWidgets('DashboardScreen hides Monthly Revenue and Detailed Report from Reception Desk', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = AuthService();
      auth.loginWithRole(UserRole.frontDesk);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DashboardScreen(onNavigate: (_) {}),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Occupancy Rate'), findsOneWidget);
      expect(find.text("Today's Check-ins"), findsOneWidget);
      expect(find.text("Today's Check-outs"), findsOneWidget);
      expect(find.text('Monthly Revenue'), findsNothing);
      expect(find.text('Download Detailed Report'), findsNothing);
      expect(find.text('Download Arrivals Report'), findsNothing);

      // Admin sees Monthly Revenue and Download Detailed Report
      auth.loginWithRole(UserRole.managerAdmin);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DashboardScreen(onNavigate: (_) {}),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Monthly Revenue'), findsOneWidget);
      expect(find.text('Download Detailed Report'), findsOneWidget);
      expect(find.text('Download Arrivals Report'), findsOneWidget);

      auth.loginWithRole(UserRole.frontDesk);
      expect(tester.takeException(), isNull);
    });
  });
}
