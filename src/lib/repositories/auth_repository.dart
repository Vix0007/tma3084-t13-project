import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/app_user.dart';

enum AuthFailureKind {
  invalidCredentials,
  emailInUse,
  emailNotConfirmed,
  network,
  timeout,
  profileMissing,
  sessionExpired,
  unknown
}

class AuthFailure implements Exception {
  const AuthFailure(this.kind);
  final AuthFailureKind kind;

  String get message => switch (kind) {
        AuthFailureKind.invalidCredentials => 'Incorrect email or password.',
        AuthFailureKind.emailInUse => 'An account with this email already exists. Please sign in.',
        AuthFailureKind.emailNotConfirmed => 'Account created. Please confirm your email, then log in.',
        AuthFailureKind.network => 'No internet connection. Please try again.',
        AuthFailureKind.timeout => 'The server is taking too long. Please try again.',
        AuthFailureKind.profileMissing => 'Your account is not set up yet. Please contact Van Sewa Samariang.',
        AuthFailureKind.sessionExpired => 'Your session has expired. Please log in again.',
        AuthFailureKind.unknown => 'Something went wrong. Please try again.',
      };

  @override
  String toString() => 'AuthFailure($kind)';
}

enum AuthChange { signedIn, tokenRefreshed, signedOut }

/// SDS Table 3.3: IAuthRepository.
abstract class IAuthRepository {
  Future<AppUser> signIn(String email, String password);
  Future<AppUser> registerCustomer({
    required String fullName,
    required String email,
    required String phone,
    required String password,
  });
  Future<void> signOut();
  Future<AppUser?> currentUser();
  Stream<AuthChange> authChanges();
  Future<void> saveFcmToken(String token);
}

class SupabaseAuthRepository implements IAuthRepository {
  SupabaseAuthRepository(this._client);

  final SupabaseClient _client;
  static const _timeout = Duration(seconds: 15); // CI-06

  @override
  Future<AppUser> signIn(String email, String password) async {
    try {
      final res = await _client.auth
          .signInWithPassword(email: email.trim(), password: password)
          .timeout(_timeout);
      return await _loadProfile(res.user!.id);
    } on TimeoutException {
      throw const AuthFailure(AuthFailureKind.timeout);
    } on AuthException catch (e) {
      throw _map(e);
    } on AuthFailure {
      rethrow;
    } catch (_) {
      throw const AuthFailure(AuthFailureKind.network);
    }
  }

  @override
  Future<AppUser> registerCustomer({
    required String fullName,
    required String email,
    required String phone,
    required String password,
  }) async {
    try {
      // The role is set to CUSTOMER by the database trigger handle_new_user, never by the app.
      final res = await _client.auth.signUp(
        email: email.trim(),
        password: password,
        data: {'full_name': fullName.trim(), 'phone': phone.trim()},
      ).timeout(_timeout);
      final user = res.user;
      if (user == null) throw const AuthFailure(AuthFailureKind.unknown);
      // "Confirm email" switched on in the project: no session yet, so the profile cannot be read.
      if (res.session == null) throw const AuthFailure(AuthFailureKind.emailNotConfirmed);
      return await _loadProfile(user.id);
    } on TimeoutException {
      throw const AuthFailure(AuthFailureKind.timeout);
    } on AuthException catch (e) {
      throw _map(e);
    } on AuthFailure {
      rethrow;
    } catch (_) {
      throw const AuthFailure(AuthFailureKind.network);
    }
  }

  @override
  Future<void> signOut() async {
    final id = _client.auth.currentUser?.id;
    if (id != null) {
      try {
        await _client.from('profiles').update({'fcm_token': null}).eq('user_id', id);
      } catch (_) {
        // Signing out must still work offline.
      }
    }
    try {
      await _client.auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // The local session is already removed before the network call.
    }
  }

  @override
  Future<AppUser?> currentUser() async {
    final user = _client.auth.currentUser;
    if (user == null) return null;
    try {
      return await _loadProfile(user.id);
    } catch (_) {
      return null; // missing profile, offline, timeout or server error: show the login screen
    }
  }

  @override
  Stream<AuthChange> authChanges() => _client.auth.onAuthStateChange.map((s) => switch (s.event) {
        AuthChangeEvent.signedOut => AuthChange.signedOut,
        AuthChangeEvent.tokenRefreshed => AuthChange.tokenRefreshed,
        _ => AuthChange.signedIn,
      });

  @override
  Future<void> saveFcmToken(String token) async {
    final id = _client.auth.currentUser?.id;
    if (id == null) return;
    await _client.from('profiles').update({'fcm_token': token}).eq('user_id', id);
  }

  /// The role is read from profiles (RLS: own row only), never from user metadata.
  Future<AppUser> _loadProfile(String userId) async {
    final row = await _client
        .from('profiles')
        .select('user_id, full_name, email, phone, role')
        .eq('user_id', userId)
        .maybeSingle()
        .timeout(_timeout);
    final user = row == null ? null : AppUser.fromJson(row);
    if (user == null) throw const AuthFailure(AuthFailureKind.profileMissing);
    return user;
  }

  AuthFailure _map(AuthException e) {
    final code = e.code ?? '';
    if (code == 'user_already_exists' || code == 'email_exists') {
      return const AuthFailure(AuthFailureKind.emailInUse);
    }
    if (code == 'invalid_credentials' || e.statusCode == '400') {
      return const AuthFailure(AuthFailureKind.invalidCredentials);
    }
    if (e is AuthRetryableFetchException) return const AuthFailure(AuthFailureKind.network);
    return const AuthFailure(AuthFailureKind.unknown);
  }
}
