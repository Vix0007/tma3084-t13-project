// TC-21-01 to TC-21-11 (STD Table 2.1): FR-21 driver trip schedule.
// 6 Unit (model + provider), 4 Widget (UI-07 Trips tab), 1 Integration (driver flow, provider + repository contract).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:vanq/core/app_services.dart';
import 'package:vanq/data/sample_data.dart' show BookingStatus;
import 'package:vanq/models/trip.dart';
import 'package:vanq/providers/trip_provider.dart';
import 'package:vanq/repositories/demo_repositories.dart';
import 'package:vanq/repositories/trip_repository.dart';
import 'package:vanq/screens/driver/trip_schedule_screen.dart';
import 'package:vanq/theme/app_theme.dart';

// "Today" for every test: 15 Dec 2026, 10:00 MYT.
final _now = DateTime.utc(2026, 12, 15, 2);

Trip trip(String id, DateTime startUtc,
        {BookingStatus status = BookingStatus.confirmed, String plate = 'QSB 5678', String dest = 'Kuching City tour'}) =>
    Trip(
      bookingId: id,
      ref: 'VQ-$id',
      status: status,
      startAt: startUtc,
      endAt: startUtc.add(const Duration(hours: 10)),
      groupSize: 10,
      pickup: 'Kuching Waterfront Hotel',
      destination: dest,
      vanModel: 'Foton View CS2 2024',
      vanPlate: plate,
      customerName: 'Lee Wei Ming',
      customerPhone: '016-889 0021',
    );

/// Mimics the server: only this driver's trips come back, and status moves forward only.
class FakeTripRepository implements ITripRepository {
  FakeTripRepository(this.trips, {this.loadError, this.updateError});
  List<Trip> trips;
  TripFailure? loadError;
  TripFailure? updateError;
  int loadCalls = 0;
  final updates = <String>[];

  @override
  Future<List<Trip>> myTrips() async {
    loadCalls++;
    if (loadError != null) throw loadError!;
    return [for (final t in trips) t];
  }

