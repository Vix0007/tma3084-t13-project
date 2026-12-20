/// FR-20 data shown on UI-09 (SDS 3.3).
class VanOption {
  const VanOption({
    required this.vanId,
    required this.plateNo,
    required this.model,
    required this.seats,
    required this.isFree,
    this.tooSmall = false,
    this.clashRef,
    this.clashStart,
    this.clashEnd,
  });

  final String vanId;
  final String plateNo;
  final String model;
  final int seats;
  final bool isFree;
  final bool tooSmall;
  final String? clashRef;
  final DateTime? clashStart;
  final DateTime? clashEnd;

  factory VanOption.fromJson(Map<String, dynamic> j) => VanOption(
        vanId: j['van_id'] as String,
        plateNo: j['plate_no'] as String,
        model: j['model'] as String,
        seats: (j['seats'] as num).toInt(),
        isFree: j['is_free'] as bool,
        tooSmall: j['too_small'] as bool? ?? false,
        clashRef: j['clash_ref'] as String?,
        clashStart: j['clash_start'] == null ? null : DateTime.parse(j['clash_start'] as String),
        clashEnd: j['clash_end'] == null ? null : DateTime.parse(j['clash_end'] as String),
      );
}

class DriverOption {
  const DriverOption({
    required this.driverId,
    required this.fullName,
    required this.isFree,
    this.clashRef,
    this.clashStart,
    this.clashEnd,
  });

  final String driverId;
  final String fullName;
  final bool isFree;
  final String? clashRef;
  final DateTime? clashStart;
  final DateTime? clashEnd;

  factory DriverOption.fromJson(Map<String, dynamic> j) => DriverOption(
        driverId: j['driver_id'] as String,
        fullName: j['full_name'] as String,
        isFree: j['is_free'] as bool,
        clashRef: j['clash_ref'] as String?,
        clashStart: j['clash_start'] == null ? null : DateTime.parse(j['clash_start'] as String),
        clashEnd: j['clash_end'] == null ? null : DateTime.parse(j['clash_end'] as String),
      );
}

class AssignmentOptions {
  const AssignmentOptions({
    required this.bookingId,
    required this.bookingRef,
    required this.withDriver,
    required this.vans,
    required this.drivers,
    this.customerName,
    this.startAt,
    this.endAt,
    this.groupSize,
    this.currentVanId,
    this.currentDriverId,
  });

  final String bookingId;
  final String bookingRef;
  final bool withDriver;
  final List<VanOption> vans;
  final List<DriverOption> drivers;
  final String? customerName;
  final DateTime? startAt;
  final DateTime? endAt;
  final int? groupSize;
  final String? currentVanId;
  final String? currentDriverId;

  factory AssignmentOptions.fromJson(Map<String, dynamic> j) {
    final b = j['booking'] as Map<String, dynamic>;
    return AssignmentOptions(
      bookingId: b['booking_id'] as String,
      bookingRef: b['booking_ref'] as String,
      withDriver: b['rental_mode'] == 'WITH_DRIVER',
      customerName: b['customer_name'] as String?,
      startAt: b['start_at'] == null ? null : DateTime.parse(b['start_at'] as String),
      endAt: b['end_at'] == null ? null : DateTime.parse(b['end_at'] as String),
      groupSize: (b['group_size'] as num?)?.toInt(),
      currentVanId: b['van_id'] as String?,
      currentDriverId: b['driver_id'] as String?,
      vans: [for (final v in (j['vans'] as List? ?? const [])) VanOption.fromJson(v as Map<String, dynamic>)],
      drivers: [
        for (final d in (j['drivers'] as List? ?? const [])) DriverOption.fromJson(d as Map<String, dynamic>)
      ],
    );
  }
}

class BookingSummary {
  const BookingSummary({
    required this.bookingId,
    required this.bookingRef,
    required this.status,
    required this.vanPlate,
    this.driverName,
  });

  final String bookingId;
  final String bookingRef;
  final String status;
  final String vanPlate;
  final String? driverName;

  factory BookingSummary.fromJson(Map<String, dynamic> j) => BookingSummary(
        bookingId: j['booking_id'] as String,
        bookingRef: j['booking_ref'] as String,
        status: j['status'] as String,
        vanPlate: j['van_plate'] as String,
        driverName: j['driver_name'] as String?,
      );

  /// FR-20 output, e.g. "Van QSA 1234 B and driver Ahmad assigned to VQ-2026-0012".
  String get message => driverName == null
      ? 'Van $vanPlate assigned to $bookingRef'
      : 'Van $vanPlate and driver $driverName assigned to $bookingRef';
}
