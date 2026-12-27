import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:vanq/models/reservation.dart';
import 'package:vanq/providers/reservation_provider.dart';
import 'package:vanq/screens/customer/upload_summary_screen.dart';
import 'package:vanq/theme/app_theme.dart';
import 'package:vanq/widgets/vanq_widgets.dart';

import '../support/reservation_fakes.dart';

final now = DateTime.utc(2026, 12, 22, 2);

Future<void> pumpPricing(
  WidgetTester tester, {
  required RentalMode mode,
  required int days,
}) async {
  final repo = FakeReservationRepository();

  final r = ReservationProvider(
    repo,
    FakeFilePickerService(),
    clock: () => now,
  );

  final start = DateTime(2026, 12, 24, 9);

  r.setStart(start);
  r.setEnd(start.add(Duration(days: days)));

  await r.search();
  await r.selectVan(r.vans.first);

  r.setMode(mode);
  r.setLicence(true);

  tester.view.physicalSize = const Size(412, 2400);
  tester.view.devicePixelRatio = 1;

  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: ChangeNotifierProvider.value(
        value: r,
        child: const Scaffold(
          body: UploadSummaryScreen(),
        ),
      ),
    ),
  );

  await tester.pumpAndSettle();
}

void expectPrice(String label, String amount) {
  final row = find.widgetWithText(InfoRow, label);

  expect(row, findsOneWidget);

  expect(
    find.descendant(
      of: row,
      matching: find.text(amount),
    ),
    findsOneWidget,
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('FR-10 Pricing Widget Tests', () {
    testWidgets(
      'WT-10-01: Self-drive one-day total',
      (tester) async {
        await pumpPricing(
          tester,
          mode: RentalMode.selfDrive,
          days: 1,
        );

        expectPrice('Estimated total', 'RM 350.00');
        expectPrice('Driver fee', 'RM 0.00');
      },
    );

    testWidgets(
      'WT-10-02: With-driver one-day total',
      (tester) async {
        await pumpPricing(
          tester,
          mode: RentalMode.withDriver,
          days: 1,
        );

        expectPrice('Estimated total', 'RM 500.00');
      },
    );

    testWidgets(
      'WT-10-03: Itemised pricing breakdown',
      (tester) async {
        await pumpPricing(
          tester,
          mode: RentalMode.withDriver,
          days: 1,
        );

        expectPrice('Van rental · 1 day', 'RM 350.00');
        expectPrice('Driver fee', 'RM 150.00');
        expectPrice('Estimated total', 'RM 500.00');
      },
    );

    testWidgets(
      'WT-10-04: With-driver three-day pricing',
      (tester) async {
        await pumpPricing(
          tester,
          mode: RentalMode.withDriver,
          days: 3,
        );

        expectPrice('Van rental · 3 days', 'RM 1,050.00');
        expectPrice('Driver fee', 'RM 450.00');
        expectPrice('Estimated total', 'RM 1,500.00');
      },
    );
  });
}
