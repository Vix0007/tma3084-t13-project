// TC-NF-01 (STD Table 2.3, NFR-PERF): each screen is usable within 2 s. 5 runs per screen on a real phone.
//
// Against Supabase (the real measurement for the STD):
//   cd src && flutter test integration_test/screen_load_test.dart -d <device id> \
//     --dart-define-from-file=env/dev.json \
//     --dart-define=TEST_EMAIL=<a test customer> --dart-define=TEST_PASSWORD=<its password>
// Without the dart-defines it runs in demo mode (no network), which only checks the test itself works.
//
// "Load time" = from the tap (or opening the screen) until its data is on screen and no loader is left.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vanq/core/app_config.dart';
import 'package:vanq/core/app_services.dart';
import 'package:vanq/core/secure_local_storage.dart';
import 'package:vanq/main.dart';
import 'package:vanq/screens/admin/admin_shell.dart';
import 'package:vanq/screens/customer/customer_shell.dart';

const runs = 5;
const limitMs = 2000;
const email = String.fromEnvironment('TEST_EMAIL');
const password = String.fromEnvironment('TEST_PASSWORD');

/// Pumps frames until [done] is true and returns the real time it took.
Future<int> timeUntil(WidgetTester tester, bool Function() done) async {
  final sw = Stopwatch()..start();
  while (!done()) {
    if (sw.elapsed > const Duration(seconds: 20)) throw TestFailure('Screen did not finish loading in 20 s');
    await tester.pump(const Duration(milliseconds: 10));
  }
  return sw.elapsedMilliseconds;
}

bool shown(Finder f) => f.evaluate().isNotEmpty;

Future<void> open(WidgetTester tester, Widget screen) async {
  navigatorKey.currentState!.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => screen), (_) => false);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('TC-NF-01: UI-02, UI-03, UI-04, UI-06, UI-08 load within 2 s (5 runs each)', (tester) async {
    final real = AppConfig.isConfigured && email.isNotEmpty;
    if (real) {
      await Supabase.initialize(
        url: AppConfig.supabaseUrl,
        publishableKey: AppConfig.supabaseAnonKey,
        authOptions: FlutterAuthClientOptions(localStorage: SecureLocalStorage()),
      );
      AppServices.instance = AppServices.supabase(Supabase.instance.client);
    }
    await tester.pumpWidget(VanqApp(services: real ? AppServices.instance : AppServices.demo()));
    await tester.pumpAndSettle();

    // Sign in once (real) or use the demo Customer button.
    if (real) {
      await tester.enterText(find.byType(TextField).at(0), email);
      await tester.enterText(find.byType(TextField).at(1), password);
      await tester.tap(find.text('Sign In'));
    } else {
      await tester.tap(find.text('Customer'));
    }
    await timeUntil(tester, () => shown(find.text('Where to next?')));

    final results = <String, List<int>>{for (final s in ['UI-02', 'UI-03', 'UI-04', 'UI-06', 'UI-08']) s: []};
    for (var i = 0; i < runs; i++) {
      // UI-02: open Home fresh; done when the search has returned.
      await open(tester, const CustomerShell());
      results['UI-02']!.add(await timeUntil(tester,
          () => shown(find.textContaining('vans free')) && !shown(find.text('Checking…'))));

      // UI-03: tap the first free van; done when destinations and driver capacity are loaded.
      final freeVan = find.text('Available').first;
      await tester.ensureVisible(freeVan);
      await tester.pumpAndSettle();
      await tester.tap(freeVan);
      results['UI-03']!.add(await timeUntil(tester,
          () => shown(find.text('Book your van')) && !shown(find.byKey(const Key('formLoading')))));
      await tester.pumpAndSettle();

      // UI-04: Continue (licence ticked); done when the upload tiles are on screen.
      await tester.ensureVisible(find.text('I hold a valid driving licence'));
      await tester.tap(find.text('I hold a valid driving licence'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      results['UI-04']!.add(await timeUntil(tester, () => shown(find.byKey(const Key('upload_rental_form')))));
      await tester.pumpAndSettle();

      // UI-06: open My bookings fresh (new Realtime subscription); done when the loader is gone.
      await open(tester, const CustomerShell(initialTab: 1));
      await tester.pump();
      results['UI-06']!.add(await timeUntil(tester,
          () => shown(find.text('My bookings')) && !shown(find.byKey(const Key('bookingsLoading')))));
      await tester.pumpAndSettle();

      // UI-08: Admin dashboard. It still shows the prototype's sample figures, so this is render time only.
      await open(tester, const AdminShell());
      results['UI-08']!.add(await timeUntil(tester, () => shown(find.text('Dashboard'))));
      await tester.pumpAndSettle();
    }

    debugPrint('TC-NF-01 (${real ? 'Supabase' : 'demo mode'}) load times in ms, limit $limitMs:');
    results.forEach((screen, ms) {
      final sorted = [...ms]..sort();
      debugPrint('  $screen  runs ${ms.join(', ')}  median ${sorted[sorted.length ~/ 2]}  max ${sorted.last}');
    });
    for (final e in results.entries) {
      expect(e.value.every((ms) => ms < limitMs), isTrue, reason: '${e.key} took ${e.value} ms');
    }
  });
}
