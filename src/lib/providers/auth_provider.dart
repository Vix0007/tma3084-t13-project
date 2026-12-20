import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/api_error_mapper.dart';
import '../models/app_user.dart';
import '../repositories/auth_repository.dart';

/// UI-01 state (SDS 3.3 Auth). Screens watch this; only the repository touches the network.
class AuthProvider extends ChangeNotifier {
  AuthProvider(this._repo) {
    _sub = _repo.authChanges().listen((change) {
      // A sign-out we did not ask for (refresh token rejected): same path as a 401, so the app goes to UI-01.
      if (change == AuthChange.signedOut && user != null && !_signingOut) {
        (ApiErrorMapper.onSessionExpired ?? expireSession)();
      }
    });
  }

  final IAuthRepository _repo;
  StreamSubscription<AuthChange>? _sub;

  AppUser? user;
  bool isLoading = false;
  String? errorMessage;
  bool sessionExpired = false;
  bool _signingOut = false;

  static final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  /// Step 1: checks on the device, no request when invalid.
  String? validate(String email, String password) {
    if (!_email.hasMatch(email.trim())) return 'Please enter a valid email address.';
    if (password.isEmpty) return 'Please enter your password.';
    return null;
  }

  Future<bool> restore() async {
    try {
      user = await _repo.currentUser();
    } catch (_) {
      user = null; // offline or server error at start-up: go to the login screen instead of spinning
    }
    notifyListeners();
    return user != null;
  }

  Future<AppUser?> signIn(String email, String password) async {
    final invalid = validate(email, password);
    if (invalid != null) {
      errorMessage = invalid;
      notifyListeners();
      return null;
    }
    isLoading = true;
    errorMessage = null;
    sessionExpired = false;
    notifyListeners();
    try {
      user = await _repo.signIn(email, password);
      return user;
    } on AuthFailure catch (f) {
      if (f.kind == AuthFailureKind.profileMissing) await _repo.signOut();
      user = null;
      errorMessage = f.message;
      return null;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<AppUser?> register({
    required String fullName,
    required String email,
    required String phone,
    required String password,
  }) async {
    if (fullName.trim().length < 2) return _fail('Please enter your full name.');
    if (!_email.hasMatch(email.trim())) return _fail('Please enter a valid email address.');
    if (!RegExp(r'^\+?60\d{8,10}$').hasMatch(phone.replaceAll(RegExp(r'[\s-]'), ''))) {
      return _fail('Please enter a Malaysian phone number, e.g. +60123456789.');
    }
    if (password.length < 8) return _fail('Password must be at least 8 characters.');
    isLoading = true;
    errorMessage = null;
    notifyListeners();
    try {
      user = await _repo.registerCustomer(
          fullName: fullName, email: email, phone: phone.replaceAll(RegExp(r'[\s-]'), ''), password: password);
      return user;
    } on AuthFailure catch (f) {
      errorMessage = f.message;
      return null;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  AppUser? _fail(String message) {
    errorMessage = message;
    notifyListeners();
    return null;
  }

  /// Clears the user first, so the auth listener does not treat our own sign-out as an expiry,
  /// and never throws: the local session is gone even when the network call fails.
  Future<void> signOut() async {
    _signingOut = true;
    user = null;
    sessionExpired = false;
    errorMessage = null;
    notifyListeners();
    try {
      await _repo.signOut();
    } catch (_) {
      // Offline: the server session ends on its own; nothing else to do here.
    } finally {
      _signingOut = false;
    }
  }

  /// Called by ApiErrorMapper on a 401 / JWT error, or when token refresh fails (CI-02).
  void expireSession() {
    if (sessionExpired && user == null) return;
    sessionExpired = true;
    user = null;
    errorMessage = const AuthFailure(AuthFailureKind.sessionExpired).message;
    notifyListeners();
    unawaited(_repo.signOut().catchError((_) {}));
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
