/// Money in RM held as integer sen, so sums never have rounding errors (SDS 3.3 FR-30, CI-03).
class Money implements Comparable<Money> {
  const Money(this.sen);
  const Money.zero() : sen = 0;

  /// Whole ringgit, e.g. `Money.fromRm(450)`.
  factory Money.fromRm(num rm) => Money((rm * 100).round());

  /// PostgREST returns numeric(10,2) as a number or a string; both are accepted.
  factory Money.fromDb(Object? value) {
    if (value == null) return const Money.zero();
    if (value is num) return Money((value * 100).round());
    final text = value.toString().trim();
    final negative = text.startsWith('-');
    final parts = text.replaceFirst('-', '').split('.');
    final whole = int.parse(parts[0].isEmpty ? '0' : parts[0]);
    final frac = parts.length > 1 ? int.parse('${parts[1]}00'.substring(0, 2)) : 0;
    final sen = whole * 100 + frac;
    return Money(negative ? -sen : sen);
  }

  final int sen;

  Money operator +(Money other) => Money(sen + other.sen);
  Money operator -(Money other) => Money(sen - other.sen);
  Money operator *(int times) => Money(sen * times);

  /// For RPC arguments: "450.00".
  String toDb() {
    final abs = sen.abs();
    return '${sen < 0 ? '-' : ''}${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
  }

  /// "RM 1,850.00" (CI-03).
  String format() {
    final abs = sen.abs();
    final whole = (abs ~/ 100).toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
    return '${sen < 0 ? '-' : ''}RM $whole.${(abs % 100).toString().padLeft(2, '0')}';
  }

  @override
  int compareTo(Money other) => sen.compareTo(other.sen);
  @override
  bool operator ==(Object other) => other is Money && other.sen == sen;
  @override
  int get hashCode => sen.hashCode;
  @override
  String toString() => format();
}

/// A calendar month in Malaysia time (UTC+8, no daylight saving).
class YearMonth {
  const YearMonth(this.year, this.month);

  /// The current month in MYT, whatever the phone's time zone is.
  factory YearMonth.nowMyt([DateTime? now]) {
    final myt = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 8));
    return YearMonth(myt.year, myt.month);
  }

  final int year;
  final int month;

  YearMonth previous([int n = 1]) {
    final index = year * 12 + (month - 1) - n;
    return YearMonth(index ~/ 12, index % 12 + 1);
  }

  /// First day as 'YYYY-MM-01' for the SQL functions.
  String toDb() => '$year-${month.toString().padLeft(2, '0')}-01';

  static const _short = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static const _long = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
    'September', 'October', 'November', 'December'];

  /// "Nov 2026"
  String get label => '${_short[month - 1]} $year';

  /// "November 2026"
  String get longLabel => '${_long[month - 1]} $year';

  @override
  bool operator ==(Object other) => other is YearMonth && other.year == year && other.month == month;
  @override
  int get hashCode => Object.hash(year, month);
  @override
  String toString() => label;
}

/// "29 Nov" in MYT.
String shortMytDate(DateTime t) {
  final myt = t.toUtc().add(const Duration(hours: 8));
  return '${myt.day} ${YearMonth._short[myt.month - 1]}';
}
