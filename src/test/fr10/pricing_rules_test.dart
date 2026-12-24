import 'package:flutter_test/flutter_test.dart';
import 'package:vanq/core/money.dart';
import 'package:vanq/models/reservation.dart';

void main() {
  const rule = PriceRule(
    rate: Money(35000),
    driverAddon: Money(15000),
  );

  final start = DateTime(2027, 1, 1, 9);

  TripPeriod period(int hours) {
    return TripPeriod(
      start,
      start.add(Duration(hours: hours)),
    );
  }

  group('FR-10 Pricing Unit Tests', () {
    test('UT-10-01: Self-drive for one day', () {
      final p = period(24);
      expect(rule.vanCharge(p).format(), 'RM 350.00');
      expect(rule.driverFee(RentalMode.selfDrive, p).format(), 'RM 0.00');
      expect(rule.estimate(RentalMode.selfDrive, p).format(), 'RM 350.00');
    });

    test('UT-10-02: With-driver rental for one day', () {
      final p = period(24);
      expect(rule.vanCharge(p).format(), 'RM 350.00');
      expect(rule.driverFee(RentalMode.withDriver, p).format(), 'RM 150.00');
      expect(rule.estimate(RentalMode.withDriver, p).format(), 'RM 500.00');
    });

    test('UT-10-03: Self-drive for two days', () {
      final p = period(48);
      expect(rule.vanCharge(p).format(), 'RM 700.00');
      expect(rule.estimate(RentalMode.selfDrive, p).format(), 'RM 700.00');
    });

    test('UT-10-04: With-driver rental for two days', () {
      final p = period(48);
      expect(rule.vanCharge(p).format(), 'RM 700.00');
      expect(rule.driverFee(RentalMode.withDriver, p).format(), 'RM 300.00');
      expect(rule.estimate(RentalMode.withDriver, p).format(), 'RM 1,000.00');
    });

    test('UT-10-05: Partial day is rounded up', () {
      final p = period(25);
      expect(p.days, 2);
      expect(rule.estimate(RentalMode.selfDrive, p).format(), 'RM 700.00');
    });

    test('UT-10-06: Updated rental rate is applied', () {
      const updatedRule = PriceRule(
        rate: Money(40000),
        driverAddon: Money(15000),
      );
      final p = period(24);
      expect(updatedRule.vanCharge(p).format(), 'RM 400.00');
      expect(updatedRule.driverFee(RentalMode.withDriver, p).format(), 'RM 150.00');
      expect(updatedRule.estimate(RentalMode.withDriver, p).format(), 'RM 550.00');
    });
  });
}