  @override
  Future<void> updateStatus(String bookingId, BookingStatus next) async {
    if (updateError != null) throw updateError!;
    updates.add('$bookingId->${next.name}');
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('Unit', () {
    test('TC-21-01 U: Trip.fromJson maps get_my_trips() columns and DB status', () {
      final t = Trip.fromJson({
        'booking_id': 'b1',
        'booking_ref': 'VQ-2026-0014',
        'status': 'CONFIRMED',
        'start_at': '2026-12-15T00:00:00+00:00',
        'end_at': '2026-12-15T10:00:00+00:00',
        'group_size': 10,
        'pickup_location': 'Kuching Waterfront Hotel',
        'destination': 'Kuching City tour',
        'van_model': 'Foton View CS2 2024',
        'van_plate': 'QSB 5678',
        'customer_name': 'Lee Wei Ming',
        'customer_phone': null,
      });
      expect(t.status, BookingStatus.confirmed);
      expect(t.vanPlate, 'QSB 5678');
      expect(t.customerPhone, isNull);
      expect(mytDateTime(t.startAt), '15 Dec, 8:00 AM');
      expect(() => parseTripStatus('BOGUS'), throwsFormatException);
    });

    test('TC-21-02 U: Start is offered from the trip day (MYT), not before; End only when Ongoing', () {
      expect(trip('a', DateTime.utc(2026, 12, 15, 0)).canStart(_now), isTrue); // 8 AM MYT today
      expect(trip('b', DateTime.utc(2026, 12, 14, 16)).canStart(_now), isTrue); // midnight MYT, still today
      expect(trip('c', DateTime.utc(2026, 12, 16, 0)).canStart(_now), isFalse); // tomorrow
      expect(trip('d', DateTime.utc(2026, 12, 15, 0), status: BookingStatus.ongoing).canStart(_now), isFalse);
    });

    test('TC-21-03 U: Upcoming and Completed tabs are separate and sorted by start time', () async {
      final repo = FakeTripRepository([
        trip('late', DateTime.utc(2026, 12, 20)),
        trip('done', DateTime.utc(2026, 11, 28), status: BookingStatus.completed),
        trip('soon', DateTime.utc(2026, 12, 16)),
        trip('now', DateTime.utc(2026, 12, 15), status: BookingStatus.ongoing),
      ]);
      final p = TripProvider(repo, clock: () => _now);
      await p.load();
      expect([for (final t in p.upcoming) t.bookingId], ['now', 'soon', 'late']);
      expect([for (final t in p.completed) t.bookingId], ['done']);
    });

    test('TC-21-04 U: no assigned trips -> empty lists, loaded without error', () async {
      final p = TripProvider(FakeTripRepository([]), clock: () => _now);
      await p.load();
      expect(p.hasLoaded, isTrue);
      expect(p.loadFailure, isNull);
      expect(p.trips, isEmpty);
      expect(p.visible, isEmpty);
    });

    test('TC-21-05 U: network loss on load -> loadFailure set; Retry then loads the trips', () async {
      final repo = FakeTripRepository([trip('a', DateTime.utc(2026, 12, 16))], loadError: TripFailure.network);
      final p = TripProvider(repo, clock: () => _now);
      await p.load();
      expect(p.loadFailure, same(TripFailure.network));
      expect(p.hasLoaded, isFalse);
      expect(p.isLoading, isFalse);
      repo.loadError = null;
      await p.load();
      expect(p.loadFailure, isNull);
      expect(p.trips, hasLength(1));
      expect(repo.loadCalls, 2);
    });

    test('TC-21-06 U: a failed Start leaves the trip unchanged and shows the message; a server rejection reloads', () async {
      final t = trip('a', DateTime.utc(2026, 12, 15));
      final repo = FakeTripRepository([t], updateError: TripFailure.network);
      final p = TripProvider(repo, clock: () => _now);
      await p.load();
      expect(await p.advance(p.trips.first), isNull);
      expect(p.trips.first.status, BookingStatus.confirmed); // not changed locally
      expect(p.actionError, TripFailure.network.message);
      expect(repo.loadCalls, 1); // offline: no reload attempt

      repo.updateError = TripFailure.wrongStep; // e.g. Admin already changed it
      expect(await p.advance(p.trips.first), isNull);
      expect(p.actionError, TripFailure.wrongStep.message);
      expect(repo.loadCalls, 2); // list refreshed from the server
      expect(p.isUpdating, isFalse);
    });
  });

  group('Widget (UI-07)', () {
    Future<FakeTripRepository> pumpScreen(WidgetTester tester, FakeTripRepository repo) async {
      tester.view.physicalSize = const Size(412, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final services = AppServices(
        assignment: DemoAssignmentRepository(),
        finance: DemoFinanceRepository(),
        ai: DemoAiService(),
        places: DemoPlaceRepository(),
        trips: repo,
      );
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Provider<AppServices>.value(
          value: services,
          // The real screen reads the clock through TripProvider(DateTime.now); trips below start at fixed
          // dates well in the past / far in the future so "now" does not matter.
          child: const Scaffold(body: TripScheduleScreen()),
        ),
      ));
      await tester.pumpAndSettle();
      return repo;
    }

    final past = DateTime.utc(2026, 1, 10, 1);
    final future = DateTime.utc(2099, 1, 10, 1);

    testWidgets('TC-21-07 W: assigned trip shows van plate, dates, destination and customer contact', (tester) async {
      await pumpScreen(tester, FakeTripRepository([trip('A1', past, plate: 'QSC 2468', dest: 'Semenggoh')]));
      expect(find.text('Semenggoh'), findsOneWidget);
      expect(find.textContaining('QSC 2468'), findsOneWidget);
      expect(find.textContaining('10 Jan, 9:00 AM'), findsOneWidget);
      expect(find.textContaining('016-889 0021'), findsOneWidget);
      expect(find.text('Start trip'), findsOneWidget);
    });

    testWidgets('TC-21-08 W: no trips -> "No trips assigned yet"', (tester) async {
      await pumpScreen(tester, FakeTripRepository([]));
      expect(find.text('No trips assigned yet'), findsOneWidget);
    });

    testWidgets('TC-21-09 W: network loss -> retry banner; Retry shows the trips', (tester) async {
      final repo = FakeTripRepository([trip('A1', past)], loadError: TripFailure.network);
      await pumpScreen(tester, repo);
      expect(find.text(TripFailure.network.message), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Kuching City tour'), findsNothing);

      repo.loadError = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsNothing);
      expect(find.text('Kuching City tour'), findsOneWidget);
    });

    testWidgets('TC-21-10 W: a future trip cannot be started; Start -> End (confirm dialog) -> Completed tab', (tester) async {
      final repo = FakeTripRepository([trip('A1', past, dest: 'Today trip'), trip('A2', future, dest: 'Later trip')]);
      await pumpScreen(tester, repo);
      expect(find.text('Starts on 10 Jan'), findsOneWidget); // the far-future trip, button disabled
      expect(find.text('Start trip'), findsOneWidget);

      await tester.tap(find.text('Start trip'));
      await tester.pumpAndSettle();
      expect(repo.updates, ['A1->ongoing']);
      expect(find.text('End trip'), findsOneWidget);

      await tester.tap(find.text('End trip'));
      await tester.pumpAndSettle();
      expect(find.text('End this trip?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(repo.updates, ['A1->ongoing']); // cancelled: nothing sent

      await tester.tap(find.text('End trip'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('End trip')));
      await tester.pumpAndSettle();
      expect(repo.updates, ['A1->ongoing', 'A1->completed']);
      expect(find.text('Today trip'), findsNothing); // moved off Upcoming

      await tester.tap(find.text('Completed'));
      await tester.pumpAndSettle();
      expect(find.text('Today trip'), findsOneWidget);
      expect(find.text('Trip completed'), findsOneWidget);
    });
  });

  group('Integration', () {
    test('TC-21-11 I: driver flow - load own trips, Start, End; Admin-side repo sees ongoing then completed', () async {
      final mine = trip('mine', DateTime.utc(2026, 12, 15), dest: 'Bako');
      final repo = FakeTripRepository([mine]); // Driver B's trips are never in this list (server-side filter)
      final p = TripProvider(repo, clock: () => _now);
      await p.load();
      expect(p.upcoming.map((t) => t.bookingId), ['mine']);

      expect(await p.advance(p.trips.first), BookingStatus.ongoing);
      expect(await p.advance(p.trips.first), BookingStatus.completed);
      expect(await p.advance(p.trips.first), isNull); // nothing after Completed, no request sent
      expect(repo.updates, ['mine->ongoing', 'mine->completed']);
      expect(p.upcoming, isEmpty);
      expect(p.completed.map((t) => t.bookingId), ['mine']);
    });
  });
}
