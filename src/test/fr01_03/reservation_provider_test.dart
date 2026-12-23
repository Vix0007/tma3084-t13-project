// FR-01 to FR-03 provider logic with a fake repository (STD Table 2.1, "A" rows for the app side of each case).
import 'package:flutter_test/flutter_test.dart';
import 'package:vanq/core/formatters.dart';
import 'package:vanq/models/reservation.dart';
import 'package:vanq/providers/my_bookings_provider.dart';
import 'package:vanq/providers/reservation_provider.dart';
import 'package:vanq/repositories/reservation_repository.dart';
import 'package:vanq/services/image_compressor.dart';

import '../support/reservation_fakes.dart';

final now = DateTime.utc(2026, 12, 22, 2); // 10 AM Malaysia time

ReservationProvider make(FakeReservationRepository repo, [FakeFilePickerService? picker]) =>
    ReservationProvider(repo, picker ?? FakeFilePickerService(), clock: () => now);

/// Search, pick the first van, Bako, licence ticked, both documents uploaded.
Future<ReservationProvider> readyToSubmit(FakeReservationRepository repo) async {
  final p = make(repo);
  await p.search();
  await p.selectVan(p.vans.first);
  p.setLicence(true);
  await p.attachDocument(DocType.icPassport, DocSource.camera);
  await p.attachDocument(DocType.rentalForm, DocSource.files);
  return p;
}

