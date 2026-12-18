import 'package:flutter_test/flutter_test.dart';
import 'package:varkala_park/models/models.dart';
import 'package:varkala_park/services/ota_booking_import_service.dart';

void main() {
  final sampleRooms = [
    Room(
      id: 'r101',
      roomNumber: '101',
      floor: 1,
      status: 'CLEAN',
      roomTypeName: 'Deluxe AC Room',
      basePrice: 2000,
    ),
    Room(
      id: 'r105',
      roomNumber: '105',
      floor: 1,
      status: 'CLEAN',
      roomTypeName: 'Deluxe Non-AC Room',
      basePrice: 1700,
    ),
  ];

  group('Agoda iCal & CSV Booking Import', () {
    test('parseIcalEvents unfolds lines, parses dates, guest names, refs, and cancellations', () {
      const sampleIcs = '''BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//Agoda//YCS//EN
BEGIN:VEVENT
UID:agoda-99887766@agoda.com
DTSTART;VALUE=DATE:20261222
DTEND;VALUE=DATE:20261225
SUMMARY:Reserved - Rahul Verma
DESCRIPTION:Booking ID: 99887766\\nPhone: +91 9876543210\\nEmail: rahul@examp
 le.com
STATUS:CONFIRMED
END:VEVENT
BEGIN:VEVENT
UID:agoda-11223344@agoda.com
DTSTART:20261228T140000Z
DTEND:20261230T110000Z
SUMMARY:Not available
STATUS:CANCELLED
END:VEVENT
END:VCALENDAR''';

      final items = OtaBookingImportService.parseIcalEvents(
        sampleIcs,
        rooms: sampleRooms,
        assignedRoomNumber: '101',
      );

      expect(items.length, equals(2));
      expect(items[0].externalId, equals('99887766'));
      expect(items[0].guestName, equals('Rahul Verma'));
      expect(items[0].guestEmail, equals('rahul@example.com'));
      expect(items[0].guestPhone, equals('+91 9876543210'));
      expect(items[0].checkInDate, equals('2026-12-22'));
      expect(items[0].checkOutDate, equals('2026-12-25'));
      expect(items[0].nights, equals(3));
      expect(items[0].roomNumber, equals('101'));
      expect(items[0].status, equals('CONFIRMED'));
      expect(items[0].channelCode, equals('AGODA'));

      expect(items[1].externalId, equals('agoda-11223344@agoda.com'));
      expect(items[1].guestName, equals('Agoda Booking'));
      expect(items[1].checkInDate, equals('2026-12-28'));
      expect(items[1].checkOutDate, equals('2026-12-30'));
      expect(items[1].status, equals('CANCELLED'));
    });

    test('parseAgodaCsv imports Agoda YCS CSV columns including quoted values & room categories', () {
      const csv = '''BookingID,CustomerFirstName,CustomerLastName,Email,Phone,Arrival,Departure,RoomType,Adults,Children,ReferenceSellInclusive,Status
AGD-551122,Ananya,"Nair, Dr.",ananya@test.com,9988776655,20-Dec-2026,22-Dec-2026,Deluxe Non-AC Room,2,1,3570,Confirmed
AGD-551123,Vikram,Menon,vikram@test.com,9123456789,24/12/2026,26/12/2026,Deluxe AC Room,2,0,4200,Cancelled''';

      final items = OtaBookingImportService.parseAgodaCsv(
        csv,
        rooms: sampleRooms,
        assignedRoomNumber: '105',
      );

      expect(items.length, equals(2));
      expect(items[0].externalId, equals('AGD-551122'));
      expect(items[0].guestName, equals('Ananya Nair, Dr.'));
      expect(items[0].checkInDate, equals('2026-12-20'));
      expect(items[0].checkOutDate, equals('2026-12-22'));
      expect(items[0].roomNumber, equals('105'));
      expect(items[0].adults, equals(2));
      expect(items[0].children, equals(1));
      expect(items[0].totalAmount, equals(3570));
      expect(items[0].status, equals('CONFIRMED'));

      expect(items[1].externalId, equals('AGD-551123'));
      expect(items[1].roomNumber, equals('101'));
      expect(items[1].totalAmount, equals(4200));
      expect(items[1].status, equals('CANCELLED'));
    });
  });
}
