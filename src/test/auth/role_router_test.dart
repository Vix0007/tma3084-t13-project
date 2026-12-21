// TC-AUTH-01 (STD Table 2.1): role routing, missing profile and session expiry. UI-01, CI-02.
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vanq/core/api_error_mapper.dart';
import 'package:vanq/core/role_router.dart';
import 'package:vanq/models/app_user.dart';
import 'package:vanq/providers/auth_provider.dart';
import 'package:vanq/repositories/auth_repository.dart';
import 'package:vanq/screens/admin/admin_shell.dart';
import 'package:vanq/screens/customer/customer_shell.dart';
import 'package:vanq/screens/driver/driver_shell.dart';

import '../support/fakes.dart';

void main() {
  group('TC-AUTH-01', () {
    test('(a) CUSTOMER -> CustomerShell (UI-02)', () async {
      final auth = AuthProvider(FakeAuthRepository(user: userWith(UserRole.customer)));
      final user = await auth.signIn('lee@vanq.test', 'password1');
      expect(RoleRouter.homeFor(user!.role), isA<CustomerShell>());
    });

    test('(b) DRIVER -> DriverShell (UI-07)', () async {
      final auth = AuthProvider(FakeAuthRepository(user: userWith(UserRole.driver)));
      final user = await auth.signIn('ahmad@vanq.test', 'password1');
      expect(RoleRouter.homeFor(user!.role), isA<DriverShell>());
    });

    test('(c) ADMIN -> AdminShell (UI-08)', () async {
      final auth = AuthProvider(FakeAuthRepository(user: userWith(UserRole.admin)));
      final user = await auth.signIn('admin@vanq.test', 'password1');
      expect(RoleRouter.homeFor(user!.role), isA<AdminShell>());
    });

    test('(d) no profiles row / unknown role -> signed out with a message, no home screen', () async {
      expect(UserRole.fromDb('X'), isNull);
      expect(AppUser.fromJson({'user_id': 'u1', 'role': 'X'}), isNull);
      final repo = FakeAuthRepository(failure: const AuthFailure(AuthFailureKind.profileMissing));
      final auth = AuthProvider(repo);
      final user = await auth.signIn('new@vanq.test', 'password1');
      expect(user, isNull);
      expect(repo.signOutCalls, 1);
      expect(auth.errorMessage, 'Your account is not set up yet. Please contact Van Sewa Samariang.');
    });

    test('(e) FunctionException 401 through ApiErrorMapper -> session expired', () async {
      final repo = FakeAuthRepository(user: userWith(UserRole.customer));
      final auth = AuthProvider(repo);
      await auth.signIn('lee@vanq.test', 'password1');
      ApiErrorMapper.onSessionExpired = auth.expireSession;
      final expired = ApiErrorMapper.check(const FunctionException(status: 401));
      expect(expired, isTrue);
      expect(auth.sessionExpired, isTrue);
      expect(auth.user, isNull);
      expect(auth.errorMessage, 'Your session has expired. Please log in again.');
    });

    test('PostgREST JWT errors also count as expiry; others do not', () {
      expect(ApiErrorMapper.isSessionExpired(const PostgrestException(message: 'JWT expired', code: 'PGRST301')), isTrue);
      expect(ApiErrorMapper.isSessionExpired(const PostgrestException(message: 'x', code: 'PGRST303')), isTrue);
      expect(ApiErrorMapper.isSessionExpired(const PostgrestException(message: 'clash', code: '23P01')), isFalse);
      expect(ApiErrorMapper.isSessionExpired(const FunctionException(status: 429)), isFalse);
    });

    test('normal logout does not show "session expired", even offline', () async {
      ApiErrorMapper.onSessionExpired = null;
      final repo = FakeAuthRepository(user: userWith(UserRole.admin), signOutThrows: true);
      final auth = AuthProvider(repo);
      await auth.signIn('admin@vanq.test', 'password1');
      await auth.signOut(); // must not throw
      await Future<void>.delayed(Duration.zero);
      expect(auth.user, isNull);
      expect(auth.sessionExpired, isFalse);
      expect(auth.errorMessage, isNull);
    });

    test('an unrequested sign-out (refresh failed) is handled as session expiry', () async {
      final repo = FakeAuthRepository(user: userWith(UserRole.driver));
      final auth = AuthProvider(repo);
      await auth.signIn('ahmad@vanq.test', 'password1');
      var routed = 0;
      ApiErrorMapper.onSessionExpired = () {
        routed++;
        auth.expireSession();
      };
      repo.changes.add(AuthChange.signedOut);
      await Future<void>.delayed(Duration.zero);
      expect(routed, 1);
      expect(auth.sessionExpired, isTrue);
      ApiErrorMapper.onSessionExpired = null;
    });

    test('start-up offline with a saved session goes to login instead of hanging', () async {
      final auth = AuthProvider(FakeAuthRepository(user: userWith(UserRole.customer), currentUserThrows: true));
      expect(await auth.restore(), isFalse);
    });

    test('invalid email is caught on the device without a request', () async {
      final repo = FakeAuthRepository(user: userWith(UserRole.customer));
      final auth = AuthProvider(repo);
      expect(await auth.signIn('not-an-email', 'x'), isNull);
      expect(auth.errorMessage, 'Please enter a valid email address.');
    });
  });
}
