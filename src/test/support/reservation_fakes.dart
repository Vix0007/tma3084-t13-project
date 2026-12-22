import 'dart:async';

import 'package:vanq/core/money.dart';
import 'package:vanq/models/reservation.dart';
import 'package:vanq/repositories/reservation_repository.dart';
import 'package:vanq/services/file_picker_service.dart';

/// Fake for FR-01 to FR-03 tests: returns what the test sets and counts every call.
class FakeReservationRepository implements IReservationRepository {
  FakeReservationRepository({
    List<VanChoice>? vans,
    this.capacity = const DriverCapacity(activeDrivers: 2, peakWithDriver: 0),
    this.submitErrors = const [],
    this.uploadFailures = 0,
    List<CustomerBooking>? bookings,
  })  : vans = vans ?? [van('v1', 'Toyota Hiace 2023', 12), van('v2', 'Foton View CS2 2025', 18, free: false)],
        bookings = bookings ?? [];

  List<VanChoice> vans;
  DriverCapacity capacity;

  /// Errors thrown by submit, one per call, before it succeeds.
  List<Object> submitErrors;

  /// How many uploads fail before one succeeds.
  int uploadFailures;
  List<CustomerBooking> bookings;

  int searchCalls = 0;
  int uploadCalls = 0;
  int cancelCalls = 0;
  final submitted = <BookingRequest>[];
  final _stream = StreamController<List<CustomerBooking>>.broadcast();

  static const rule = PriceRule(rate: Money(35000), driverAddon: Money(15000));
  static const dests = [
    Destination(id: 'd1', name: 'Bako National Park', area: 'Kuching'),
    Destination(id: 'd2', name: 'Santubong', area: 'Kuching'),
  ];

  @override
  Future<List<VanChoice>> availableVans(TripPeriod period, int groupSize) async {
    searchCalls++;
    return vans.where((v) => v.seats >= groupSize).toList();
  }

  @override
  Future<DriverCapacity> driverCapacity(TripPeriod period) async => capacity;

  @override
  Future<List<Destination>> destinations() async => dests;

  @override
  Future<PriceRule> priceRule() async => rule;

  @override
  Future<DraftDocument> uploadDocument(String requestId, DocType type, PickedDoc file) async {
    uploadCalls++;
    if (uploadFailures > 0) {
      uploadFailures--;
      throw TimeoutException('upload');
    }
    return DraftDocument(
        state: UploadState.uploaded, fileName: file.name, storagePath: 'u1/$requestId/${type.fileStem}', sizeBytes: file.size);
  }

  @override
  Future<SubmittedBooking> submit(BookingRequest request) async {
    submitted.add(request);
    if (submitErrors.isNotEmpty) {
      final e = submitErrors.first;
      submitErrors = submitErrors.sublist(1);
      throw e;
    }
    return SubmittedBooking(
        bookingId: 'b1', bookingRef: 'VQ-2026-0042', status: 'PENDING', quotedPrice: rule.estimate(request.mode, request.period));
  }

  @override
  Stream<List<CustomerBooking>> myBookings() async* {
    yield bookings;
    yield* _stream.stream;
  }

  /// Simulates a Realtime update (e.g. the Admin confirmed a booking).
  void push(List<CustomerBooking> list) {
    bookings = list;
    _stream.add(list);
  }

  @override
  Future<void> cancel(String bookingId) async {
    cancelCalls++;
  }

  @override
  Future<void> resubmitDocument(String bookingId, RejectedDoc doc, PickedDoc file) async {
    uploadCalls++;
  }
}

VanChoice van(String id, String model, int seats, {bool free = true}) =>
    VanChoice(vanId: id, plateNo: 'QS$id', model: model, seats: seats, isFree: free);

CustomerBooking booking(String ref, String status, {DateTime? start, List<RejectedDoc> rejected = const []}) {
  final s = start ?? DateTime(2027, 1, 10, 9);
  return CustomerBooking(
    bookingId: ref,
    bookingRef: ref,
    vanModel: 'Toyota Hiace 2023',
    destinationName: 'Bako National Park',
    mode: RentalMode.selfDrive,
    start: s,
    end: s.add(const Duration(days: 2, hours: 9)),
    status: status,
    quotedPrice: const Money(105000),
    rejectedDocs: rejected,
  );
}

/// Returns the file the test sets, or throws [error].
class FakeFilePickerService implements FilePickerService {
  FakeFilePickerService({this.file, this.error, this.cameraDenied = false});
  PickedDoc? file;
  Object? error;

  /// The camera throws CameraDeniedException; Files still works.
  bool cameraDenied;
  final sources = <DocSource>[];

  @override
  Future<PickedDoc?> pick(DocSource source) async {
    sources.add(source);
    if (error != null) throw error!;
    if (cameraDenied && source == DocSource.camera) throw const CameraDeniedException();
    return file ?? (source == DocSource.camera ? jpegFile() : pdfFile());
  }
}

PickedDoc jpegFile({int size = 1000}) =>
    PickedDoc(name: 'ic.jpg', bytes: [0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(size - 4, 0)]);
PickedDoc pdfFile({int size = 1000}) =>
    PickedDoc(name: 'form.pdf', bytes: [0x25, 0x50, 0x44, 0x46, ...List.filled(size - 4, 0)]);
