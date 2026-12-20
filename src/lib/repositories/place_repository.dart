import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/suggestion.dart';

/// Popular places = the AI fallback (FR-AI-01 AC5). A device copy is kept so it shows even offline.
abstract class PlaceRepository {
  Future<List<PlaceSuggestion>> getPopularPlaces();
}

/// Built into the app: used before the first successful download and in demo mode.
const builtInPopularPlaces = <PlaceSuggestion>[
  PlaceSuggestion(name: 'Bako National Park', category: 'Nature', reason: 'Jungle trails, beaches and proboscis monkeys.'),
  PlaceSuggestion(name: 'Semenggoh Nature Reserve', category: 'Nature', reason: 'See orangutans at the feeding times.'),
  PlaceSuggestion(name: 'Sarawak Cultural Village', category: 'Culture', reason: 'Traditional houses of Sarawak in one visit.'),
  PlaceSuggestion(name: 'Kuching Waterfront', category: 'Food', reason: 'Riverside walk with local food stalls.'),
];

class SupabasePlaceRepository implements PlaceRepository {
  SupabasePlaceRepository(this._client);

  final SupabaseClient _client;
  static const _prefsKey = 'vanq_popular_places_v1';

  @override
  Future<List<PlaceSuggestion>> getPopularPlaces() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final rows = await _client
          .from('destinations')
          .select('name, category, description')
          .eq('is_popular', true)
          .order('name')
          .timeout(const Duration(seconds: 3));
      final places = [
        for (final r in rows as List)
          PlaceSuggestion(
            name: r['name'] as String,
            category: _title(r['category'] as String? ?? ''),
            reason: (r['description'] as String?) ?? '',
          ),
      ];
      if (places.isNotEmpty) {
        await prefs.setString(_prefsKey, jsonEncode([for (final p in places) p.toJson()]));
        return places;
      }
    } catch (_) {
      // Offline or slow: fall through to the device copy.
    }
    final saved = prefs.getString(_prefsKey);
    if (saved != null) {
      return [for (final j in jsonDecode(saved) as List) PlaceSuggestion.fromJson(j as Map<String, dynamic>)];
    }
    return builtInPopularPlaces;
  }

  static String _title(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
