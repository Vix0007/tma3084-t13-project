import '../core/money.dart';

/// FR-01 to FR-03 data (SDS 3.3.1). Database enum values are upper case and mapped here.
enum RentalMode {
  selfDrive,
  withDriver;

  String get db => this == RentalMode.withDriver ? 'WITH_DRIVER' : 'SELF_DRIVE';
  String get label => this == RentalMode.withDriver ? 'With driver' : 'Self-drive';

  static RentalMode fromDb(String? value) => value == 'WITH_DRIVER' ? RentalMode.withDriver : RentalMode.selfDrive;
}

enum DocType {
  icPassport,
  rentalForm;

  String get db => this == DocType.icPassport ? 'IC_PASSPORT' : 'RENTAL_FORM';
  String get fileStem => this == DocType.icPassport ? 'ic_passport' : 'rental_form';
  String get label => this == DocType.icPassport ? 'IC / Passport' : 'Signed rental form';
}

enum UploadState { empty, uploading, uploaded, failed }

enum DocSource { camera, files }

/// Pickup to return, in local time on the phone; sent to the server in UTC.
class TripPeriod {
  const TripPeriod(this.start, this.end);
  final DateTime start;
  final DateTime end;

  /// Billable days = started 24 h periods, the same rule as `submit_booking` (FR-10).
  int get days {
    final d = (end.difference(start).inMinutes / (24 * 60)).ceil();
    return d < 1 ? 1 : d;
  }
}

/// One row of `available_vans` (SDS A1): van columns and a flag only, never another customer's data.
class VanChoice {
  const VanChoice({
    required this.vanId,
    required this.plateNo,
    required this.model,
    required this.seats,
    required this.isFree,
    this.photoUrl,
  });

  final String vanId;
  final String plateNo;
  final String model;
  final int seats;
  final bool isFree;
  final String? photoUrl;

  factory VanChoice.fromJson(Map<String, dynamic> j) => VanChoice(
        vanId: j['van_id'] as String,
        plateNo: j['plate_no'] as String,
        model: j['model'] as String,
        seats: (j['seats'] as num).toInt(),
        isFree: j['is_free'] as bool,
        photoUrl: j['photo_url'] as String?,
      );
}

class Destination {
  const Destination({required this.id, required this.name, required this.area});
  final String id;
  final String name;
  final String area;

  factory Destination.fromJson(Map<String, dynamic> j) => Destination(
        id: j['destination_id'] as String,
        name: j['name'] as String,
        area: j['area'] as String? ?? 'Kuching',
      );
}

/// Result of `driver_capacity` (SDS A2, BR-03).
class DriverCapacity {
  const DriverCapacity({required this.activeDrivers, required this.peakWithDriver});
  final int activeDrivers;
  final int peakWithDriver;

  bool get withDriverAvailable => peakWithDriver < activeDrivers;

  factory DriverCapacity.fromJson(Map<String, dynamic> j) => DriverCapacity(
        activeDrivers: (j['active_drivers'] as num).toInt(),
        peakWithDriver: (j['peak_with_driver'] as num).toInt(),
      );
}

/// The current PER_TRIP rule, for the estimate on UI-03/UI-04. The server works out the real price (BR-12).
class PriceRule {
  const PriceRule({required this.rate, required this.driverAddon});
  final Money rate;
  final Money driverAddon;

  Money vanCharge(TripPeriod p) => rate * p.days;
  Money driverFee(RentalMode mode, TripPeriod p) =>
      mode == RentalMode.withDriver ? driverAddon * p.days : const Money.zero();
  Money estimate(RentalMode mode, TripPeriod p) => vanCharge(p) + driverFee(mode, p);

  factory PriceRule.fromJson(Map<String, dynamic> j) =>
      PriceRule(rate: Money.fromDb(j['rate']), driverAddon: Money.fromDb(j['driver_addon_fee']));
}

/// A file chosen on the phone, before upload.
class PickedDoc {
  const PickedDoc({required this.name, required this.bytes});
  final String name;
  final List<int> bytes;
  int get size => bytes.length;
}

/// State of one document tile on UI-04.
class DraftDocument {
  const DraftDocument({this.state = UploadState.empty, this.fileName, this.storagePath, this.sizeBytes = 0, this.error});
  final UploadState state;
  final String? fileName;
  final String? storagePath;
  final int sizeBytes;
  final String? error;
}

/// Everything `submit_booking` needs (SDS Table 3.3).
class BookingRequest {
  const BookingRequest({
    required this.requestId,
    required this.vanId,
    required this.destinationId,
    required this.mode,
    required this.period,
    required this.groupSize,
    required this.pickup,
    required this.documents,
  });

  final String requestId;
  final String vanId;
  final String destinationId;
  final RentalMode mode;
  final TripPeriod period;
  final int groupSize;
  final String pickup;
  final Map<DocType, String> documents;

  Map<String, dynamic> toParams() => {
        'p_client_request_id': requestId,
        'p_van_id': vanId,
        'p_destination_id': destinationId,
        'p_rental_mode': mode.db,
        'p_start_at': period.start.toUtc().toIso8601String(),
        'p_end_at': period.end.toUtc().toIso8601String(),
        'p_group_size': groupSize,
        'p_pickup_location': pickup,
        'p_documents': [
          for (final e in documents.entries) {'doc_type': e.key.db, 'storage_path': e.value},
        ],
      };
}

class SubmittedBooking {
  const SubmittedBooking({
    required this.bookingId,
    required this.bookingRef,
    required this.status,
    required this.quotedPrice,
    this.repeated = false,
  });

  final String bookingId;
  final String bookingRef;
  final String status;
  final Money quotedPrice;
  final bool repeated;

  factory SubmittedBooking.fromJson(Map<String, dynamic> j) => SubmittedBooking(
        bookingId: j['booking_id'] as String,
        bookingRef: j['booking_ref'] as String,
        status: j['status'] as String,
        quotedPrice: Money.fromDb(j['quoted_price']),
        repeated: j['repeated'] as bool? ?? false,
      );
}

/// One card on My Bookings (UI-06).
class CustomerBooking {
  const CustomerBooking({
    required this.bookingId,
    required this.bookingRef,
    required this.vanModel,
    required this.destinationName,
    required this.mode,
    required this.start,
    required this.end,
    required this.status,
    required this.quotedPrice,
    this.rejectedDocs = const [],
  });

  final String bookingId;
  final String bookingRef;
  final String vanModel;
  final String destinationName;
  final RentalMode mode;
  final DateTime start;
  final DateTime end;

  /// PENDING, CONFIRMED, ONGOING, COMPLETED or CANCELLED.
  final String status;
  final Money quotedPrice;

  /// Documents the Admin rejected; the customer uploads them again from UI-06 (FR-03 alternative flow).
  final List<RejectedDoc> rejectedDocs;

  bool get isCurrent => status == 'PENDING' || status == 'CONFIRMED' || status == 'ONGOING';
  bool get canCancel => status == 'PENDING';
}

/// A document the Admin rejected, with the reason shown on UI-06.
class RejectedDoc {
  const RejectedDoc({required this.documentId, required this.type, required this.reason});
  final String documentId;
  final DocType type;
  final String reason;

  static DocType typeFromDb(String? value) => value == 'RENTAL_FORM' ? DocType.rentalForm : DocType.icPassport;
}
