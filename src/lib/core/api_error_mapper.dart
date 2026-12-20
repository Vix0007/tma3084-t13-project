import 'package:supabase_flutter/supabase_flutter.dart';

/// Shared by all repositories and services (SDS 3.3 Auth step 6, CI-02).
///
/// A rejected token on an ordinary call does not fire the auth stream, so each repository passes its
/// errors here; an expired session calls [onSessionExpired] (wired to `AuthProvider.expireSession`).
class ApiErrorMapper {
  ApiErrorMapper._();

  static void Function()? onSessionExpired;

  static bool isSessionExpired(Object error) {
    if (error is FunctionException) return error.status == 401;
    if (error is PostgrestException) {
      return error.code == 'PGRST301' || error.code == 'PGRST303' ||
          error.message.toLowerCase().contains('jwt expired');
    }
    if (error is AuthException) return error.statusCode == '401';
    return false;
  }

  /// Call from a catch block; returns true when the session had expired (and the user is sent to UI-01).
  static bool check(Object error) {
    if (!isSessionExpired(error)) return false;
    onSessionExpired?.call();
    return true;
  }
}
