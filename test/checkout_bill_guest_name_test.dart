import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:varkala_park/models/models.dart';
import 'package:varkala_park/pos/models/models.dart';
import 'package:varkala_park/pos/screens/billing_screen.dart';
import 'package:varkala_park/pos/state/pos_store.dart';
import 'package:varkala_park/services/api_service.dart';
import 'package:varkala_park/widgets/pdf_preview_dialog.dart';
import 'package:varkala_park/widgets/reservation_detail_dialog.dart';

void main() {
  group('Hotel Room Checkout Bill Guest Name', () {
    test('Reservation.effectiveInvoiceGuestName uses override without changing booking guestName', () {
      final base = Reservation(
        id: 'res_test_1',
        reservationNumber: 'VP-2026-9001',
        guestName: 'Arjun Nair',
        guestEmail: 'arjun@example.com',
        guestPhone: '9876543210',
        adults: 2,
        children: 0,
        checkInDate: '2026-12-15',
        checkOutDate: '2026-12-16',
        status: 'CHECKED_OUT',
        totalAmount: 2100,
        paymentStatus: 'PAID',
        roomNumber: '101',
        roomTypeName: 'Deluxe AC',
        channelName: 'Direct Portal',
        channelCode: 'DIRECT',
      );

      expect(base.effectiveInvoiceGuestName, equals('Arjun Nair'));
      expect(base.toJson().containsKey('invoiceGuestName'), isFalse);

      final overridden = base.copyWith(invoiceGuestName: 'Travancore Travels Pvt Ltd');
      expect(overridden.guestName, equals('Arjun Nair'));
      expect(overridden.effectiveInvoiceGuestName, equals('Travancore Travels Pvt Ltd'));

      final roundTripped = Reservation.fromJson(overridden.toJson());
      expect(roundTripped.guestName, equals('Arjun Nair'));
      expect(roundTripped.invoiceGuestName, equals('Travancore Travels Pvt Ltd'));
      expect(roundTripped.effectiveInvoiceGuestName, equals('Travancore Travels Pvt Ltd'));

      final cleared = overridden.copyWith(clearInvoiceGuestName: true);
      expect(cleared.invoiceGuestName, isNull);
      expect(cleared.effectiveInvoiceGuestName, equals('Arjun Nair'));
    });

    testWidgets('PdfPreviewDialog hides guest name editor when not a checkout bill', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PdfPreviewDialog(
              bytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46]),
              fileName: 'Audit_Report.pdf',
              title: 'Hotel Rooms Financial Audit Preview',
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Edit Guest Name'), findsNothing);
      expect(find.text('Checkout Bill Guest: '), findsNothing);
    });

    testWidgets('PdfPreviewDialog allows editing and resetting guest name on hotel checkout bills', (tester) async {
      String? regeneratedWith;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PdfPreviewDialog(
              bytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46]),
              fileName: 'Invoice_VP-2026-9001.pdf',
              title: 'Tax Invoice Preview — #VP-2026-9001',
              initialInvoiceGuestName: 'Arjun Nair',
              defaultInvoiceGuestName: 'Arjun Nair',
              onRegenerateWithGuestName: (editedName) async {
                regeneratedWith = editedName;
                return Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31]);
              },
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Checkout Bill Guest: '), findsOneWidget);
      expect(find.text('Arjun Nair'), findsOneWidget);
      expect(find.text('Edit Guest Name'), findsOneWidget);
      expect(find.text('Reset'), findsNothing);

      await tester.tap(find.text('Edit Guest Name'));
      await tester.pump();

      final editorField = tester.widget<TextField>(find.byType(TextField));
      expect(editorField.keyboardType, equals(TextInputType.multiline));
      expect(editorField.textInputAction, equals(TextInputAction.newline));
      expect(editorField.onSubmitted, isNull);
      expect(editorField.maxLines, greaterThan(1));

      await tester.enterText(
        find.byType(TextField),
        'Suvadeep Basu\nTeressa Holidays',
      );
      await tester.tap(find.text('Update Bill'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(regeneratedWith, equals('Suvadeep Basu\nTeressa Holidays'));
      expect(find.text('Suvadeep Basu\nTeressa Holidays'), findsOneWidget);
      expect(find.text('Reset'), findsOneWidget);

      await tester.tap(find.text('Reset'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(regeneratedWith, equals('Arjun Nair'));
      expect(find.text('Arjun Nair'), findsOneWidget);
      expect(find.text('Reset'), findsNothing);
    });

    testWidgets('Checked-out ReservationDetailDialog exposes Edit Bill Name even after checkout', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      expect(ApiService.sanitizeCasePreservingKey('res_AbC-123#/? '), equals('res_AbC-123'));

      final pastCheckedOut = Reservation(
        id: 'res_past_checked_out_1',
        reservationNumber: 'VP-2026-7788',
        guestName: 'Meera Menon',
        guestEmail: 'meera@example.com',
        guestPhone: '9876543210',
        adults: 2,
        children: 0,
        checkInDate: '2026-12-01',
        checkOutDate: '2026-12-03',
        status: 'CHECKED_OUT',
        totalAmount: 4200,
        paymentStatus: 'PAID',
        roomNumber: '101',
        roomTypeName: 'Deluxe AC Room',
        channelName: 'Direct Portal',
        channelCode: 'DIRECT',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReservationDetailDialog(
              reservation: pastCheckedOut,
              onRefresh: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Process Check-Out'), findsNothing);
      expect(find.text('Bill Holder Name'), findsOneWidget);
      expect(find.text('Edit Bill Name'), findsOneWidget);

      await tester.tap(find.text('Edit Bill Name'));
      await tester.pump();

      expect(find.text('Edit Checkout Bill Holder Name'), findsOneWidget);
      expect(find.text('Save Bill Name'), findsOneWidget);
      final modalField = tester.widget<TextField>(find.byType(TextField));
      expect(modalField.keyboardType, equals(TextInputType.multiline));
      expect(modalField.textInputAction, equals(TextInputAction.newline));
      expect(modalField.onSubmitted, isNull);
      expect(tester.takeException(), isNull);
    });
  });

  group('Detailed Report Checkout Payment Mode & Occupancy Summary', () {
    test('stayDays & effectiveCheckoutPaymentMethod resolve explicit, notes, and fallback values', () {
      final explicit = Reservation(
        id: 'r1',
        reservationNumber: 'VP-2026-1001',
        guestName: 'Kiran',
        guestEmail: '',
        adults: 2,
        children: 0,
        checkInDate: '2026-12-10',
        checkOutDate: '2026-12-13',
        status: 'CHECKED_OUT',
        totalAmount: 6300,
        paymentStatus: 'PAID',
        roomNumber: '101',
        roomTypeName: 'Deluxe AC',
        channelName: 'Direct Portal',
        channelCode: 'DIRECT',
        checkoutPaymentMethod: 'Card',
      );
      expect(explicit.stayDays, equals(3));
      expect(explicit.effectiveCheckoutPaymentMethod, equals('Card'));

      final fromNotes = Reservation.fromJson({
        'id': 'r2',
        'reservationNumber': 'VP-2026-1002',
        'guestName': 'Meera',
        'guestEmail': '',
        'adults': 1,
        'children': 0,
        'checkInDate': '2026-12-15',
        'checkOutDate': '2026-12-16',
        'status': 'CHECKED_OUT',
        'totalAmount': 2100,
        'paymentStatus': 'PAID',
        'roomNumber': '102',
        'roomTypeName': 'Deluxe AC',
        'channelName': 'Direct Portal',
        'channelCode': 'DIRECT',
        'checkoutNotes': 'Collected ₹350 via Cash at Check-Out',
      });
      expect(fromNotes.stayDays, equals(1));
      expect(fromNotes.effectiveCheckoutPaymentMethod, equals('Cash'));

      final prepaid = fromNotes.copyWith(
        checkoutNotes: '',
        clearInvoiceGuestName: false,
      );
      expect(prepaid.effectiveCheckoutPaymentMethod, equals('Pre-Paid'));
    });

    test('Reservation.summarizeOccupancy aggregates rooms occupied & stay days per guest/group', () {
      final grpA = Reservation(
        id: 'g1',
        reservationNumber: 'VP-2026-8001-A',
        guestName: 'Sabari Group',
        guestEmail: '',
        adults: 2,
        children: 0,
        checkInDate: '2026-12-12',
        checkOutDate: '2026-12-14',
        status: 'CHECKED_OUT',
        totalAmount: 4200,
        paymentStatus: 'PAID',
        roomNumber: '201',
        roomTypeName: 'Deluxe AC',
        channelName: 'Direct Portal',
        channelCode: 'DIRECT',
        groupId: 'VP-2026-8001',
        checkoutPaymentMethod: 'UPI',
      );
      final grpB = grpA.copyWith(
        id: 'g2',
        reservationNumber: 'VP-2026-8001-B',
        roomNumber: '202',
      );
      final cancelled = grpA.copyWith(
        id: 'c1',
        reservationNumber: 'VP-2026-9999',
        guestName: 'Cancelled Guest',
        status: 'CANCELLED',
        roomNumber: '105',
      );

      final summaries = Reservation.summarizeOccupancy([grpA, grpB, cancelled]);
      expect(summaries.length, equals(1));
      expect(summaries.first.guestName, equals('Sabari Group'));
      expect(summaries.first.roomsOccupiedCount, equals(2));
      expect(summaries.first.roomNumbers, equals(['201', '202']));
      expect(summaries.first.daysPerStay, equals(2));
      expect(summaries.first.totalRoomDays, equals(4));
      expect(summaries.first.checkoutPaymentMode, equals('UPI'));
      expect(summaries.first.totalBilling, equals(8400));
    });

    test('Room.otaMappings serializes cleanly and preserves per-room OTA channel IDs', () {
      final room = Room.fromJson({
        'id': 'r101',
        'roomNumber': '101',
        'floor': 1,
        'status': 'CLEAN',
        'roomTypeName': 'Deluxe AC Room',
        'basePrice': 2000,
        'otaMappings': {
          'booking': '9481023-101',
          'agoda': '8849102-101',
          'airbnb': 'https://www.airbnb.com/calendar/ical/101.ics',
        },
      });
      expect(room.otaMappings['booking'], equals('9481023-101'));
      expect(room.otaMappings['agoda'], equals('8849102-101'));
      expect(room.otaMappings['airbnb'], contains('airbnb.com'));

      final roundTripped = Room.fromJson(room.toJson());
      expect(roundTripped.otaMappings, equals(room.otaMappings));
    });

    test('Bar snacks (Roasted Nuts / Masala Peanuts) stay attributed to Bar consistently', () {
      final store = POSStore();
      final snackOrder = BillOrder(
        id: 'BAR-655AA',
        section: 'restaurant', // simulate legacy order saved with kitchen-routing section
        venueId: 'local_bar',
        venueName: 'Regular Bar',
        tableNumber: 'BAR-1',
        items: const [
          {
            'name': 'Roasted Nuts / Masala Peanuts',
            'quantity': 3,
            'price': 20.0,
            'section': 'bar',
            'type': 'kitchen',
            'isAlcohol': false,
          },
        ],
        subtotal: 60.0,
        cgst: 1.5,
        sgst: 1.5,
        serviceCharge: 0.0,
        total: 63.0,
        paymentMethod: 'UPI',
        status: 'paid',
        createdAt: DateTime.now(),
        cashierName: 'Tester',
      );
      expect(store.isBarOrderItem(snackOrder.items.first, snackOrder.section), isTrue);
      final split = store.computeSectionBreakdown(snackOrder);
      expect(split.barTotal, equals(63.0));
      expect(split.kitchenTotal, equals(0.0));
    });

    testWidgets('BillingScreen renders and scrolls cleanly at 390x844 mobile viewport', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = POSStore();
      await tester.pumpWidget(
        ChangeNotifierProvider<POSStore>.value(
          value: store,
          child: const MaterialApp(
            home: Scaffold(
              body: BillingScreen(),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Bills & Receipt History'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Hotel Room Bill Number Editing & Partial / Full Payment', () {
    test('Reservation partial payment, extra charge settlement, and JSON round-trip', () {
      final pending = Reservation(
        id: 'res_pay_1',
        reservationNumber: 'VP-2026-9910',
        guestName: 'Meera Nair',
        guestEmail: 'meera@example.com',
        adults: 2,
        children: 0,
        checkInDate: '2026-12-21',
        checkOutDate: '2026-12-22',
        status: 'CHECKED_IN',
        totalAmount: 2100,
        paymentStatus: 'PENDING',
        roomNumber: '105',
        roomTypeName: 'Deluxe AC Room',
        channelName: 'Direct Portal',
        channelCode: 'DIRECT',
        extraCharges: const [
          {'description': 'POS Room Charge', 'amount': 300.0, 'settled': false},
        ],
      );

      expect(pending.isPaid, isFalse);
      expect(pending.isPartial, isFalse);
      expect(pending.grandTotal, equals(2400));
      expect(pending.effectivePaidTotal, equals(0));
      expect(pending.unpaidBalanceTotal, equals(2400));

      final partial = pending.copyWith(
        paymentStatus: 'PARTIAL',
        paidAmount: 1000,
        checkoutPaymentMethod: 'UPI',
        paymentHistory: const [
          {'amount': 1000.0, 'method': 'UPI', 'type': 'PARTIAL', 'date': '2026-12-21T10:00:00Z'},
        ],
      );
      expect(partial.isPartial, isTrue);
      expect(partial.effectivePaidTotal, equals(1000));
      expect(partial.unpaidRoomAmount, equals(1100));
      expect(partial.unpaidBalanceTotal, equals(1400));
      expect(partial.effectiveCheckoutPaymentMethod, equals('UPI'));

      final roundTripped = Reservation.fromJson(partial.toJson());
      expect(roundTripped.paidAmount, equals(1000));
      expect(roundTripped.paymentHistory.length, equals(1));
      expect(roundTripped.unpaidBalanceTotal, equals(1400));

      final partialOverflow = partial.copyWith(paidAmount: 2200);
      expect(partialOverflow.partialExtrasCredit, equals(100));
      expect(partialOverflow.unpaidBalanceTotal, equals(200));

      final clearedInv = partial.copyWith(invoiceNumber: 'GST/26-27/105')
          .copyWith(clearInvoiceNumber: true);
      expect(clearedInv.invoiceNumber, isNull);
    });

    testWidgets('PdfPreviewDialog allows editing and resetting Bill Number', (tester) async {
      String? savedNumber;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PdfPreviewDialog(
              bytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46]),
              fileName: 'Invoice_VP-2026-9001.pdf',
              title: 'Tax Invoice Preview — #VP-2026-9001',
              initialInvoiceGuestName: 'Arjun Nair',
              defaultInvoiceGuestName: 'Arjun Nair',
              onRegenerateWithGuestName: (_) async =>
                  Uint8List.fromList([0x25, 0x50, 0x44, 0x46]),
              initialInvoiceNumber: 'VP-INV-0278',
              defaultInvoiceNumber: 'VP-INV-0278',
              onRegenerateWithInvoiceNumber: (numStr) async {
                savedNumber = numStr;
                return Uint8List.fromList([0x25, 0x50, 0x44, 0x46, 0x2D, 0x32]);
              },
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('VP-INV-0278'), findsOneWidget);
      expect(find.text('Edit Bill No.'), findsOneWidget);

      await tester.tap(find.text('Edit Bill No.'));
      await tester.pump();

      await tester.enterText(find.byType(TextField), 'GST-2026-501');
      await tester.tap(find.text('Update Bill No.'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(savedNumber, equals('GST-2026-501'));
      expect(find.text('GST-2026-501'), findsOneWidget);
      expect(find.text('Reset Auto'), findsOneWidget);

      await tester.tap(find.text('Reset Auto'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(savedNumber, equals(''));
      expect(find.text('VP-INV-0278'), findsOneWidget);
    });

    testWidgets('ReservationDetailDialog shows Edit Bill No. and Mark Paid / Partial for pending folio', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final pendingRes = Reservation(
        id: 'res_pending_detail_1',
        reservationNumber: 'VP-2026-8094',
        guestName: 'Suvadeep Basu',
        guestEmail: 'suvadeep@example.com',
        guestPhone: '9846566765',
        adults: 2,
        children: 0,
        checkInDate: '2026-12-21',
        checkOutDate: '2026-12-22',
        status: 'CHECKED_IN',
        totalAmount: 2100,
        paymentStatus: 'PENDING',
        roomNumber: '105',
        roomTypeName: 'Deluxe AC Room',
        channelName: 'Direct Guest Portal',
        channelCode: 'DIRECT',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReservationDetailDialog(
              reservation: pendingRes,
              onRefresh: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Edit Bill No.'), findsOneWidget);
      expect(find.text('Mark Paid / Partial'), findsOneWidget);
      expect(find.text('Bill / Invoice No.'), findsOneWidget);

      await tester.tap(find.text('Mark Paid / Partial'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Receive Payment / Mark Paid'), findsOneWidget);
      expect(find.text('Pay Partial Amount'), findsOneWidget);
      expect(find.text('Mark Full Paid (₹2,100)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
