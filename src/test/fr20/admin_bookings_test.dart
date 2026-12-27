// TC-20-04 to TC-20-11: FR-20 live admin bookings (UI-08 dashboard, UI-11 booking review).
// 6 Unit (model + provider), 3 Widget (UI-11), 1 Integration (verify, deposit and assign confirm a booking).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:vanq/core/app_services.dart';
import 'package:vanq/core/money.dart';
import 'package:vanq/data/sample_data.dart' show BookingStatus, VanState;
import 'package:vanq/models/admin_booking.dart';
import 'package:vanq/models/finance.dart' show DepositMethod;
import 'package:vanq/providers/admin_bookings_provider.dart';
import 'package:vanq/repositories/admin_booking_repository.dart';
import 'package:vanq/repositories/demo_repositories.dart';
import 'package:vanq/repositories/finance_repository.dart';
import 'package:vanq/screens/admin/booking_review_screen.dart';
import 'package:vanq/theme/app_theme.dart';

AdminDocument doc(String id, String type, {String status = 'PENDING', String? reason}) => AdminDocument(
    documentId: id, docType: type, storagePath: 'u1/$id.png', reviewStatus: status, rejectReason: reason);

AdminBooking booking(
  String id, {
  BookingStatus status = BookingStatus.pending,
  bool withDriver = true,
  bool hasDriver = false,
  bool deposit = false,
  List<AdminDocument>? docs,
  DateTime? start,
  String? vanId,
  String? driverName,
}) =>
    AdminBooking(
      bookingId: id,
      ref: 'VQ-$id',
      status: status,
      withDriver: withDriver,
      startAt: start ?? DateTime.utc(2026, 12, 29, 1),
      endAt: (start ?? DateTime.utc(2026, 12, 29, 1)).add(const Duration(hours: 30)),
      groupSize: 8,
      quoted: Money.fromRm(1500),
      vanModel: 'Foton View CS2 2024',
      vanPlate: 'QSB 5678 B',
      destination: 'Semenggoh Nature Reserve',
      pickup: 'Van Sewa Samariang base',
      customerName: 'Jordan El Nina',
      customerPhone: '+60136753528',
      documents: docs ?? [doc('d1-$id', 'IC_PASSPORT'), doc('d2-$id', 'RENTAL_FORM')],
      depositReceived: deposit,
      hasDriver: hasDriver,
      vanId: vanId,
      driverName: driverName,
    );

/// Mimics the database: BR-06 confirms a booking by itself once documents, deposit and driver are in place.
class FakeAdminRepo implements IAdminBookingRepository {
  FakeAdminRepo(this.items, {this.loadError, this.actionError});
  List<AdminBooking> items;
  AdminBookingFailure? loadError;
  AdminBookingFailure? actionError;
  List<AdminVan> vanList = const [];
  int loadCalls = 0;

  @override
  Future<List<AdminBooking>> bookings() async {
    loadCalls++;
    if (loadError != null) throw loadError!;
    return List.of(items);
  }

  @override
  Future<List<AdminVan>> vans() async => vanList;

  @override
  Future<List<AdminPriceRule>> pricing() async => [
        AdminPriceRule(type: 'PER_TRIP', rate: Money.fromRm(350), driverAddon: Money.fromRm(150)),
      ];

  @override
  Future<String> documentUrl(String storagePath) async => 'https://example.invalid/$storagePath';

  @override
  Future<void> verifyDocument(String documentId) async => _review(documentId, 'VERIFIED', null);

  @override
  Future<void> rejectDocument(String documentId, String reason) async => _review(documentId, 'REJECTED', reason);

  void _review(String documentId, String status, String? reason) {
    if (actionError != null) throw actionError!;
    items = [
      for (final b in items)
        b.documents.any((d) => d.documentId == documentId)
            ? _confirmIfReady(_with(b,
                docs: [
                  for (final d in b.documents)
                    d.documentId == documentId ? doc(d.documentId, d.docType, status: status, reason: reason) : d,
                ]))
            : b,
    ];
  }

  /// Called by [FakeFinance] and by tests that stand in for the assign screen.
  void markDeposit(String bookingId) => items = [
        for (final b in items) b.bookingId == bookingId ? _confirmIfReady(_with(b, deposit: true)) : b,
      ];

  void assignDriver(String bookingId) => items = [
        for (final b in items)
          b.bookingId == bookingId ? _confirmIfReady(_with(b, hasDriver: true, driverName: 'Ahmad')) : b,
      ];

  AdminBooking _with(AdminBooking b, {List<AdminDocument>? docs, bool? deposit, bool? hasDriver, String? driverName}) =>
      booking(
        b.bookingId,
        status: b.status,
        withDriver: b.withDriver,
        hasDriver: hasDriver ?? b.hasDriver,
        deposit: deposit ?? b.depositReceived,
        docs: docs ?? b.documents,
        driverName: driverName ?? b.driverName,
      );

