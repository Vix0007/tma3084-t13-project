import 'dart:async';

import '../core/money.dart';
import '../data/sample_data.dart';
import '../models/assignment_option.dart';
import '../models/finance.dart';
import '../models/suggestion.dart';
import '../services/ai_service.dart';
import 'assignment_repository.dart';
import 'finance_repository.dart';
import 'place_repository.dart';
import 'trip_repository.dart';
import '../models/trip.dart';

/// Demo mode (no Supabase settings): the prototype's sample data behind the real interfaces,
/// so the app, CI build and widget tests run without a backend.

class DemoAssignmentRepository implements IAssignmentRepository {
  @override
  Future<AssignmentOptions> loadOptions(String bookingId) async => AssignmentOptions(
        bookingId: bookingId,
        bookingRef: 'VQ-2026-0014',
        withDriver: bookingId != 'demo-self-drive',
        customerName: 'Lee Wei Ming',
        vans: const [
          VanOption(vanId: 'v2', plateNo: 'QSB 5678', model: 'Foton View CS2 2024', seats: 18, isFree: true),
          VanOption(vanId: 'v1', plateNo: 'QSA 1234', model: 'Toyota Hiace 2023', seats: 12, isFree: true),
          VanOption(vanId: 'v3', plateNo: 'QSC 2468', model: 'Toyota Hiace 2024', seats: 12, isFree: false,
              clashRef: 'VQ-2026-0013'),
        ],
        drivers: const [
          DriverOption(driverId: 'd2', fullName: 'Rahman', isFree: true),
          DriverOption(driverId: 'd1', fullName: 'Ahmad', isFree: false, clashRef: 'VQ-2026-0013'),
        ],
      );

  @override
  Future<BookingSummary> assign(String bookingId, String vanId, String? driverId) async => BookingSummary(
        bookingId: bookingId,
        bookingRef: 'VQ-2026-0014',
        status: 'PENDING',
        vanPlate: vanId == 'v1' ? 'QSA 1234' : 'QSB 5678',
        driverName: driverId == null ? null : 'Rahman',
      );
}

class DemoFinanceRepository implements IFinanceRepository {
  static const _nov = YearMonth(2026, 11);

  @override
  Future<void> recordDeposit(String bookingId, Money amount, DepositMethod method) async {}
  @override
  Future<void> recordTripIncome(String bookingId, Money amount) async {}
  @override
  Future<void> saveSalaries(YearMonth month) async {}

  @override
  Future<List<TripIncome>> ledger(YearMonth month) async {
    final rows = month == _nov ? incomeLedger : incomeLedger.skip(2);
    return [
      for (final e in rows)
        TripIncome(
          bookingId: e.title,
          bookingRef: e.title.split(' · ').first,
          van: e.title.split(' · ').last,
          withDriver: e.subtitle.contains('with driver'),
          endAt: DateTime.utc(2026, month.month, int.parse(e.subtitle.split(' ').first)),
          amount: Money.fromDb(e.amount.replaceAll(RegExp(r'[^0-9.]'), '')),
        ),
    ];
  }

  @override
  Future<List<SalaryLine>> previewSalaries(YearMonth month) async => month == _nov
      ? [
          SalaryLine(driverId: 'd1', driverName: 'Ahmad', tripCount: 3, rate: Money.fromRm(150), amount: Money.fromRm(450)),
          SalaryLine(driverId: 'd2', driverName: 'Rahman', tripCount: 1, rate: Money.fromRm(150), amount: Money.fromRm(150)),
        ]
      : [
          SalaryLine(driverId: 'd1', driverName: 'Ahmad', tripCount: 2, rate: Money.fromRm(150), amount: Money.fromRm(300)),
          SalaryLine(driverId: 'd2', driverName: 'Rahman', tripCount: 0, rate: Money.fromRm(150), amount: const Money.zero()),
        ];

  @override
  Future<IncomeSummary> summary(YearMonth month) async => month == _nov
      ? IncomeSummary(tripIncome: Money.fromRm(2450), depositsReceived: Money.fromRm(400), driverSalaries: Money.fromRm(600))
      : IncomeSummary(tripIncome: Money.fromRm(1120), depositsReceived: Money.fromRm(200), driverSalaries: Money.fromRm(300));

  @override
  Future<DriverEarnings> myEarnings(YearMonth month) async {
    final trips = month == _nov ? driverCompletedTrips : driverCompletedTrips.take(2);
    final list = [
      for (final t in trips)
        EarnedTrip(
          bookingRef: t.title.split(' · ').first,
          destination: t.title.split(' · ').last,
          van: t.subtitle.split(' · ').last,
          endAt: DateTime.utc(2026, month.month, int.parse(t.subtitle.split(' ').first)),
        ),
    ];
    return DriverEarnings(driverName: 'Ahmad', rate: Money.fromRm(150), trips: list, amount: Money.fromRm(150) * list.length);
  }
}

class DemoAiService implements AiService {
  int _calls = 0;

  /// Every second request fails, so both Figma states (results / fallback) can be demoed.
  @override
  Future<List<PlaceSuggestion>> getPlaceSuggestions(SuggestionRequest r) async {
    _calls++;
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (_calls.isEven) throw const AiUnavailableException();
    return [for (final i in aiPlaceIdeas) PlaceSuggestion(name: i.name, category: i.category, reason: i.reason)];
  }
}

class DemoPlaceRepository implements PlaceRepository {
  @override
  Future<List<PlaceSuggestion>> getPopularPlaces() async => builtInPopularPlaces;
}

class DemoTripRepository implements ITripRepository {
  final List<Trip> _trips = [
    Trip(
      bookingId: 'demo-t1', ref: 'VQ-2026-0009', status: BookingStatus.confirmed,
      startAt: DateTime.utc(2026, 11, 28, 1), endAt: DateTime.utc(2026, 11, 29, 10), groupSize: 8,
      pickup: 'Van Sewa Samariang base', destination: 'Semenggoh Nature Reserve',
      vanModel: 'Toyota Hiace 2024', vanPlate: 'QSC 2468', customerName: 'Muhammad Izzat', customerPhone: '012-345 6789',
    ),
    Trip(
      bookingId: 'demo-t2', ref: 'VQ-2026-0014', status: BookingStatus.confirmed,
      startAt: DateTime.now().toUtc().add(const Duration(days: 5)),
      endAt: DateTime.now().toUtc().add(const Duration(days: 5, hours: 10)), groupSize: 10,
      pickup: 'Kuching Waterfront Hotel', destination: 'Kuching City tour',
      vanModel: 'Foton View CS2 2024', vanPlate: 'QSB 5678', customerName: 'Lee Wei Ming', customerPhone: '016-889 0021',
    ),
  ];

  @override
  Future<List<Trip>> myTrips() async => _trips;

  @override
  Future<void> updateStatus(String bookingId, BookingStatus next) async {}
}
