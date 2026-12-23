import 'dart:async';

import '../core/formatters.dart';
import '../core/money.dart';
import '../data/sample_data.dart' as sample;
import '../models/reservation.dart';
import 'reservation_repository.dart';

/// Demo mode (no SUPABASE_URL): the Figma sample vans, kept in memory so the whole booking flow can be
/// clicked through and widget-tested without a server. Applies the same rules as the database:
/// overlapping bookings (BR-01), seats (BR-05), two drivers (BR-03), Pending-only cancel (BR-08).
class DemoReservationRepository implements IReservationRepository {
  DemoReservationRepository({DateTime? now}) : _now = now ?? DateTime.now() {
    _seed();
  }

  final DateTime _now;
  static const activeDrivers = 2;
  static const rule = PriceRule(rate: Money(35000), driverAddon: Money(15000));

  final _records = <_DemoBooking>[];
  final _changes = StreamController<List<CustomerBooking>>.broadcast();
  int _nextRef = 13;

  late final List<VanChoice> _vans = [
    for (var i = 0; i < sample.vans.length; i++)
      VanChoice(
        vanId: 'demo-van-${i + 1}',
        plateNo: sample.vans[i].plate,
        model: sample.vans[i].model,
        seats: sample.vans[i].seats.contains('18') ? 18 : 12,
        isFree: true,
      ),
  ];

  late final List<Destination> _destinations = [
    for (var i = 0; i < sample.destinations.length; i++)
      Destination(id: 'demo-dest-${i + 1}', name: sample.destinations[i], area: 'Kuching'),
  ];

  /// The bookings shown on UI-06 in the Figma prototype, moved to dates around today.
  void _seed() {
    // Sample times are set in Malaysia time (CI-03), whatever time zone the phone or emulator uses.
    final today = toMyt(_now);
    DateTime day(int d, int h) => fromMyt(today.year, today.month, today.day + d, h);
    _records.addAll([
      _DemoBooking('VQ-2026-0012', 'demo-van-1', 'Bako National Park', RentalMode.selfDrive, day(10, 9), day(12, 18),
          'PENDING'),
      _DemoBooking('VQ-2026-0011', 'demo-van-2', 'Santubong', RentalMode.withDriver, day(20, 8), day(21, 17), 'PENDING',
          rejected: [
            const RejectedDoc(documentId: 'demo-doc-11', type: DocType.icPassport, reason: 'photo is blurry'),
          ]),
      _DemoBooking('VQ-2026-0009', 'demo-van-3', 'Semenggoh', RentalMode.withDriver, day(3, 9), day(4, 18), 'CONFIRMED'),
      _DemoBooking('VQ-2026-0003', 'demo-van-4', 'Kuching City', RentalMode.selfDrive, day(-30, 9), day(-29, 18),
          'COMPLETED'),
    ]);
    // The Figma prototype shows Foton View CS2 2025 as booked; keep it booked for any search near today.
    _records.add(_DemoBooking('VQ-2026-0010', 'demo-van-4', 'Damai Beach', RentalMode.selfDrive, day(0, 0), day(60, 0),
        'CONFIRMED', otherCustomer: true));
  }

  bool _overlaps(_DemoBooking b, TripPeriod p) =>
      b.isActive && b.start.isBefore(p.end) && p.start.isBefore(b.end); // half-open, like '[)'

  @override
  Future<List<VanChoice>> availableVans(TripPeriod period, int groupSize) async {
    final list = [
      for (final v in _vans)
        if (v.seats >= groupSize)
          VanChoice(
            vanId: v.vanId,
            plateNo: v.plateNo,
            model: v.model,
            seats: v.seats,
            isFree: !_records.any((b) => b.vanId == v.vanId && _overlaps(b, period)),
          ),
    ];
    list.sort((a, b) => (a.isFree == b.isFree) ? 0 : (a.isFree ? -1 : 1));
    return list;
  }

