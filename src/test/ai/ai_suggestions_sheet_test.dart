// TC-AI-01 and TC-AI-02 (STD Table 2.2): AI (widget test) with a fake service.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:vanq/providers/ai_suggestions_provider.dart';
import 'package:vanq/screens/customer/ai_suggestions_sheet.dart';
import 'package:vanq/services/ai_service.dart';
import 'package:vanq/theme/app_theme.dart';

import '../support/fakes.dart';

Future<void> pumpSheet(WidgetTester tester, FakeAiService ai, {int days = 3, bool consent = true}) async {
  tester.view.physicalSize = const Size(412, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final provider = AiSuggestionsProvider(ai, FakePlaceRepository(),
      loadConsent: () async => consent, saveConsent: () async {});
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(
      body: ChangeNotifierProvider.value(
        value: provider..init(),
        child: AiSuggestionsSheet(area: 'Kuching', days: days, groupSize: 4),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  for (final n in [3, 4, 5]) {
    testWidgets('TC-AI-01: $n places -> $n cards with name, category, reason and the disclaimer', (tester) async {
      final ai = FakeAiService(places: places(n));
      await pumpSheet(tester, ai);
      await tester.tap(find.text('Family'));
      await tester.pump();
      await tester.tap(find.text('Get suggestions'));
      await tester.pump(); // loading state
      await tester.pumpAndSettle();
      expect(ai.calls, 1);
      for (var i = 1; i <= n; i++) {
        expect(find.text('Place $i'), findsOneWidget);
        expect(find.text('A good reason number $i.'), findsOneWidget);
      }
      expect(find.text('Place ${n + 1}'), findsNothing);
      expect(find.text('nature'), findsNWidgets(n));
      expect(find.text('AI-generated suggestions. Please verify details before travelling.'), findsOneWidget);
      expect(find.text('AI suggestions'), findsOneWidget);
    });
  }

  testWidgets('TC-AI-02: no trip type -> inline error, no request; days 15 -> range error, no request',
      (tester) async {
    final ai = FakeAiService(places: places(3));
    await pumpSheet(tester, ai);
    await tester.tap(find.text('Get suggestions'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a trip type first.'), findsOneWidget);
    expect(ai.calls, 0);

    final ai15 = FakeAiService(places: places(3));
    await pumpSheet(tester, ai15, days: 15);
    await tester.tap(find.text('Nature'));
    await tester.pump();
    await tester.tap(find.text('Get suggestions'));
    await tester.pumpAndSettle();
    expect(find.text('Trip length must be 1 to 14 days.'), findsOneWidget);
    expect(ai15.calls, 0);
  });

  testWidgets('TC-AI-06 A (widget): 429 -> banner, popular places, no Retry', (tester) async {
    final ai = FakeAiService(error: const AiQuotaException());
    await pumpSheet(tester, ai);
    await tester.tap(find.text('Food'));
    await tester.pump();
    await tester.tap(find.text('Get suggestions'));
    await tester.pumpAndSettle();
    expect(find.text('Daily limit reached. Showing popular places.'), findsOneWidget);
    expect(find.text('Popular A'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('TC-AI-05 (widget): offline -> banner, popular places, Retry shown', (tester) async {
    final ai = FakeAiService(error: const AiOfflineException());
    await pumpSheet(tester, ai);
    await tester.tap(find.text('Culture'));
    await tester.pump();
    await tester.tap(find.text('Get suggestions'));
    await tester.pumpAndSettle();
    expect(find.text('You are offline. Showing popular places.'), findsOneWidget);
    expect(find.text('Popular places'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('Trip details: area, days and group size can be changed and are sent with the request', (tester) async {
    final ai = FakeAiService(places: places(3));
    await pumpSheet(tester, ai);
    await tester.tap(find.byKey(const Key('ai-area')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lundu').last);
    await tester.pumpAndSettle();
    for (final k in ['ai-days-plus', 'ai-days-plus', 'ai-group-minus']) {
      await tester.tap(find.byKey(Key(k)));
      await tester.pump();
    }
    expect(find.text('5 days'), findsOneWidget);
    expect(find.text('3 people'), findsOneWidget);
    await tester.tap(find.text('Nature'));
    await tester.pump();
    await tester.tap(find.text('Get suggestions'));
    await tester.pumpAndSettle();
    expect(ai.lastRequest?.area, 'Lundu');
    expect(ai.lastRequest?.days, 5);
    expect(ai.lastRequest?.groupSize, 3);
    expect(find.text('Lundu area · 5 days · 3 people'), findsOneWidget);
  });

  testWidgets('NFR-AI-04: before consent only popular places, no trip-type chips', (tester) async {
    final ai = FakeAiService(places: places(3));
    await pumpSheet(tester, ai, consent: false);
    expect(find.text('About AI suggestions'), findsOneWidget);
    expect(find.text('Popular A'), findsOneWidget);
    expect(find.text('Get suggestions'), findsNothing);
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(find.text('Get suggestions'), findsOneWidget);
  });
}
