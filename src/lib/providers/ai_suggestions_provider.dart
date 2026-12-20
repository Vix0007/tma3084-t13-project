import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/safe_notifier.dart';
import '../models/suggestion.dart';
import '../repositories/place_repository.dart';
import '../services/ai_service.dart';

enum AiStatus { idle, loading, success, fallback }

/// UI-05 state (SDS 3.3 AiService, Table 6.2).
class AiSuggestionsProvider extends ChangeNotifier with SafeNotifier {
  AiSuggestionsProvider(this._ai, this._places, {Future<bool> Function()? loadConsent, Future<void> Function()? saveConsent})
      : _loadConsent = loadConsent ?? _prefsLoad,
        _saveConsent = saveConsent ?? _prefsSave;

  final AiService _ai;
  final PlaceRepository _places;
  final Future<bool> Function() _loadConsent;
  final Future<void> Function() _saveConsent;

  AiStatus status = AiStatus.idle;
  bool consentGiven = false;
  String? tripType;
  String? inputError;
  List<PlaceSuggestion> results = const [];
  AiException? error;
  int? lastLatencyMs;

  bool get isLoading => status == AiStatus.loading;
  bool get showRetry => status == AiStatus.fallback && (error?.canRetry ?? false);
  String? get bannerMessage => status == AiStatus.fallback ? error?.message : null;

  static const _consentKey = 'vanq_ai_consent_v1';
  static Future<bool> _prefsLoad() async => (await SharedPreferences.getInstance()).getBool(_consentKey) ?? false;
  static Future<void> _prefsSave() async => (await SharedPreferences.getInstance()).setBool(_consentKey, true);

  Future<void> init() async {
    consentGiven = await _loadConsent();
    if (!consentGiven) {
      // Until the tourist accepts, only the popular places are shown (NFR-AI-04).
      results = await _places.getPopularPlaces();
    }
    notifyListeners();
  }

  Future<void> acceptConsent() async {
    consentGiven = true;
    results = const [];
    notifyListeners();
    await _saveConsent();
  }

  void selectTripType(String type) {
    tripType = type;
    inputError = null;
    notifyListeners();
  }

  Future<void> fetch({required String area, required int days, required int groupSize}) async {
    if (isLoading) return; // a double tap sends one request
    final request = SuggestionRequest(tripType: tripType ?? '', area: area, days: days, groupSize: groupSize);
    final invalid = request.validate();
    if (invalid != null) {
      inputError = invalid; // AC2: inline error, no request
      notifyListeners();
      return;
    }
    status = AiStatus.loading;
    error = null;
    notifyListeners();
    final watch = Stopwatch()..start();
    try {
      results = await _ai.getPlaceSuggestions(request);
      status = AiStatus.success;
    } on AiException catch (e) {
      await loadFallback(e);
    } finally {
      watch.stop();
      lastLatencyMs = watch.elapsedMilliseconds;
      // Read by TC-AI-03 (STD Table 3.3a) with `adb logcat | findstr ai_latency_ms`. No personal data.
      debugPrint('ai_latency_ms=$lastLatencyMs result=${status.name}${error == null ? '' : ' error=${error.runtimeType}'}');
      notifyListeners();
    }
  }

  Future<void> loadFallback(AiException e) async {
    error = e;
    results = await _places.getPopularPlaces();
    status = AiStatus.fallback;
  }
}
