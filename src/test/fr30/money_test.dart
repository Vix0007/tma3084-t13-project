// TC-30-01 (Dart part, CI-03): exact money in sen and RM formatting; MYT month helper.
import 'package:flutter_test/flutter_test.dart';
import 'package:vanq/core/money.dart';
import 'package:vanq/models/finance.dart';

void main() {
  test('Money.fromRm(450).format() == "RM 450.00"', () {
    expect(Money.fromRm(450).format(), 'RM 450.00');
  });

  test('salary maths is exact: 4 trips x RM150 = RM 600.00', () {
    expect((Money.fromRm(150) * 4).format(), 'RM 600.00');
  });

  test('no floating-point drift: 0.10 + 0.20 == 0.30', () {
    expect(Money.fromDb('0.10') + Money.fromDb('0.20'), Money.fromDb('0.30'));
  });

  test('database values as strings or numbers, thousands separators', () {
    expect(Money.fromDb('1850.00').format(), 'RM 1,850.00');
    expect(Money.fromDb(2450).format(), 'RM 2,450.00');
    expect(Money.fromDb('12.5').sen, 1250);
    expect(Money.fromDb(null), const Money.zero());
    expect(Money.fromRm(480).toDb(), '480.00');
  });

  test('net revenue = trip income - salaries', () {
    final s = IncomeSummary(
        tripIncome: Money.fromRm(2450), depositsReceived: Money.fromRm(400), driverSalaries: Money.fromRm(600));
    expect(s.netRevenue.format(), 'RM 1,850.00');
  });

  test('current month is taken in MYT: 30 Nov 16:30 UTC is already December in Sarawak', () {
    expect(YearMonth.nowMyt(DateTime.utc(2026, 11, 30, 16, 30)), const YearMonth(2026, 12));
    expect(YearMonth.nowMyt(DateTime.utc(2026, 11, 30, 15, 30)), const YearMonth(2026, 11));
    expect(const YearMonth(2026, 1).previous(), const YearMonth(2025, 12));
    expect(const YearMonth(2026, 11).toDb(), '2026-11-01');
  });
}