  @override
  Future<DriverCapacity> driverCapacity(TripPeriod period) async {
    final trips = _records.where((b) => b.mode == RentalMode.withDriver && _overlaps(b, period)).toList();
    var peak = 0;
    for (final t in [period.start, ...trips.map((b) => b.start).where((s) => s.isAfter(period.start))]) {
      final at = trips.where((b) => !b.start.isAfter(t) && b.end.isAfter(t)).length;
      if (at > peak) peak = at;
    }
    return DriverCapacity(activeDrivers: activeDrivers, peakWithDriver: peak);
  }

  @override
  Future<List<Destination>> destinations() async => _destinations;

  @override
  Future<PriceRule> priceRule() async => rule;

  @override
  Future<DraftDocument> uploadDocument(String requestId, DocType type, PickedDoc file) async => DraftDocument(
      state: UploadState.uploaded,
      fileName: file.name,
      storagePath: 'demo/$requestId/${type.fileStem}',
      sizeBytes: file.size);

  @override
  Future<SubmittedBooking> submit(BookingRequest r) async {
    final existing = _records.where((b) => b.requestId == r.requestId);
    if (existing.isNotEmpty) {
      final b = existing.first;
      return SubmittedBooking(
          bookingId: b.ref, bookingRef: b.ref, status: b.status, quotedPrice: b.price, repeated: true);
    }
    if (_records.any((b) => b.vanId == r.vanId && _overlaps(b, r.period))) throw const VanTakenException();
    if (r.mode == RentalMode.withDriver && !(await driverCapacity(r.period)).withDriverAvailable) {
      throw const NoDriverException();
    }
    final dest = _destinations.firstWhere((d) => d.id == r.destinationId, orElse: () => _destinations.first);
    final ref = 'VQ-2026-${(_nextRef++).toString().padLeft(4, '0')}';
    final price = rule.estimate(r.mode, r.period);
    _records.add(_DemoBooking(ref, r.vanId, dest.name, r.mode, r.period.start, r.period.end, 'PENDING',
        requestId: r.requestId, price: price));
    _emit();
    return SubmittedBooking(bookingId: ref, bookingRef: ref, status: 'PENDING', quotedPrice: price);
  }

  List<CustomerBooking> _mine() => [
        for (final b in _records)
          if (!b.otherCustomer)
            CustomerBooking(
              bookingId: b.ref,
              bookingRef: b.ref,
              vanModel: _vans.firstWhere((v) => v.vanId == b.vanId).model,
              destinationName: b.destination,
              mode: b.mode,
              start: b.start,
              end: b.end,
              status: b.status,
              quotedPrice: b.price,
              rejectedDocs: b.rejected,
            ),
      ];

  void _emit() => _changes.add(_mine());

  @override
  Stream<List<CustomerBooking>> myBookings() async* {
    yield _mine();
    yield* _changes.stream;
  }

  @override
  Future<void> cancel(String bookingId) async {
    final b = _records.firstWhere((b) => b.ref == bookingId && !b.otherCustomer,
        orElse: () => throw const BookingRejectedException('This request is not allowed for your account.'));
    if (b.status != 'PENDING') {
      throw const BookingRejectedException('Only a pending booking can be cancelled in the app');
    }
    b.status = 'CANCELLED';
    _emit();
  }

  @override
  Future<void> resubmitDocument(String bookingId, RejectedDoc doc, PickedDoc file) async {
    final b = _records.firstWhere((b) => b.ref == bookingId);
    b.rejected = [for (final r in b.rejected) if (r.documentId != doc.documentId) r];
    _emit();
  }
}

class _DemoBooking {
  _DemoBooking(this.ref, this.vanId, this.destination, this.mode, this.start, this.end, this.status,
      {this.requestId, Money? price, this.rejected = const [], this.otherCustomer = false})
      : price = price ?? DemoReservationRepository.rule.estimate(mode, TripPeriod(start, end));

  final String ref;
  final String vanId;
  final String destination;
  final RentalMode mode;
  final DateTime start;
  final DateTime end;
  final String? requestId;
  final Money price;
  final bool otherCustomer;
  String status;
  List<RejectedDoc> rejected;

  bool get isActive => status == 'PENDING' || status == 'CONFIRMED' || status == 'ONGOING';
}