  AdminBooking _confirmIfReady(AdminBooking b) => b.isPending && b.readyToConfirm
      ? booking(b.bookingId,
          status: BookingStatus.confirmed,
          withDriver: b.withDriver,
          hasDriver: b.hasDriver,
          deposit: true,
          docs: b.documents,
          driverName: b.driverName)
      : b;
}

class FakeFinance extends DemoFinanceRepository {
  FakeFinance(this.repo, {this.error});
  final FakeAdminRepo repo;
  FinanceFailure? error;
  final deposits = <String>[];

  @override
  Future<void> recordDeposit(String bookingId, Money amount, DepositMethod method) async {
    if (error != null) throw error!;
    deposits.add('$bookingId ${amount.toDb()} ${method.db}');
    repo.markDeposit(bookingId);
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('Unit', () {
    test('TC-20-04 U: AdminBooking.fromJson maps the nested PostgREST row (object or list embeds)', () {
      Map<String, dynamic> row({Object? deposits}) => {
            'booking_id': 'b1',
            'booking_ref': 'VQ-2026-0002',
            'status': 'PENDING',
            'rental_mode': 'WITH_DRIVER',
            'start_at': '2026-12-29T01:00:00+00:00',
            'end_at': '2026-12-31T10:00:00+00:00',
            'group_size': 8,
            'pickup_location': 'Van Sewa Samariang base',
            'quoted_price': 1500,
            'driver_id': 'drv1',
            'van_id': 'van1',
            'customer': {'full_name': 'Jordan El Nina', 'phone': '+60136753528'},
            'van': {'model': 'Foton View CS2 2024', 'plate_no': 'QSB 5678 B'},
            'destination': {'name': 'Semenggoh Nature Reserve'},
            'driver': {
              'profiles': {'full_name': 'Ahmad'}
            },
            'booking_documents': [
              {'document_id': 'd2', 'doc_type': 'RENTAL_FORM', 'storage_path': 'u/2.png', 'review_status': 'PENDING'},
              {
                'document_id': 'd1',
                'doc_type': 'IC_PASSPORT',
                'storage_path': 'u/1.png',
                'review_status': 'REJECTED',
                'reject_reason': 'blurry'
              },
            ],
            'deposits': deposits,
          };

      final a = AdminBooking.fromJson(row(deposits: {'amount': '100.00', 'status': 'RECEIVED'}));
      expect(a.ref, 'VQ-2026-0002');
      expect(a.status, BookingStatus.pending);
      expect(a.withDriver, isTrue);
      expect(a.hasDriver, isTrue);
      expect(a.driverName, 'Ahmad');
      expect(a.customerName, 'Jordan El Nina');
      expect(a.vanModel, 'Foton View CS2 2024');
      expect(a.destination, 'Semenggoh Nature Reserve');
      expect(a.quoted.format(), 'RM 1,500.00');
      expect(a.startAt, DateTime.utc(2026, 12, 29, 1));
      expect(a.documents.map((d) => d.docType), ['IC_PASSPORT', 'RENTAL_FORM']); // sorted
      expect(a.documents.first.isRejected, isTrue);
      expect(a.documents.first.rejectReason, 'blurry');
      expect(a.depositReceived, isTrue);
      expect(a.depositAmount!.format(), 'RM 100.00');

      final b = AdminBooking.fromJson(row(deposits: [
        {'amount': 100, 'status': 'UNPAID'}
      ]));
      expect(b.depositReceived, isFalse); // an UNPAID row is not a received deposit
      expect(AdminBooking.fromJson(row(deposits: null)).depositReceived, isFalse);
      expect(AdminBooking.fromJson(row(deposits: <Object>[])).depositReceived, isFalse);
    });

    test('TC-20-05 U: ready only when both documents are verified, the deposit is in and a driver is set (BR-06)', () {
      final verified = [doc('a', 'IC_PASSPORT', status: 'VERIFIED'), doc('b', 'RENTAL_FORM', status: 'VERIFIED')];
      expect(booking('1', docs: verified, deposit: true, hasDriver: true).readyToConfirm, isTrue);
      expect(booking('1', docs: verified, deposit: true).readyToConfirm, isFalse); // With-driver, no driver
      expect(booking('1', docs: verified, deposit: true, withDriver: false).readyToConfirm, isTrue); // self-drive
      expect(booking('1', docs: verified, hasDriver: true).readyToConfirm, isFalse); // no deposit
      expect(booking('1', docs: [verified.first], deposit: true, hasDriver: true).readyToConfirm, isFalse); // 1 doc
      expect(
          booking('1',
                  docs: [doc('a', 'IC_PASSPORT', status: 'VERIFIED'), doc('b', 'IC_PASSPORT', status: 'VERIFIED')],
                  deposit: true,
                  hasDriver: true)
              .readyToConfirm,
          isFalse); // two of the same type
    });

    test('TC-20-06 U: load lists the pending bookings first; a failed load keeps the message and Retry works', () async {
      final repo = FakeAdminRepo([
        booking('late', start: DateTime.utc(2026, 12, 30)),
        booking('done', status: BookingStatus.completed, start: DateTime.utc(2026, 12, 1)),
        booking('soon', start: DateTime.utc(2026, 12, 28)),
      ], loadError: AdminBookingFailure.network);
      final p = AdminBookingsProvider(repo, FakeFinance(repo));
      await p.load();
      expect(p.loadError, AdminBookingFailure.network.message);
      expect(p.hasLoaded, isFalse);
      expect(p.isLoading, isFalse);

      repo.loadError = null;
      await p.load();
      expect(p.loadError, isNull);
      expect(p.pending.map((b) => b.bookingId), ['late', 'soon']);
      expect(p.sortedForList.map((b) => b.bookingId), ['soon', 'late', 'done']);
      expect(p.priceRules.single.rate.format(), 'RM 350.00');
    });

    test('TC-20-07 U: dashboard counts and fleet states come from the live bookings', () async {
      final now = DateTime.utc(2026, 12, 27, 4); // 27 Dec 12:00 MYT
      final repo = FakeAdminRepo([
        booking('p', vanId: 'v-p', start: DateTime.utc(2026, 12, 27, 1)),
        booking('c', status: BookingStatus.confirmed, vanId: 'v-c', start: DateTime.utc(2026, 12, 26, 1)),
        booking('o', status: BookingStatus.ongoing, vanId: 'v-o', start: DateTime.utc(2026, 12, 27, 1), driverName: 'Ahmad'),
        booking('x', status: BookingStatus.completed, vanId: 'v-x', start: DateTime.utc(2026, 12, 27, 1)),
      ])
        ..vanList = const [
          AdminVan(vanId: 'v-free', model: 'Free', plateNo: 'A 1', seats: 12, inMaintenance: false),
          AdminVan(vanId: 'v-p', model: 'Pending', plateNo: 'A 2', seats: 12, inMaintenance: false),
          AdminVan(vanId: 'v-o', model: 'Out', plateNo: 'A 3', seats: 12, inMaintenance: false),
          AdminVan(vanId: 'v-x', model: 'Done', plateNo: 'A 4', seats: 12, inMaintenance: false),
          AdminVan(vanId: 'v-m', model: 'Fix', plateNo: 'A 5', seats: 12, inMaintenance: true),
        ];
      final p = AdminBookingsProvider(repo, FakeFinance(repo));
      await p.load();
      expect(p.pending.length, 1);
      expect(p.confirmedCount, 1);
      expect(p.ongoingCount, 1);
      final fleet = {for (final v in p.fleetToday(now)) v.name: v};
      expect(fleet['Free']!.state, VanState.available);
      expect(fleet['Pending']!.state, VanState.booked);
      expect(fleet['Out']!.state, VanState.onTrip);
      expect(fleet['Out']!.detail, 'A 3 · 12 seats · Driver Ahmad');
      expect(fleet['Done']!.state, VanState.available); // a completed trip does not block the van
      expect(fleet['Fix']!.state, VanState.maintenance);
    });

    test('TC-20-08 U: a failed action shows the message, frees the screen and changes nothing', () async {
      final repo = FakeAdminRepo([booking('1')], actionError: AdminBookingFailure.network);
      final p = AdminBookingsProvider(repo, FakeFinance(repo));
      await p.load();
      final b = p.byId('1')!;
      expect(await p.verify(b, b.documents.first), isFalse);
      expect(p.actionError, AdminBookingFailure.network.message);
      expect(p.isBusy, isFalse);
      expect(p.byId('1')!.documents.first.isVerified, isFalse);

      repo.actionError = null;
      expect(await p.verify(b, b.documents.first), isTrue);
      expect(p.actionError, isNull);
      expect(p.byId('1')!.documents.first.isVerified, isTrue);

      final failing = FakeFinance(repo, error: FinanceFailure.network);
      final p2 = AdminBookingsProvider(repo, failing);
      await p2.load();
      expect(await p2.receiveDeposit(p2.byId('1')!), isFalse);
      expect(p2.actionError, FinanceFailure.network.message);
      expect(failing.deposits, isEmpty);
    });

    test('TC-20-09 U: rejecting a document keeps the booking Pending and records the reason', () async {
      final repo = FakeAdminRepo([booking('1')]);
      final p = AdminBookingsProvider(repo, FakeFinance(repo));
      await p.load();
      final b = p.byId('1')!;
      expect(await p.reject(b, b.documents.first, 'Photo is blurry'), isTrue);
      final d = p.byId('1')!.documents.first;
      expect(d.isRejected, isTrue);
      expect(d.rejectReason, 'Photo is blurry');
      expect(p.byId('1')!.status, BookingStatus.pending);
      expect(p.takeConfirmedRef(), isNull);
    });
  });

  group('Widget (UI-11)', () {
    Future<(AdminBookingsProvider, FakeAdminRepo, FakeFinance)> pumpReview(
        WidgetTester tester, FakeAdminRepo repo) async {
      tester.view.physicalSize = const Size(412, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final finance = FakeFinance(repo);
      final provider = AdminBookingsProvider(repo, finance);
      await provider.load();
      final services = AppServices(
        assignment: DemoAssignmentRepository(),
        finance: finance,
        ai: DemoAiService(),
        places: DemoPlaceRepository(),
        trips: DemoTripRepository(),
        adminBookings: repo,
      );
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Provider<AppServices>.value(
          value: services,
          child: ChangeNotifierProvider<AdminBookingsProvider>.value(
            value: provider,
            child: const BookingReviewScreen(bookingId: '1'),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return (provider, repo, finance);
    }

    testWidgets('TC-20-10 W: shows the live booking, its documents and what is still to do', (tester) async {
      await pumpReview(tester, FakeAdminRepo([booking('1')]));
      expect(find.text('Jordan El Nina'), findsOneWidget);
      expect(find.textContaining('VQ-1'), findsWidgets);
      expect(find.textContaining('Foton View CS2 2024'), findsWidgets);
      expect(find.text('Semenggoh Nature Reserve'), findsOneWidget);
      expect(find.text('RM 1,500.00'), findsOneWidget);
      expect(find.text('IC / Passport'), findsOneWidget);
      expect(find.text('Signed rental form'), findsOneWidget);
      expect(find.text('Waiting for your check'), findsNWidgets(2));
      expect(find.textContaining('Still to do: verify both documents, mark the deposit as received, assign a driver.'),
          findsOneWidget);
      expect(find.text('Assign van & driver'), findsOneWidget);
    });

    testWidgets('TC-20-11 W: Verify marks the document checked; a network error shows a message and keeps it open',
        (tester) async {
      final repo = FakeAdminRepo([booking('1')], actionError: AdminBookingFailure.network);
      await pumpReview(tester, repo);
      await tester.tap(find.text('Verify').first);
      await tester.pumpAndSettle();
      expect(find.text(AdminBookingFailure.network.message), findsOneWidget);
      expect(find.text('Waiting for your check'), findsNWidgets(2));

      repo.actionError = null;
      await tester.pump(const Duration(seconds: 5)); // let the first message go
      await tester.tap(find.text('Verify').first);
      await tester.pumpAndSettle();
      expect(find.text('Checked'), findsOneWidget);
      expect(find.text('Waiting for your check'), findsOneWidget);
    });

    testWidgets('TC-20-12 W: a booking that is not found says so instead of showing a fake one', (tester) async {
      await pumpReview(tester, FakeAdminRepo([booking('other')]));
      expect(find.text('Booking not found. Go back and open it again.'), findsOneWidget);
    });
  });

  group('Integration', () {
    test('TC-20-13 I: verify both documents, record the deposit and assign -> the booking is Confirmed once', () async {
      final repo = FakeAdminRepo([booking('1')]);
      final finance = FakeFinance(repo);
      final p = AdminBookingsProvider(repo, finance);
      await p.load();

      var b = p.byId('1')!;
      expect(await p.verify(b, b.documents[0]), isTrue);
      b = p.byId('1')!;
      expect(await p.verify(b, b.documents[1]), isTrue);
      expect(p.byId('1')!.status, BookingStatus.pending);
      expect(await p.receiveDeposit(p.byId('1')!), isTrue);
      expect(finance.deposits, ['1 100.00 BANK_TRANSFER']);
      expect(p.byId('1')!.status, BookingStatus.pending); // still no driver (With driver)
      expect(p.takeConfirmedRef(), isNull);

      repo.assignDriver('1'); // what the assign screen does through assign_booking
      await p.refresh('1');
      expect(p.byId('1')!.status, BookingStatus.confirmed);
      expect(p.byId('1')!.driverName, 'Ahmad');
      expect(p.takeConfirmedRef(), 'VQ-1');
      expect(p.takeConfirmedRef(), isNull); // told once only
      expect(p.pending, isEmpty);
    });
  });
}