void main() {
  test('TC-01-01 A: search lists vans free first, counts free ones, and keeps the searched period', () async {
    final repo = FakeReservationRepository();
    final p = make(repo);
    await p.search();
    expect(repo.searchCalls, 1);
    expect(p.vans.map((v) => v.vanId), ['v1', 'v2']);
    expect(p.freeCount, 1);
    expect(p.searchedPeriod!.start, fromMyt(2026, 12, 24, 9)); // 2 days ahead, 9 AM Malaysia time
    expect(p.searchError, isNull);
  });

  test('TC-01-03 A: wrong dates or group size -> inline message and NO request is sent (FR-01 AC4)', () async {
    final repo = FakeReservationRepository();
    final p = make(repo);
    p.setEnd(p.start.subtract(const Duration(hours: 1)));
    await p.search();
    expect(p.searchError, 'Return must be after pickup.');
    p.setEnd(p.start.add(const Duration(days: 15)));
    await p.search();
    expect(p.searchError, 'A booking can last 1 to 14 days.');
    p.setEnd(p.start.add(const Duration(days: 2)));
    p.setGroupSize(19);
    await p.search();
    expect(p.searchError, 'Our vans seat up to 18 people.');
    expect(repo.searchCalls, 0);
  });

  test('TC-01-01 A: every van booked -> "No vans are available for these dates"', () async {
    final repo = FakeReservationRepository(vans: [van('v1', 'Toyota Hiace', 12, free: false)]);
    final p = make(repo);
    await p.search();
    expect(p.searchError, ReservationProvider.noVansMessage);
  });

  test('TC-01-02 A: van taken between search and submit -> SRS message, list refreshed, no booking', () async {
    final repo = FakeReservationRepository(submitErrors: [const VanTakenException()]);
    final p = await readyToSubmit(repo);
    expect(p.canSubmit, isTrue);
    final result = await p.submit();
    expect(result, isNull);
    expect(p.submitError, ReservationProvider.vanTakenMessage);
    await Future<void>.delayed(Duration.zero);
    expect(repo.searchCalls, 2); // first search + refresh after the clash
  });

  test('TC-01-02 A: a retry after a dropped connection sends the SAME request ID (no double booking, CI-09)', () async {
    final repo = FakeReservationRepository(submitErrors: [DroppedConnection()]);
    final p = await readyToSubmit(repo);
    expect(await p.submit(), isNull);
    expect(p.submitError, ReservationProvider.offlineMessage);
    final ok = await p.submit();
    expect(ok!.bookingRef, 'VQ-2026-0042');
    expect(repo.submitted.length, 2);
    expect(repo.submitted[0].requestId, repo.submitted[1].requestId);
    expect(repo.submitted[1].documents.keys.toSet(), {DocType.icPassport, DocType.rentalForm});
  });

  test('TC-02-01 A: no driver free -> With driver refused at once, Self-drive kept (BR-03, FR-02 AC4)', () async {
    final repo = FakeReservationRepository(capacity: const DriverCapacity(activeDrivers: 2, peakWithDriver: 2));
    final p = make(repo);
    await p.search();
    await p.selectVan(p.vans.first);
    expect(p.withDriverAvailable, isFalse);
    p.setMode(RentalMode.withDriver);
    expect(p.mode, RentalMode.selfDrive);
    expect(p.formError, ReservationProvider.noDriverMessage);
  });

  test('TC-02-01 A: With driver adds the driver fee and needs no licence; Self-drive needs the licence', () async {
    final repo = FakeReservationRepository();
    final p = make(repo);
    await p.search();
    await p.selectVan(p.vans.first);
    expect(p.canContinue, isFalse); // Self-drive without licence
    p.setMode(RentalMode.withDriver);
    expect(p.canContinue, isTrue);
    expect(p.estimate.format(), 'RM 1,500.00'); // (350 + 150) x 3 started days
    p.setMode(RentalMode.selfDrive);
    expect(p.estimate.format(), 'RM 1,050.00');
  });

  test('TC-02-01 A: the server refuses the last driver at submit (VQ001) -> SRS message', () async {
    final repo = FakeReservationRepository(submitErrors: [const NoDriverException()]);
    final p = await readyToSubmit(repo);
    expect(await p.submit(), isNull);
    expect(p.submitError, ReservationProvider.noDriverMessage);
  });

  test('TC-03-01 A: a 6 MB file is refused on the phone and nothing is uploaded (BR-09)', () async {
    final repo = FakeReservationRepository();
    final picker = FakeFilePickerService(file: jpegFile(size: 6 * 1024 * 1024));
    final p = make(repo, picker);
    await p.search();
    await p.selectVan(p.vans.first);
    await p.attachDocument(DocType.icPassport, DocSource.files);
    expect(repo.uploadCalls, 0);
    expect(p.docs[DocType.icPassport]!.error, 'Please upload a JPG, PNG or PDF file under 5 MB.');
    expect(p.docsReady, isFalse);
  });

  test('TC-03-01 A: upload interrupted -> Failed, Submit stays disabled; Retry sends the same file', () async {
    final repo = FakeReservationRepository(uploadFailures: 1);
    final p = make(repo);
    await p.search();
    await p.selectVan(p.vans.first);
    p.setLicence(true);
    await p.attachDocument(DocType.icPassport, DocSource.camera);
    await p.attachDocument(DocType.rentalForm, DocSource.files);
    expect(p.docs[DocType.icPassport]!.state, UploadState.failed);
    expect(p.canSubmit, isFalse);
    await p.retry(DocType.icPassport);
    expect(p.docs[DocType.icPassport]!.state, UploadState.uploaded);
    expect(repo.uploadCalls, 3);
    expect(p.canSubmit, isTrue);
  });

  test('TC-03-01 A: camera access denied -> the phone\'s files open instead and the file is uploaded', () async {
    final picker = FakeFilePickerService(cameraDenied: true);
    final p = make(FakeReservationRepository(), picker);
    await p.search();
    await p.selectVan(p.vans.first);
    await p.attachDocument(DocType.icPassport, DocSource.camera);
    expect(picker.sources, [DocSource.camera, DocSource.files]);
    expect(p.docs[DocType.icPassport]!.state, UploadState.uploaded);
  });

  test('TC-03-01 A: a file over 1 MB is compressed before upload; the 5 MB check uses the original', () async {
    final repo = FakeReservationRepository();
    final shrink = HalfCompressor();
    final p = ReservationProvider(repo, FakeFilePickerService(file: jpegFile(size: 3 * 1024 * 1024)),
        compressor: shrink, clock: () => now);
    await p.search();
    await p.selectVan(p.vans.first);
    await p.attachDocument(DocType.icPassport, DocSource.files);
    expect(shrink.inputSizes, [3 * 1024 * 1024]);
    expect(p.docs[DocType.icPassport]!.sizeBytes, 3 * 1024 * 1024 ~/ 2);
  });

  test('TC-01-04 A: My bookings splits Current and Past and updates live', () async {
    final repo = FakeReservationRepository(bookings: [
      booking('VQ-2026-0012', 'PENDING'),
      booking('VQ-2026-0003', 'COMPLETED', start: DateTime(2026, 11, 2, 9)),
    ]);
    final p = MyBookingsProvider(repo, FakeFilePickerService())..start();
    await Future<void>.delayed(Duration.zero);
    expect(p.current.map((b) => b.bookingRef), ['VQ-2026-0012']);
    expect(p.past.map((b) => b.bookingRef), ['VQ-2026-0003']);
    repo.push([booking('VQ-2026-0012', 'CONFIRMED'), booking('VQ-2026-0003', 'COMPLETED')]);
    await Future<void>.delayed(Duration.zero);
    expect(p.current.single.status, 'CONFIRMED');
    expect(await p.cancel(p.current.single), 'Only a pending booking can be cancelled in the app.');
    expect(repo.cancelCalls, 0);
    p.dispose();
  });
}

/// A network error such as a dropped connection.
class DroppedConnection implements Exception {}

/// Records what it was given and returns half of it (stands in for the native encoder).
class HalfCompressor implements ImageCompressor {
  final inputSizes = <int>[];

  @override
  Future<List<int>> shrink(List<int> bytes) async {
    inputSizes.add(bytes.length);
    return bytes.sublist(0, bytes.length ~/ 2);
  }
}
