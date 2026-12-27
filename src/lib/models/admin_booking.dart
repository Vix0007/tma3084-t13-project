import '../core/money.dart';
import '../data/sample_data.dart' show BookingStatus;
import 'trip.dart' show parseTripStatus;

/// One uploaded document of a booking, as the Admin sees it on UI-11.
class AdminDocument {
  const AdminDocument({
    required this.documentId,
    required this.docType,
    required this.storagePath,
    required this.reviewStatus,
    this.rejectReason,
  });

  final String documentId;

  /// DB value: IC_PASSPORT or RENTAL_FORM.
  final String docType;
  final String storagePath;

  /// DB value: PENDING, VERIFIED or REJECTED.
  final String reviewStatus;
  final String? rejectReason;

  bool get isVerified => reviewStatus == 'VERIFIED';
  bool get isRejected => reviewStatus == 'REJECTED';

  String get title => docType == 'IC_PASSPORT' ? 'IC / Passport' : 'Signed rental form';

  factory AdminDocument.fromJson(Map<String, dynamic> j) => AdminDocument(
        documentId: j['document_id'] as String,
        docType: j['doc_type'] as String,
        storagePath: j['storage_path'] as String,
        reviewStatus: j['review_status'] as String,
        rejectReason: j['reject_reason'] as String?,
      );
}

/// A booking as listed and reviewed by the Admin (FR-20, UI-08, UI-11).
class AdminBooking {
  const AdminBooking({
    required this.bookingId,
    required this.ref,
    required this.status,
    required this.withDriver,
    required this.startAt,
    required this.endAt,
    required this.groupSize,
    required this.quoted,
    required this.vanModel,
    required this.vanPlate,
    required this.destination,
    required this.pickup,
    required this.documents,
    required this.depositReceived,
    this.customerName,
    this.customerPhone,
    this.driverName,
    this.hasDriver = false,
    this.depositAmount,
    this.vanId,
  });

  final String bookingId;

  /// The van chosen by the customer (and possibly changed by the Admin on UI-09).
  final String? vanId;
  final String ref;
  final BookingStatus status;
  final bool withDriver;
  final DateTime startAt;
  final DateTime endAt;
  final int groupSize;
  final Money quoted;
  final String vanModel;
  final String vanPlate;
  final String destination;
  final String pickup;
  final List<AdminDocument> documents;
  final bool depositReceived;
  final Money? depositAmount;
  final String? customerName;
  final String? customerPhone;
  final String? driverName;

  /// A driver is assigned (driver_id is set). Self-drive bookings never have one.
  final bool hasDriver;

  bool get isPending => status == BookingStatus.pending;

  /// Both documents (one IC/passport and one rental form, BR-09) are verified.
  bool get docsVerified =>
      documents.map((d) => d.docType).toSet().length == 2 && documents.every((d) => d.isVerified);

  /// A With-driver booking needs a driver before it can be confirmed (BR-03).
  bool get assignmentDone => !withDriver || hasDriver;

  /// BR-06: the database confirms the booking itself once all three are true.
  bool get readyToConfirm => docsVerified && depositReceived && assignmentDone;

  String get customerLabel => customerName ?? 'Customer';

  factory AdminBooking.fromJson(Map<String, dynamic> j) {
    final customer = _one(j['customer']);
    final van = _one(j['van']);
    final destination = _one(j['destination']);
    final driver = _one(j['driver']);
    final driverProfile = driver == null ? null : _one(driver['profiles']);
    final deposit = _one(j['deposits']);
    final docs = (j['booking_documents'] as List? ?? const [])
        .map((d) => AdminDocument.fromJson(d as Map<String, dynamic>))
        .toList()
      ..sort((a, b) => a.docType.compareTo(b.docType));
    final received = deposit != null && deposit['status'] == 'RECEIVED';
    return AdminBooking(
      bookingId: j['booking_id'] as String,
      ref: j['booking_ref'] as String,
      status: parseTripStatus(j['status'] as String),
      withDriver: j['rental_mode'] == 'WITH_DRIVER',
      startAt: DateTime.parse(j['start_at'] as String).toUtc(),
      endAt: DateTime.parse(j['end_at'] as String).toUtc(),
      groupSize: (j['group_size'] as num?)?.toInt() ?? 0,
      quoted: Money.fromDb(j['quoted_price']),
      vanModel: van?['model'] as String? ?? '',
      vanPlate: van?['plate_no'] as String? ?? '',
      destination: destination?['name'] as String? ?? '',
      pickup: j['pickup_location'] as String? ?? '',
      documents: docs,
      depositReceived: received,
      depositAmount: received ? Money.fromDb(deposit['amount']) : null,
      customerName: customer?['full_name'] as String?,
      customerPhone: customer?['phone'] as String?,
      driverName: driverProfile?['full_name'] as String?,
      hasDriver: j['driver_id'] != null,
      vanId: j['van_id'] as String?,
    );
  }
}

/// PostgREST returns a one-to-one embed as an object, but a one-to-many embed as a list. Accept both.
Map<String, dynamic>? _one(Object? v) {
  if (v is Map<String, dynamic>) return v;
  if (v is List && v.isNotEmpty) return v.first as Map<String, dynamic>;
  return null;
}

/// A van on the dashboard's "Fleet today" list.
class AdminVan {
  const AdminVan({
    required this.vanId,
    required this.model,
    required this.plateNo,
    required this.seats,
    required this.inMaintenance,
  });

  final String vanId;
  final String model;
  final String plateNo;
  final int seats;
  final bool inMaintenance;

  factory AdminVan.fromJson(Map<String, dynamic> j) => AdminVan(
        vanId: j['van_id'] as String,
        model: j['model'] as String,
        plateNo: j['plate_no'] as String,
        seats: (j['seats'] as num).toInt(),
        inMaintenance: j['status'] == 'MAINTENANCE',
      );
}

/// One pricing rule (read only here; FR-10 editing is planned for v1.1).
class AdminPriceRule {
  const AdminPriceRule({required this.type, required this.rate, required this.driverAddon});

  /// DB value: PER_TRIP or PER_KM.
  final String type;
  final Money rate;
  final Money driverAddon;

  factory AdminPriceRule.fromJson(Map<String, dynamic> j) => AdminPriceRule(
        type: j['pricing_type'] as String,
        rate: Money.fromDb(j['rate']),
        driverAddon: Money.fromDb(j['driver_addon_fee']),
      );
}
