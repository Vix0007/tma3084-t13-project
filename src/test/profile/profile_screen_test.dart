import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vanq/core/app_services.dart';
import 'package:vanq/models/app_user.dart';
import 'package:vanq/providers/admin_bookings_provider.dart';
import 'package:vanq/providers/auth_provider.dart';
import 'package:vanq/repositories/admin_booking_repository.dart';
import 'package:vanq/repositories/demo_repositories.dart';
import 'package:vanq/screens/admin/admin_dashboard_screen.dart';
import 'package:vanq/screens/customer/home_screen.dart';
import 'package:vanq/screens/driver/trip_schedule_screen.dart';
import 'package:vanq/screens/shared/profile_screen.dart';

import '../support/fakes.dart';

void main() {
  Future<void> pumpScreen(WidgetTester tester, Widget screen, {AppUser? signedIn}) async {
    final auth = signedIn == null ? null : AuthProvider(FakeAuthRepository(user: signedIn));
    if (auth != null) await auth.restore();
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<AppServices>.value(value: AppServices.demo()),
        if (auth != null) ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ],
      child: MaterialApp(home: Scaffold(body: screen)),
    ));
  }

  Future<void> pumpProfile(WidgetTester tester, ProfileData data, {AppUser? signedIn}) =>
      pumpScreen(tester, ProfileScreen(data: data), signedIn: signedIn);

  testWidgets('a signed-in driver sees their own name, not the sample driver', (tester) async {
    const rahman = AppUser(
        id: 'u2', fullName: 'Rahman', email: 'driver.rahman@example.com', phone: '+60123456789', role: UserRole.driver);
    await pumpProfile(tester, driverProfile, signedIn: rahman);

    expect(find.text('Rahman'), findsOneWidget);
    expect(find.text('driver.rahman@example.com · +60123456789'), findsOneWidget);
    expect(find.text('RA'), findsOneWidget);
    expect(find.text('Driver'), findsOneWidget);
    expect(find.text('Ahmad bin Hassan'), findsNothing);
  });

  testWidgets('a signed-in tourist with no name or phone sees their email', (tester) async {
    const tourist = AppUser(id: 'u3', fullName: '', email: 'tourist4@example.com', role: UserRole.customer);
    await pumpProfile(tester, customerProfile, signedIn: tourist);

    expect(find.text('tourist4@example.com'), findsNWidgets(2)); // name falls back to email, contact is the email
    expect(find.text('Muhammad Izzat'), findsNothing);
  });

  testWidgets('demo mode (no sign-in) keeps the design sample', (tester) async {
    await pumpProfile(tester, driverProfile);
    expect(find.text('Ahmad bin Hassan'), findsOneWidget);
  });

  testWidgets('greetings and the admin avatar use the signed-in user', (tester) async {
    AppUser named(String name, UserRole role) => AppUser(id: name, fullName: name, email: 'x@example.com', role: role);

    await pumpScreen(tester, const TripScheduleScreen(), signedIn: named('Rahman', UserRole.driver));
    expect(find.text('Hi, Rahman'), findsOneWidget);
    expect(find.text('Hi, Ahmad'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await pumpScreen(tester, const HomeScreen(), signedIn: named('Lee Wei Ming', UserRole.customer));
    expect(find.textContaining(', Lee Wei Ming'), findsOneWidget);
    expect(find.textContaining(', Izzat'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    // The dashboard reads the shared AdminBookingsProvider that AdminShell provides.
    await pumpScreen(
      tester,
      ChangeNotifierProvider(
        create: (_) => AdminBookingsProvider(DemoAdminBookingRepository(), DemoFinanceRepository())..load(),
        child: const AdminDashboardScreen(),
      ),
      signedIn: named('Test Admin', UserRole.admin),
    );
    expect(find.text('TA'), findsOneWidget);
    expect(find.text('SB'), findsNothing);
  });

  test('initials', () {
    expect(initialsOf('Rahman bin Ali'), 'RB');
    expect(initialsOf('Rahman'), 'RA');
    expect(initialsOf(' '), '?');
  });
}
