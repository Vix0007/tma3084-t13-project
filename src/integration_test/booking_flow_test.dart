// TC-01-09 (STD Table 2.1, Integration): the whole customer booking flow on a phone or emulator, demo mode.
// Run:  cd src && flutter test integration_test/booking_flow_test.dart -d <device id>
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:vanq/core/app_services.dart';
import 'package:vanq/main.dart';

Future<void> tapVisible(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('TC-01-09: search -> UI-03 -> UI-04 upload -> submit -> reference on UI-06', (tester) async {
    await tester.pumpWidget(VanqApp(services: AppServices.demo()));
    await tester.pumpAndSettle();

    // UI-01 -> UI-02 (demo role button)
    await tapVisible(tester, find.text('Customer'));
    expect(find.text('Where to next?'), findsOneWidget);
    expect(find.textContaining('vans free'), findsOneWidget);

    // UI-02 -> UI-03: pick a free van
    await tapVisible(tester, find.text('Toyota Hiace 2023'));
    expect(find.text('Book your van'), findsOneWidget);
    await tapVisible(tester, find.text('Santubong'));
    await tapVisible(tester, find.text('I hold a valid driving licence'));
    await tapVisible(tester, find.text('Continue'));

    // UI-04: both documents, then submit
    expect(find.text('Documents & summary'), findsOneWidget);
    await tapVisible(tester, find.descendant(of: find.byKey(const Key('upload_ic_passport')), matching: find.text('Upload')));
    await tapVisible(tester, find.text('Take photo'));
    await tapVisible(tester, find.descendant(of: find.byKey(const Key('upload_rental_form')), matching: find.text('Upload')));
    await tapVisible(tester, find.text('Choose file'));
    expect(find.text('Santubong'), findsOneWidget); // in the summary
    await tapVisible(tester, find.text('Submit booking'));

    // Booking submitted -> UI-06
    expect(find.text('Booking request sent'), findsOneWidget);
    final ref = tester.widget<Text>(find.byKey(const Key('bookingRef'))).data!;
    expect(ref, matches(RegExp(r'^VQ-\d{4}-\d{4}$')));
    await tapVisible(tester, find.text('View my bookings'));
    expect(find.text('My bookings'), findsOneWidget);
    expect(find.text(ref), findsOneWidget);
    expect(find.text('Awaiting document check and deposit'), findsWidgets);
  });
}
