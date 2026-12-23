/// Instant checks on the phone (SDS 3.3.1 `BookingRules`). The database checks the same rules again and is
/// the authority; these only decide whether a request is worth sending (FR-01 AC4: no request on bad input).
class BookingRules {
  BookingRules._();

  static const maxDays = 14;
  static const maxGroup = 18;
  static const maxFileBytes = 5 * 1024 * 1024;

  static const fileMessage = 'Please upload a JPG, PNG or PDF file under 5 MB.';

  /// BR-04: return after pickup, pickup at least 24 h ahead, 1 to 14 days.
  static String? validatePeriod(DateTime start, DateTime end, {DateTime? now}) {
    final n = now ?? DateTime.now();
    if (!end.isAfter(start)) return 'Return must be after pickup.';
    if (start.isBefore(n.add(const Duration(hours: 24)))) return 'Pickup must be at least 24 hours from now.';
    if (end.difference(start) > const Duration(days: maxDays)) return 'A booking can last 1 to 14 days.';
    return null;
  }

  /// BR-05: at least 1 person and no more than the seats (18 is the largest van).
  static String? validateGroupSize(int? n, {int seats = maxGroup}) {
    if (n == null || n < 1) return 'Enter a group size of at least 1.';
    if (n > seats) return seats == maxGroup ? 'Our vans seat up to 18 people.' : 'This van seats up to $seats people.';
    return null;
  }

  /// BR-09: JPG, PNG or PDF, at most 5 MB. Checked on the original file, before any compression.
  static String? validateFile(List<int> bytes) {
    if (bytes.isEmpty || bytes.length > maxFileBytes || mimeOf(bytes) == null) return fileMessage;
    return null;
  }

  /// The type comes from the first bytes, so a .docx renamed to .jpg is still refused.
  static String? mimeOf(List<int> b) {
    if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'image/jpeg';
    if (b.length >= 4 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return 'image/png';
    if (b.length >= 4 && b[0] == 0x25 && b[1] == 0x50 && b[2] == 0x44 && b[3] == 0x46) return 'application/pdf';
    return null;
  }

  static String extensionFor(String mime) => switch (mime) {
        'image/png' => 'png',
        'application/pdf' => 'pdf',
        _ => 'jpg',
      };
}
