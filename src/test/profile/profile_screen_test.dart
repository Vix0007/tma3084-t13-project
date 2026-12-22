import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vanq/core/app_services.dart';
import 'package:vanq/models/app_user.dart';
import 'package:vanq/providers/auth_provider.dart';
import 'package:vanq/screens/shared/profile_screen.dart';

import '../support/fakes.dart';

void main() {
  Future<void> pumpProfile(WidgetTester tester, ProfileData data, {AppUser? signedIn}) async {
    final auth = signedIn == null ? null : AuthProvider(FakeAuthRepository(user: signedIn));
    if (auth != null) await auth.restore();
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<AppServices>.value(value: AppServices.demo()),
        if (auth != null) ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ],
      child: MaterialApp(home: Scaffold(body: ProfileScreen(data: data))),
    ));
  }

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

  test('initials', () {
    expect(initialsOf('Rahman bin Ali'), 'RB');
    expect(initialsOf('Rahman'), 'RA');
    expect(initialsOf(' '), '?');
  });
}
