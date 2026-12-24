import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:vanq/core/app_services.dart';
import 'package:vanq/main.dart';
import 'package:vanq/widgets/vanq_widgets.dart';

Future<void> tapVisible(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void expectPrice(String label, String amount) {
  final row = find.widgetWithText(InfoRow, label);
  expect(row, findsOneWidget);
  expect(
    find.descendant(of: row, matching: find.text(amount)),
    findsOneWidget,
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'IT-10-01: Pricing remains consistent through booking submission',
    (tester) async {
      await tester.pumpWidget(
        VanqApp(services: AppServices.demo()),
      );
      await tester.pumpAndSettle();

      // UI-01 -> UI-02
      await tapVisible(tester, find.text('Customer'));
      expect(find.text('Where to next?'), findsOneWidget);

      // UI-02 -> UI-03
      await tapVisible(tester, find.text('Toyota Hiace 2023'));
      expect(find.text('Book your van'), findsOneWidget);

      await tapVisible(tester, find.text('Santubong'));
      await tapVisible(tester, find.text('With driver'));

      // Verify pricing on booking form
      expect(find.text('RM 450.00'), findsOneWidget);
      expect(find.text('RM 1,500.00'), findsOneWidget);

      await tapVisible(tester, find.text('Continue'));

      // UI-04: verify itemised pricing
      expect(find.text('Documents & summary'), findsOneWidget);

      expectPrice('Van rental · 3 days', 'RM 1,050.00');
      expectPrice('Driver fee', 'RM 450.00');
      expectPrice('Estimated total', 'RM 1,500.00');

      // Upload required documents
      await tapVisible(
        tester,
        find.descendant(
          of: find.byKey(const Key('upload_ic_passport')),
          matching: find.text('Upload'),
        ),
      );
      await tapVisible(tester, find.text('Take photo'));

      await tapVisible(
        tester,
        find.descendant(
          of: find.byKey(const Key('upload_rental_form')),
          matching: find.text('Upload'),
        ),
      );
      await tapVisible(tester, find.text('Choose file'));

      // Confirm price before submission
      expectPrice('Estimated total', 'RM 1,500.00');

      await tapVisible(tester, find.text('Submit booking'));

      expect(find.text('Booking request sent'), findsOneWidget);

      final ref = tester
          .widget<Text>(find.byKey(const Key('bookingRef')))
          .data!;

      expect(ref, matches(RegExp(r'^VQ-\d{4}-\d{4}$')));

      // Verify submitted booking on UI-06
      await tapVisible(tester, find.text('View my bookings'));

      expect(find.text('My bookings'), findsOneWidget);
      expect(find.text(ref), findsOneWidget);
    },
  );
}
