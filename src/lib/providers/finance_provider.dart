import 'package:flutter/foundation.dart';

import '../core/safe_notifier.dart';
import '../core/money.dart';
import '../models/finance.dart';
import '../repositories/finance_repository.dart';

/// UI-10 state (Admin, SDS 3.3 FR-30).
class FinanceProvider extends ChangeNotifier with SafeNotifier {
  FinanceProvider(this._repo, {YearMonth? initialMonth}) : month = initialMonth ?? YearMonth.nowMyt();

  final IFinanceRepository _repo;

  YearMonth month;
  IncomeSummary summary = const IncomeSummary.empty();
  List<SalaryLine> salaries = const [];
  List<TripIncome> ledger = const [];
  bool isLoading = false;
  bool isSaving = false;
  String? errorMessage;

  Future<void> load([YearMonth? m]) async {
    if (m != null) month = m;
    isLoading = true;
    errorMessage = null;
    notifyListeners();
    try {
      final results = await Future.wait([_repo.summary(month), _repo.previewSalaries(month), _repo.ledger(month)]);
      summary = results[0] as IncomeSummary;
      salaries = results[1] as List<SalaryLine>;
      ledger = results[2] as List<TripIncome>;
      // Show the live salary total even before it is saved.
      summary = IncomeSummary(
        tripIncome: summary.tripIncome,
        depositsReceived: summary.depositsReceived,
        driverSalaries: salaries.fold(const Money.zero(), (sum, s) => sum + s.amount),
      );
    } on FinanceFailure catch (f) {
      errorMessage = f.message;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  /// Safe to retry: the database upserts one row per driver and month.
  Future<bool> saveSalaries() async {
    isSaving = true;
    errorMessage = null;
    notifyListeners();
    try {
      await _repo.saveSalaries(month);
      return true;
    } on FinanceFailure catch (f) {
      errorMessage = f.message;
      return false;
    } finally {
      isSaving = false;
      notifyListeners();
    }
  }
}
