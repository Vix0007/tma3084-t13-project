// TC-01-07, TC-02-02, TC-03-02, TC-01-08 (STD Table 2.1, Widget): UI-02, UI-03, UI-04 and UI-06 with fakes.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:vanq/models/reservation.dart';
import 'package:vanq/providers/my_bookings_provider.dart';
import 'package:vanq/providers/reservation_provider.dart';
import 'package:vanq/screens/customer/booking_form_screen.dart';
import 'package:vanq/screens/customer/home_screen.dart';
import 'package:vanq/screens/customer/my_bookings_screen.dart';
import 'package:vanq/screens/customer/upload_summary_screen.dart';
import 'package:vanq/theme/app_theme.dart';
import 'package:vanq/widgets/vanq_widgets.dart';

import '../support/reservation_fakes.dart';

final now = DateTime.utc(2026, 12, 22, 2); // 10 AM Malaysia time

Future<void> pump(WidgetTester tester, Widget screen, {ReservationProvider? r, MyBookingsProvider? b}) async {
  tester.view.physicalSize = const Size(412, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light,
    home: MultiProvider(
      providers: [
        if (r != null) ChangeNotifierProvider.value(value: r),
        if (b != null) ChangeNotifierProvider.value(value: b),
      ],
      child: Scaffold(body: screen),
    ),
  ));
  await tester.pumpAndSettle();
}

bool enabled(WidgetTester tester, String label) =>
    tester.widget<VanqButton>(find.widgetWithText(VanqButton, label)).onPressed != null;

