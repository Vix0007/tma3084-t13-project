import '../core/money.dart';

/// FR-30 data (SDS 3.3).
enum DepositMethod {
  cash('CASH'),
  bankTransfer('BANK_TRANSFER');

  const DepositMethod(this.db);
  final String db;
}

class TripIncome {
  const TripIncome({
    required this.bookingId,
    required this.bookingRef,
    required this.van,
    required this.withDriver,
    required this.endAt,
    required this.amount,
  });

  final String bookingId;
  final String bookingRef;
  final String van;
  final bool withDriver;
  final DateTime endAt;
  final Money amount;

  factory TripIncome.fromJson(Map<String, dynamic> j) => TripIncome(
        bookingId: j['booking_id'] as String,
        bookingRef: j['booking_ref'] as String,
        van: j['van'] as String,
        withDriver: j['rental_mode'] == 'WITH_DRIVER',
        endAt: DateTime.parse(j['end_at'] as String),
        amount: Money.fromDb(j['amount']),
      );
}

class SalaryLine {
  const SalaryLine({
    required this.driverId,
    required this.driverName,
    required this.tripCount,
    required this.rate,
    required this.amount,
  });

  final String driverId;
  final String driverName;
  final int tripCount;
  final Money rate;
  final Money amount;

  factory SalaryLine.fromJson(Map<String, dynamic> j) => SalaryLine(
        driverId: j['driver_id'] as String,
        driverName: j['full_name'] as String,
        tripCount: (j['trip_count'] as num).toInt(),
        rate: Money.fromDb(j['rate_used']),
        amount: Money.fromDb(j['amount']),
      );
}

class IncomeSummary {
  const IncomeSummary({
    required this.tripIncome,
    required this.depositsReceived,
    required this.driverSalaries,
  });

  const IncomeSummary.empty()
      : tripIncome = const Money.zero(),
        depositsReceived = const Money.zero(),
        driverSalaries = const Money.zero();

  final Money tripIncome;
  final Money depositsReceived;
  final Money driverSalaries;

  /// Net revenue = trip income − salaries (deposits are part of trip income, SDS 3.3 FR-30 step 5).
  Money get netRevenue => tripIncome - driverSalaries;

  factory IncomeSummary.fromJson(Map<String, dynamic> j) => IncomeSummary(
        tripIncome: Money.fromDb(j['trip_income']),
        depositsReceived: Money.fromDb(j['deposits_received']),
        driverSalaries: Money.fromDb(j['driver_salaries']),
      );
}

class EarnedTrip {
  const EarnedTrip({required this.bookingRef, required this.destination, required this.van, required this.endAt});

  final String bookingRef;
  final String destination;
  final String van;
  final DateTime endAt;

  factory EarnedTrip.fromJson(Map<String, dynamic> j) => EarnedTrip(
        bookingRef: j['booking_ref'] as String,
        destination: j['destination'] as String,
        van: j['van'] as String,
        endAt: DateTime.parse(j['end_at'] as String),
      );
}

class DriverEarnings {
  const DriverEarnings({required this.driverName, required this.rate, required this.trips, required this.amount});

  final String driverName;
  final Money rate;
  final List<EarnedTrip> trips;
  final Money amount;

  factory DriverEarnings.fromJson(Map<String, dynamic> j) => DriverEarnings(
        driverName: j['driver_name'] as String? ?? '',
        rate: Money.fromDb(j['rate']),
        trips: [for (final t in (j['trips'] as List? ?? const [])) EarnedTrip.fromJson(t as Map<String, dynamic>)],
        amount: Money.fromDb(j['amount']),
      );
}
