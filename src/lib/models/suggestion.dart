/// FR-AI-01: the only data that leaves the phone for the AI feature (NFR-AI-04).
class SuggestionRequest {
  const SuggestionRequest({required this.tripType, required this.area, required this.days, required this.groupSize});

  final String tripType;
  final String area;
  final int days;
  final int groupSize;

  static const tripTypes = ['Nature', 'Family', 'Culture', 'Adventure', 'Food'];

  /// Device-side check before any request (AC2). Returns an error message or null.
  String? validate() {
    if (!tripTypes.contains(tripType)) return 'Choose a trip type first.';
    if (days < 1 || days > 14) return 'Trip length must be 1 to 14 days.';
    if (groupSize < 1 || groupSize > 18) return 'Group size must be 1 to 18 people.';
    return null;
  }

  Map<String, dynamic> toJson() => {'tripType': tripType, 'area': area, 'days': days, 'groupSize': groupSize};
}

class PlaceSuggestion {
  const PlaceSuggestion({required this.name, required this.category, required this.reason});

  final String name;
  final String category;
  final String reason;

  factory PlaceSuggestion.fromJson(Map<String, dynamic> j) => PlaceSuggestion(
        name: (j['name'] as String? ?? '').trim(),
        category: (j['category'] as String? ?? '').trim(),
        reason: (j['reason'] as String? ?? '').trim(),
      );

  Map<String, dynamic> toJson() => {'name': name, 'category': category, 'reason': reason};
}