Finder inTile(String key, String text) => find.descendant(of: find.byKey(Key(key)), matching: find.text(text));

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('TC-01-07 UI-02: free and booked vans shown; group of 19 -> inline error, no new search', (tester) async {
    final repo = FakeReservationRepository();
    final r = ReservationProvider(repo, FakeFilePickerService());
    await pump(tester, const HomeScreen(), r: r);

    expect(repo.searchCalls, 1); // the first search runs when Home opens
    expect(find.text('Toyota Hiace 2023'), findsOneWidget);
    expect(find.text('Foton View CS2 2025'), findsOneWidget);
    expect(find.text('Available'), findsOneWidget);
    expect(find.text('Booked for these dates'), findsOneWidget);
    expect(find.textContaining('1 of 2 vans free'), findsOneWidget);
    expect(find.text('RM 350'), findsNWidgets(2));

    await tester.enterText(find.descendant(of: find.byKey(const Key('groupField')), matching: find.byType(TextField)), '19');
    await tester.tap(find.text('Check availability'));
    await tester.pumpAndSettle();
    expect(find.text('Our vans seat up to 18 people.'), findsOneWidget);
    expect(repo.searchCalls, 1);
  });

  testWidgets('TC-02-02 UI-03: no driver free -> note shown, With driver stays off, licence needed to continue',
      (tester) async {
    final repo = FakeReservationRepository(capacity: const DriverCapacity(activeDrivers: 2, peakWithDriver: 2));
    final r = ReservationProvider(repo, FakeFilePickerService(), clock: () => now);
    await r.search();
    await r.selectVan(r.vans.first);
    await pump(tester, const BookingFormScreen(), r: r);

    expect(find.byKey(const Key('noDriverNote')), findsOneWidget);
    expect(find.text('RM 1,050.00'), findsWidgets); // 3 started days x RM 350
    expect(enabled(tester, 'Continue'), isFalse);

    await tester.tap(find.text('With driver'));
    await tester.pumpAndSettle();
    expect(r.mode, RentalMode.selfDrive);
    expect(find.text('I hold a valid driving licence'), findsOneWidget);

    await tester.tap(find.text('I hold a valid driving licence'));
    await tester.pumpAndSettle();
    expect(enabled(tester, 'Continue'), isTrue);
  });

  testWidgets('TC-02-02 UI-03: With driver adds RM 150 a day and needs no licence', (tester) async {
    final r = ReservationProvider(FakeReservationRepository(), FakeFilePickerService(), clock: () => now);
    await r.search();
    await r.selectVan(r.vans.first);
    await pump(tester, const BookingFormScreen(), r: r);

    await tester.tap(find.text('With driver'));
    await tester.pumpAndSettle();
    expect(find.text('RM 450.00'), findsOneWidget); // driver fee, 3 days
    expect(find.text('RM 1,500.00'), findsOneWidget);
    expect(find.text('I hold a valid driving licence'), findsNothing);
    expect(enabled(tester, 'Continue'), isTrue);
  });

  testWidgets('TC-03-02 UI-04: Submit stays disabled until both documents are uploaded, then sends once',
      (tester) async {
    final repo = FakeReservationRepository();
    final r = ReservationProvider(repo, FakeFilePickerService(), clock: () => now);
    await r.search();
    await r.selectVan(r.vans.first);
    r.setLicence(true);
    await pump(tester, const UploadSummaryScreen(), r: r);

    expect(enabled(tester, 'Submit booking'), isFalse);
    await tester.tap(inTile('upload_ic_passport', 'Upload'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take photo'));
    await tester.pumpAndSettle();
    expect(find.text('ic.jpg · 1 KB · Uploaded'), findsOneWidget);
    expect(enabled(tester, 'Submit booking'), isFalse);

    await tester.tap(inTile('upload_rental_form', 'Upload'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose file'));
    await tester.pumpAndSettle();
    expect(enabled(tester, 'Submit booking'), isTrue);

    await tester.tap(find.text('Submit booking'));
    await tester.pumpAndSettle();
    expect(repo.submitted.length, 1);
    expect(find.text('Booking request sent'), findsOneWidget);
    expect(find.text('VQ-2026-0042'), findsOneWidget);
    expect(find.textContaining('Pending: awaiting document check and deposit'), findsOneWidget);
  });

  testWidgets('TC-03-02 UI-04: a 6 MB file shows the SRS message and is not uploaded', (tester) async {
    final repo = FakeReservationRepository();
    final r = ReservationProvider(repo, FakeFilePickerService(file: jpegFile(size: 6 * 1024 * 1024)), clock: () => now);
    await r.search();
    await r.selectVan(r.vans.first);
    await pump(tester, const UploadSummaryScreen(), r: r);

    await tester.tap(inTile('upload_ic_passport', 'Upload'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose file'));
    await tester.pumpAndSettle();
    expect(find.text('Please upload a JPG, PNG or PDF file under 5 MB.'), findsOneWidget);
    expect(repo.uploadCalls, 0);
    expect(enabled(tester, 'Submit booking'), isFalse);
  });

  testWidgets('TC-01-08 UI-06: own bookings, action-needed note, live update, cancel a Pending booking',
      (tester) async {
    final repo = FakeReservationRepository(bookings: [
      booking('VQ-2026-0012', 'PENDING'),
      booking('VQ-2026-0011', 'PENDING', start: DateTime(2027, 1, 20, 8), rejected: const [
        RejectedDoc(documentId: 'doc1', type: DocType.icPassport, reason: 'photo is blurry'),
      ]),
      booking('VQ-2026-0003', 'COMPLETED', start: DateTime(2026, 11, 2, 9)),
    ]);
    final b = MyBookingsProvider(repo, FakeFilePickerService())..start();
    await pump(tester, const MyBookingsScreen(), b: b);

    expect(find.text('VQ-2026-0012'), findsOneWidget);
    expect(find.text('Action needed: upload your IC / Passport again (photo is blurry)'), findsOneWidget);
    expect(find.text('Past'), findsWidgets);
    expect(find.text('VQ-2026-0003'), findsOneWidget);

    // Realtime: the Admin confirms VQ-2026-0012; the card changes without a refresh.
    repo.push([booking('VQ-2026-0012', 'CONFIRMED'), booking('VQ-2026-0003', 'COMPLETED')]);
    await tester.pumpAndSettle();
    expect(find.text('Confirmed'), findsOneWidget);
    expect(find.text('VQ-2026-0011'), findsNothing);

    // Cancel is offered only for Pending bookings (BR-08).
    repo.push([booking('VQ-2026-0012', 'PENDING')]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('VQ-2026-0012'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel booking'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel VQ-2026-0012?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel booking'));
    await tester.pumpAndSettle();
    expect(repo.cancelCalls, 1);

    expect(find.text('Booking VQ-2026-0012 cancelled.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5)); // let the toast time out
    await tester.pumpAndSettle();
  });
}
