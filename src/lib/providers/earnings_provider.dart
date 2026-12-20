import 'package:flutter/foundation.dart';

import '../core/safe_notifier.dart';
import '../core/money.dart';
import '../models/finance.dart';
import '../repositories/finance_repository.dart';

/// UI-07 Earnings tab state: the signed-in driver's own trips only.
class EarningsProvider extends ChangeNotifier with SafeNotifier {
  EarningsProvider(this._repo, {YearMonth? initialMonth}) : month = initialMonth ?? YearMonth.nowMyt();

  final IFinanceRepository _repo;
  YearMonth month;
  DriverEarnings? earnings;
  bool isLoading = false;
  String? errorMessage;

  Future<void> load([YearMonth? m]) async {
    if (m != null) month = m;
    isLoading = true;
    errorMessage = null;
    notifyListeners();
    try {
      earnings = await _repo.myEarnings(month);
    } on FinanceFailure catch (f) {
      errorMessage = f.message;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }
}
