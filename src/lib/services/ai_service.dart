import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/api_error_mapper.dart';
import '../models/suggestion.dart';

/// Typed failures; each one makes the sheet show the popular places (SDS Table 6.4).
sealed class AiException implements Exception {
  const AiException();
  String get message;
  bool get canRetry => true;
}

class AiOfflineException extends AiException {
  const AiOfflineException();
  @override
  String get message => 'You are offline. Showing popular places.';
}

class AiTimeoutException extends AiException {
  const AiTimeoutException();
  @override
  String get message => 'AI is taking too long. Showing popular places.';
}

class AiQuotaException extends AiException {
  const AiQuotaException();
  @override
  String get message => 'Daily limit reached. Showing popular places.';
  @override
  bool get canRetry => false;
}

class AiUnavailableException extends AiException {
  const AiUnavailableException();
  @override
  String get message => 'AI is temporarily unavailable. Showing popular places.';
}

class AiBadResponseException extends AiException {
  const AiBadResponseException();
  @override
  String get message => 'We could not get suggestions. Showing popular places.';
}

class AiAuthException extends AiException {
  const AiAuthException();
  @override
  String get message => 'Your session has expired. Please log in again.';
  @override
  bool get canRetry => false;
}

/// SDS Table 3.3: AiService.
abstract class AiService {
  Future<List<PlaceSuggestion>> getPlaceSuggestions(SuggestionRequest r);
}

/// Calls an Edge Function and returns the decoded JSON body. Throws FunctionException on non-2xx,
/// exactly like `client.functions.invoke`.
typedef InvokeFn = Future<dynamic> Function(String functionName, Map<String, dynamic> body);
typedef ConnectivityCheck = Future<bool> Function();

Future<bool> defaultIsOnline() async {
  final results = await Connectivity().checkConnectivity();
  return results.any((r) => r != ConnectivityResult.none);
}

class SupabaseAiService implements AiService {
  SupabaseAiService({required InvokeFn invoke, ConnectivityCheck? isOnline, this.timeout = const Duration(seconds: 8)})
      : _invoke = invoke,
        _isOnline = isOnline ?? defaultIsOnline;

  /// Production wiring: supabase_flutter adds the user's access token.
  factory SupabaseAiService.fromClient(SupabaseClient client) => SupabaseAiService(
        invoke: (name, body) async => (await client.functions.invoke(name, body: body)).data,
      );

  final InvokeFn _invoke;
  final ConnectivityCheck _isOnline;
  final Duration timeout;

  @override
  Future<List<PlaceSuggestion>> getPlaceSuggestions(SuggestionRequest r) async {
    if (!await _isOnline()) throw const AiOfflineException();
    dynamic data;
    try {
      // .timeout stops waiting but does not cancel the request; a late reply is ignored.
      data = await _invoke('ai-proxy', r.toJson()).timeout(timeout);
    } on TimeoutException {
      throw const AiTimeoutException();
    } on FunctionException catch (e) {
      throw mapStatus(e.status);
    } on AiException {
      rethrow;
    } catch (_) {
      throw const AiUnavailableException();
    }
    return parse(data);
  }

  /// HTTP status from ai-proxy -> exception (SDS 3.3 AiService step 5).
  static AiException mapStatus(int status) {
    switch (status) {
      case 429:
        return const AiQuotaException();
      case 504:
        return const AiTimeoutException();
      case 502:
        return const AiUnavailableException();
      case 401:
        ApiErrorMapper.check(const FunctionException(status: 401));
        return const AiAuthException();
      default:
        return const AiBadResponseException();
    }
  }

  /// The reply must have 3-5 places, each with a name and a reason.
  static List<PlaceSuggestion> parse(dynamic data) {
    final list = data is Map ? data['places'] : null;
    if (list is! List) throw const AiBadResponseException();
    final places = [
      for (final p in list)
        if (p is Map<String, dynamic>) PlaceSuggestion.fromJson(p),
    ].where((p) => p.name.isNotEmpty && p.reason.isNotEmpty).toList();
    if (places.length < 3 || places.length > 5) throw const AiBadResponseException();
    return places;
  }
}
