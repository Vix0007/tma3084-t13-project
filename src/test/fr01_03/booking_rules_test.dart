// TC-01-06 (STD Table 2.1, Unit): the instant checks on the phone (BookingRules), price estimate and error mapping.
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vanq/core/booking_rules.dart';
import 'package:vanq/core/ids.dart';
import 'package:vanq/core/money.dart';
import 'package:vanq/models/reservation.dart';
import 'package:vanq/repositories/reservation_repository.dart';

import '../support/reservation_fakes.dart';

void main() {
  final now = DateTime(2026, 12, 22, 10);

  group('TC-01-06 validatePeriod (BR-04)', () {
    test('valid: 2 days ahead, 2 days long', () {
      expect(BookingRules.validatePeriod(DateTime(2026, 12, 24, 9), DateTime(2026, 12, 26, 18), now: now), isNull);
    });
    test('return before or equal to pickup', () {
      final s = DateTime(2026, 12, 24, 9);
      expect(BookingRules.validatePeriod(s, s, now: now), 'Return must be after pickup.');
      expect(BookingRules.validatePeriod(s, s.subtract(const Duration(hours: 1)), now: now),
          'Return must be after pickup.');
    });
    test('pickup less than 24 h ahead; exactly 24 h is accepted', () {
      final soon = now.add(const Duration(hours: 23, minutes: 59));
      expect(BookingRules.validatePeriod(soon, soon.add(const Duration(days: 1)), now: now),
          'Pickup must be at least 24 hours from now.');
      final edge = now.add(const Duration(hours: 24));
      expect(BookingRules.validatePeriod(edge, edge.add(const Duration(days: 1)), now: now), isNull);
    });
    test('14 days is the maximum; 14 days + 1 minute is refused', () {
      final s = DateTime(2026, 12, 24, 9);
      expect(BookingRules.validatePeriod(s, s.add(const Duration(days: 14)), now: now), isNull);
      expect(BookingRules.validatePeriod(s, s.add(const Duration(days: 14, minutes: 1)), now: now),
          'A booking can last 1 to 14 days.');
    });
  });

  group('TC-01-06 validateGroupSize (BR-05)', () {
    test('1 and 18 accepted; 0, null and 19 refused', () {
      expect(BookingRules.validateGroupSize(1), isNull);
      expect(BookingRules.validateGroupSize(18), isNull);
      expect(BookingRules.validateGroupSize(0), isNotNull);
      expect(BookingRules.validateGroupSize(null), isNotNull);
      expect(BookingRules.validateGroupSize(19), 'Our vans seat up to 18 people.');
    });
    test('the chosen van\'s seats are the limit', () {
      expect(BookingRules.validateGroupSize(13, seats: 12), 'This van seats up to 12 people.');
    });
  });

  group('TC-03-02 A validateFile (BR-09)', () {
    test('JPEG, PNG and PDF under 5 MB are accepted', () {
      expect(BookingRules.validateFile(jpegFile().bytes), isNull);
      expect(BookingRules.validateFile([0x89, 0x50, 0x4E, 0x47, 0, 0]), isNull);
      expect(BookingRules.validateFile(pdfFile().bytes), isNull);
    });
    test('exactly 5 MB accepted; 5 MB + 1 byte refused with the SRS message', () {
      expect(BookingRules.validateFile(jpegFile(size: 5 * 1024 * 1024).bytes), isNull);
      expect(BookingRules.validateFile(jpegFile(size: 5 * 1024 * 1024 + 1).bytes),
          'Please upload a JPG, PNG or PDF file under 5 MB.');
    });
    test('a Word file renamed to .jpg and an empty file are refused (type comes from the bytes)', () {
      expect(BookingRules.validateFile([0x50, 0x4B, 0x03, 0x04, 0, 0]), BookingRules.fileMessage);
      expect(BookingRules.validateFile(const []), BookingRules.fileMessage);
    });
  });

  group('TC-01-06 price estimate matches submit_booking (FR-10, BR-12)', () {
    const rule = PriceRule(rate: Money(35000), driverAddon: Money(15000));
    test('started days: 57 h = 3 days; 24 h = 1 day; 24 h + 1 min = 2 days', () {
      final s = DateTime(2026, 12, 24, 9);
      expect(TripPeriod(s, DateTime(2026, 12, 26, 18)).days, 3);
      expect(TripPeriod(s, s.add(const Duration(days: 1))).days, 1);
      expect(TripPeriod(s, s.add(const Duration(days: 1, minutes: 1))).days, 2);
    });
    test('Self-drive 3 days = RM 1,050.00; With driver = RM 1,500.00', () {
      final p = TripPeriod(DateTime(2026, 12, 24, 9), DateTime(2026, 12, 26, 18));
      expect(rule.estimate(RentalMode.selfDrive, p).format(), 'RM 1,050.00');
      expect(rule.estimate(RentalMode.withDriver, p).format(), 'RM 1,500.00');
    });
  });

  test('TC-01-06 request ID is a v4 UUID and a new one each time (CI-09)', () {
    final a = newRequestId();
    expect(a, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    expect(newRequestId(), isNot(a));
  });

  test('TC-01-06 database errors map to the right exceptions', () {
    expect(mapReservationError(const PostgrestException(code: '23P01', message: 'bookings_no_van_overlap')),
        isA<VanTakenException>());
    expect(mapReservationError(const PostgrestException(code: 'VQ001', message: 'x')), isA<NoDriverException>());
    expect(
        mapReservationError(
            const PostgrestException(code: 'VQ003', message: 'Trips must start at least 24 hours from now (BR-04)')),
        isA<BookingRejectedException>()
            .having((e) => e.message, 'message', 'Trips must start at least 24 hours from now'));
    expect(mapReservationError(const PostgrestException(code: '23514', message: 'x')), isA<BookingRejectedException>());
  });

  test('BookingRequest sends UTC times and both documents', () {
    final r = BookingRequest(
      requestId: 'r1',
      vanId: 'v1',
      destinationId: 'd1',
      mode: RentalMode.withDriver,
      period: TripPeriod(DateTime.utc(2026, 12, 24, 1), DateTime.utc(2026, 12, 26, 10)),
      groupSize: 8,
      pickup: 'Kuching Waterfront Hotel',
      documents: const {DocType.icPassport: 'u1/r1/ic', DocType.rentalForm: 'u1/r1/form'},
    ).toParams();
    expect(r['p_rental_mode'], 'WITH_DRIVER');
    expect(r['p_start_at'], '2026-12-24T01:00:00.000Z');
    expect((r['p_documents'] as List).length, 2);
  });
}
