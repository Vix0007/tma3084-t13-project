import '../data/sample_data.dart' show BookingStatus;

/// FR-21: one trip in the driver's schedule, as returned by `get_my_trips()` (SDS 4.3).
class Trip {
  Trip({
    required this.bookingId,
    required this.ref,
    required this.status,
    required this.startAt,
    required this.endAt,
    required this.groupSize,
    required this.pickup,
    required this.destination,
    required this.vanModel,
    required this.vanPlate,
    this.customerName,
    this.customerPhone,
  });

  final String bookingId;
  final String ref;
  BookingStatus status;
  final DateTime startAt;
  final DateTime endAt;
  final int groupSize;
  final String pickup;
  final String destination;
  final String vanModel;
  final String vanPlate;
  final String? customerName;
  final String? customerPhone;

  bool get isCompleted => status == BookingStatus.completed;

  /// A trip can be started from the day it begins (MYT) once it is CONFIRMED.
  bool canStart(DateTime now) =>
      status == BookingStatus.confirmed && !_mytDay(startAt).isAfter(_mytDay(now));

  factory Trip.fromJson(Map<String, dynamic> j) => Trip(
        bookingId: j['booking_id'] as String,
        ref: j['booking_ref'] as String,
        status: parseTripStatus(j['status'] as String),
        startAt: DateTime.parse(j['start_at'] as String).toUtc(),
        endAt: DateTime.parse(j['end_at'] as String).toUtc(),
        groupSize: (j['group_size'] as num?)?.toInt() ?? 0,
        pickup: j['pickup_location'] as String? ?? '',
        destination: j['destination'] as String? ?? '',
        vanModel: j['van_model'] as String? ?? '',
        vanPlate: j['van_plate'] as String? ?? '',
        customerName: j['customer_name'] as String?,
        customerPhone: j['customer_phone'] as String?,
      );
}

DateTime _mytDay(DateTime t) {
  final m = t.toUtc().add(const Duration(hours: 8));
  return DateTime.utc(m.year, m.month, m.day);
}

BookingStatus parseTripStatus(String db) => switch (db) {
      'PENDING' => BookingStatus.pending,
      'CONFIRMED' => BookingStatus.confirmed,
      'ONGOING' => BookingStatus.ongoing,
      'COMPLETED' => BookingStatus.completed,
      'CANCELLED' => BookingStatus.cancelled,
      _ => throw FormatException('Unknown booking status: $db'),
    };

String tripStatusToDb(BookingStatus s) => s.name.toUpperCase();

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "28 Nov, 9:00 AM" in Malaysia time.
String mytDateTime(DateTime t) {
  final m = t.toUtc().add(const Duration(hours: 8));
  final h12 = m.hour % 12 == 0 ? 12 : m.hour % 12;
  final mm = m.minute.toString().padLeft(2, '0');
  return '${m.day} ${_months[m.month - 1]}, $h12:$mm ${m.hour < 12 ? 'AM' : 'PM'}';
}
