/// Dates for the reservation screens, always in Malaysia time (CI-03: stored in UTC, shown in MYT), the same as
/// `mytDateTime` in models/trip.dart, so the phone's own time zone never changes what a customer sees.
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// The same moment as wall-clock time in Malaysia (UTC+8). Read only its fields; it is not a real UTC time.
DateTime toMyt(DateTime t) => t.toUtc().add(const Duration(hours: 8));

/// A date and time picked in Malaysia time, as the real (UTC) moment. Day and hour overflow roll over.
DateTime fromMyt(int year, int month, int day, [int hour = 0, int minute = 0]) =>
    DateTime.utc(year, month, day, hour, minute).subtract(const Duration(hours: 8));

/// "10 Dec, 9:00 AM"
String fmtDayTime(DateTime t) {
  final l = toMyt(t);
  final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
  final m = l.minute.toString().padLeft(2, '0');
  return '${l.day} ${_months[l.month - 1]}, $h:$m ${l.hour < 12 ? 'AM' : 'PM'}';
}

/// "10 Dec, 9:00 AM → 12 Dec, 6:00 PM"
String fmtPeriod(DateTime start, DateTime end) => '${fmtDayTime(start)} → ${fmtDayTime(end)}';

/// "10–12 Dec 2026", "10 Dec 2026" or "30 Dec – 2 Jan 2027"
String fmtDayRange(DateTime start, DateTime end) {
  final a = toMyt(start);
  final b = toMyt(end);
  if (a.year == b.year && a.month == b.month) {
    return a.day == b.day ? '${a.day} ${_months[a.month - 1]} ${a.year}' : '${a.day}–${b.day} ${_months[b.month - 1]} ${b.year}';
  }
  return '${a.day} ${_months[a.month - 1]} – ${b.day} ${_months[b.month - 1]} ${b.year}';
}

/// "1.2 MB" or "340 KB"
String fmtFileSize(int bytes) =>
    bytes >= 1024 * 1024 ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB' : '${(bytes / 1024).ceil()} KB';
