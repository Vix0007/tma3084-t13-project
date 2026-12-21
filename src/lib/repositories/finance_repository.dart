import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/api_error_mapper.dart';
import '../core/money.dart';
import '../models/finance.dart';

class FinanceFailure implements Exception {
  const FinanceFailure(this.message);
  final String message;

  static const network = FinanceFailure('Could not save. Check your connection and try again.');
  static const notAllowed = FinanceFailure('Only the Admin can see company income.');
}

/// SDS Table 3.3: IFinanceRepository.
abstract class IFinanceRepository {
  Future<void> recordDeposit(String bookingId, Money amount, DepositMethod method);
  Future<void> recordTripIncome(String bookingId, Money amount);
  Future<List<TripIncome>> ledger(YearMonth month);
  Future<List<SalaryLine>> previewSalaries(YearMonth month);
  Future<void> saveSalaries(YearMonth month);
  Future<IncomeSummary> summary(YearMonth month);
  Future<DriverEarnings> myEarnings(YearMonth month);
}

class SupabaseFinanceRepository implements IFinanceRepository {
  SupabaseFinanceRepository(this._client);

  final SupabaseClient _client;
  static const _timeout = Duration(seconds: 15);

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call().timeout(_timeout);
    } on PostgrestException catch (e) {
      ApiErrorMapper.check(e);
      if (e.code == '42501') throw FinanceFailure.notAllowed;
      throw FinanceFailure(e.message);
    } on FinanceFailure {
      rethrow;
    } catch (e) {
      ApiErrorMapper.check(e);
      throw FinanceFailure.network;
    }
  }

  @override
  Future<void> recordDeposit(String bookingId, Money amount, DepositMethod method) => _guard(() => _client.rpc(
      'record_deposit', params: {'p_booking_id': bookingId, 'p_amount': amount.toDb(), 'p_method': method.db}));

  @override
  Future<void> recordTripIncome(String bookingId, Money amount) => _guard(() =>
      _client.rpc('record_trip_income', params: {'p_booking_id': bookingId, 'p_amount': amount.toDb()}));

  @override
  Future<List<TripIncome>> ledger(YearMonth month) => _guard(() async {
        final rows = await _client.rpc('get_income_ledger', params: {'p_month': month.toDb()}) as List;
        return [for (final r in rows) TripIncome.fromJson(r as Map<String, dynamic>)];
      });

  @override
  Future<List<SalaryLine>> previewSalaries(YearMonth month) => _guard(() async {
        final rows = await _client.rpc('calculate_salaries', params: {'p_month': month.toDb()}) as List;
        return [for (final r in rows) SalaryLine.fromJson(r as Map<String, dynamic>)];
      });

  @override
  Future<void> saveSalaries(YearMonth month) =>
      _guard(() => _client.rpc('save_salary_records', params: {'p_month': month.toDb()}));

  @override
  Future<IncomeSummary> summary(YearMonth month) => _guard(() async {
        final row = await _client.from('v_income_summary').select().eq('month', month.toDb()).maybeSingle();
        return row == null ? const IncomeSummary.empty() : IncomeSummary.fromJson(row);
      });

  @override
  Future<DriverEarnings> myEarnings(YearMonth month) => _guard(() async {
        final data = await _client.rpc('get_my_earnings', params: {'p_month': month.toDb()});
        return DriverEarnings.fromJson(data as Map<String, dynamic>);
      });
}
