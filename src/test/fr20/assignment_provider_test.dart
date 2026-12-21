// TC-20-01 A, TC-20-02 A, TC-20-03 A (STD Table 2.1): FR-20 provider logic with a fake repository.
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vanq/models/assignment_option.dart';
import 'package:vanq/providers/assignment_provider.dart';
import 'package:vanq/repositories/assignment_repository.dart';

import '../support/fakes.dart';

AssignmentOptions opts({required bool withDriver, required List<DriverOption> drivers}) => AssignmentOptions(
      bookingId: 'b102',
      bookingRef: 'VQ-2026-0102',
      withDriver: withDriver,
      vans: const [
        VanOption(vanId: 'V-01', plateNo: 'QSA 1234 B', model: 'Toyota Hiace', seats: 12, isFree: true),
        VanOption(vanId: 'V-03', plateNo: 'QSC 2468 B', model: 'Toyota Hiace', seats: 12, isFree: false,
            clashRef: 'VQ-2026-0101'),
      ],
      drivers: drivers,
    );

void main() {
  test('TC-20-01 A: 23P01 van clash -> ClashException, message, options reloaded once', () async {
    final repo = FakeAssignmentRepository(
      opts(withDriver: false, drivers: const []),
      assignError: mapAssignmentError(const PostgrestException(
          code: '23P01',
          message: 'conflicting key value violates exclusion constraint "bookings_no_van_overlap"')),
    );
    expect(repo.assignError, isA<ClashException>().having((e) => e.kind, 'kind', ClashKind.van));
    final p = AssignmentProvider(repo);
    await p.load('b102');
    p.selectVan('V-01');
    final result = await p.confirm();
    expect(result, isNull);
    expect(p.errorMessage, 'This van/driver was just booked for another trip. Please choose again.');
    expect(repo.loadCalls, 2); // first load + one reload after the clash
    expect(p.isSaving, isFalse);
  });

  test('driver clash is told apart by the constraint name', () {
    final e = mapAssignmentError(const PostgrestException(
        code: '23P01', message: 'conflicting key value violates exclusion constraint "bookings_no_driver_overlap"'));
    expect(e, isA<ClashException>().having((e) => e.kind, 'kind', ClashKind.driver));
    expect(mapAssignmentError(const PostgrestException(code: 'VQ001', message: 'x')), isA<NoDriverAvailableException>());
    expect(mapAssignmentError(const PostgrestException(code: 'VQ002', message: 'x')), isA<BookingNotAssignableException>());
    expect(mapAssignmentError(const PostgrestException(code: '42501', message: 'x')), isA<NotAuthorisedException>());
  });

  test('TC-20-02 A: both drivers busy -> cannot confirm, self-drive message, assign never called', () async {
    final repo = FakeAssignmentRepository(opts(withDriver: true, drivers: const [
      DriverOption(driverId: 'd1', fullName: 'Ahmad', isFree: false, clashRef: 'VQ-2026-0020'),
      DriverOption(driverId: 'd2', fullName: 'Rahman', isFree: false, clashRef: 'VQ-2026-0021'),
    ]));
    final p = AssignmentProvider(repo);
    await p.load('b104');
    p.selectVan('V-01');
    expect(p.canConfirm, isFalse);
    expect(p.errorMessage, 'Both drivers are busy for these dates. Offer the customer a Self-drive booking instead.');
    expect(p.options!.drivers.map((d) => d.clashRef), ['VQ-2026-0020', 'VQ-2026-0021']);
    expect(await p.confirm(), isNull);
    expect(repo.assignCalls, 0);
  });

  test('TC-20-03 A: success returns the summary and the FR-20 message', () async {
    final repo = FakeAssignmentRepository(
      opts(withDriver: true, drivers: const [DriverOption(driverId: 'd1', fullName: 'Ahmad', isFree: true)]),
      summary: const BookingSummary(
          bookingId: 'b105', bookingRef: 'VQ-2026-0012', status: 'CONFIRMED', vanPlate: 'QSA 1234 B', driverName: 'Ahmad'),
    );
    final p = AssignmentProvider(repo);
    await p.load('b105');
    expect(p.canConfirm, isTrue);
    final s = await p.confirm();
    expect(s!.message, 'Van QSA 1234 B and driver Ahmad assigned to VQ-2026-0012');
    expect(repo.assignCalls, 1);
  });

  test('a busy van cannot be confirmed', () async {
    final p = AssignmentProvider(FakeAssignmentRepository(opts(withDriver: false, drivers: const [])));
    await p.load('b102');
    p.selectVan('V-03');
    expect(p.canConfirm, isFalse);
  });
}
