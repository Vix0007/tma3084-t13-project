// TC-AI-05 (a)-(h) and TC-AI-06 A (STD Table 2.2): every failure becomes a typed AiException,
// and the provider then shows the popular places with the right banner.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vanq/models/suggestion.dart';
import 'package:vanq/providers/ai_suggestions_provider.dart';
import 'package:vanq/services/ai_service.dart';

import '../support/fakes.dart';

const req = SuggestionRequest(tripType: 'Family', area: 'Kuching', days: 3, groupSize: 4);

SupabaseAiService service(InvokeFn invoke, {bool online = true}) =>
    SupabaseAiService(invoke: invoke, isOnline: () async => online);

Map<String, dynamic> body(int n) => {'places': [for (final p in places(n)) p.toJson()]};

void main() {
  final cases = <String, (SupabaseAiService, Matcher)>{
    '(a) offline': (service((_, __) async => body(3), online: false), isA<AiOfflineException>()),
    '(c) HTTP 504': (service((_, __) async => throw const FunctionException(status: 504)), isA<AiTimeoutException>()),
    '(d) HTTP 502': (service((_, __) async => throw const FunctionException(status: 502)), isA<AiUnavailableException>()),
    '(e) HTTP 400': (service((_, __) async => throw const FunctionException(status: 400)), isA<AiBadResponseException>()),
    '(f) 200 with 2 places': (service((_, __) async => body(2)), isA<AiBadResponseException>()),
    '(g) 200 with a place missing reason': (
      service((_, __) async => {
            'places': [
              ...body(2)['places'] as List,
              {'name': 'No reason', 'category': 'x'}
            ]
          }),
      isA<AiBadResponseException>()
    ),
    '(h) 200 with non-JSON body': (service((_, __) async => '<html>oops</html>'), isA<AiBadResponseException>()),
    'TC-AI-06 A: HTTP 429': (service((_, __) async => throw const FunctionException(status: 429)), isA<AiQuotaException>()),
    'HTTP 401': (service((_, __) async => throw const FunctionException(status: 401)), isA<AiAuthException>()),
    'HTTP 422 (unusable AI reply)': (
      service((_, __) async => throw const FunctionException(status: 422)),
      isA<AiBadResponseException>()
    ),
  };

  group('TC-AI-05 service mapping', () {
    cases.forEach((name, c) {
      test(name, () async {
        await expectLater(c.$1.getPlaceSuggestions(req), throwsA(c.$2));
      });
    });

    test('(b) invoke never completes -> AiTimeoutException after 8 s', () {
      fakeAsync((clock) {
        Object? error;
        service((_, __) => Completer<dynamic>().future).getPlaceSuggestions(req).catchError((Object e) {
          error = e;
          return <PlaceSuggestion>[];
        });
        clock.elapse(const Duration(seconds: 7));
        expect(error, isNull);
        clock.elapse(const Duration(seconds: 1));
        expect(error, isA<AiTimeoutException>());
      });
    });

    test('3 to 5 valid places are returned; only the four fields are sent', () async {
      Map<String, dynamic>? sent;
      final s = service((name, b) async {
        sent = b;
        return body(5);
      });
      expect((await s.getPlaceSuggestions(req)).length, 5);
      expect(sent!.keys.toSet(), {'tripType', 'area', 'days', 'groupSize'});
    });
  });

  group('TC-AI-05 / TC-AI-06 provider fallback', () {
    final errors = <AiException, (String, bool)>{
      const AiOfflineException(): ('You are offline. Showing popular places.', true),
      const AiTimeoutException(): ('AI is taking too long. Showing popular places.', true),
      const AiUnavailableException(): ('AI is temporarily unavailable. Showing popular places.', true),
      const AiBadResponseException(): ('We could not get suggestions. Showing popular places.', true),
      const AiQuotaException(): ('Daily limit reached. Showing popular places.', false),
    };
    errors.forEach((error, expected) {
      test('${error.runtimeType} -> popular places, banner, Retry ${expected.$2 ? 'shown' : 'hidden'}', () async {
        final p = AiSuggestionsProvider(FakeAiService(error: error), FakePlaceRepository(),
            loadConsent: () async => true, saveConsent: () async {});
        await p.init();
        p.selectTripType('Family');
        await p.fetch(area: 'Kuching', days: 3, groupSize: 4);
        expect(p.status, AiStatus.fallback);
        expect(p.results.map((r) => r.name), ['Popular A', 'Popular B']);
        expect(p.bannerMessage, expected.$1);
        expect(p.showRetry, expected.$2);
      });
    });
  });
}
