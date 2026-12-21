import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/safe_notifier.dart';
import '../models/assignment_option.dart';
import '../repositories/assignment_repository.dart';

/// UI-09 state (SDS 3.3 FR-20).
class AssignmentProvider extends ChangeNotifier with SafeNotifier {
  AssignmentProvider(this._repo);

  final IAssignmentRepository _repo;

  AssignmentOptions? options;
  String? selectedVanId;
  String? selectedDriverId;
  bool isLoading = false;
  bool isSaving = false;
  String? errorMessage;
  BookingSummary? result;

  static const clashMessage = 'This van/driver was just booked for another trip. Please choose again.';
  static const noDriverMessage =
      'Both drivers are busy for these dates. Offer the customer a Self-drive booking instead.';

  bool get withDriver => options?.withDriver ?? false;
  bool get noFreeDriver => withDriver && (options?.drivers.every((d) => !d.isFree) ?? false);

  bool get canConfirm {
    final o = options;
    if (o == null || isSaving) return false;
    final van = o.vans.where((v) => v.vanId == selectedVanId && v.isFree);
    if (van.isEmpty) return false;
    if (!o.withDriver) return true;
    return o.drivers.any((d) => d.driverId == selectedDriverId && d.isFree);
  }

  Future<void> load(String bookingId) async {
    isLoading = true;
    errorMessage = null;
    notifyListeners();
    try {
      options = await _repo.loadOptions(bookingId);
      final o = options!;
      // Keep the van the tourist picked if it is still free; otherwise the first free one.
      final free = o.vans.where((v) => v.isFree).toList();
      selectedVanId = free.any((v) => v.vanId == o.currentVanId)
          ? o.currentVanId
          : (free.isEmpty ? null : free.first.vanId);
      final freeDrivers = o.drivers.where((d) => d.isFree).toList();
      selectedDriverId = o.withDriver && freeDrivers.isNotEmpty ? freeDrivers.first.driverId : null;
      if (noFreeDriver) errorMessage = noDriverMessage;
    } catch (e) {
      errorMessage = _message(e);
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  void selectVan(String vanId) {
    selectedVanId = vanId;
    notifyListeners();
  }

  void selectDriver(String driverId) {
    selectedDriverId = driverId;
    notifyListeners();
  }

  Future<BookingSummary?> confirm() async {
    final o = options;
    if (o == null || !canConfirm) return null;
    isSaving = true;
    errorMessage = null;
    notifyListeners();
    try {
      result = await _repo.assign(o.bookingId, selectedVanId!, o.withDriver ? selectedDriverId : null);
      return result;
    } on ClashException {
      // Another Admin was faster: reload once and ask again.
      isSaving = false;
      await load(o.bookingId);
      errorMessage = clashMessage;
      return null;
    } catch (e) {
      errorMessage = _message(e);
      return null;
    } finally {
      isSaving = false;
      notifyListeners();
    }
  }

  String _message(Object e) => switch (e) {
        ClashException() => clashMessage,
        NoDriverAvailableException() => noDriverMessage,
        NotAuthorisedException() => 'Only the Admin can assign vans and drivers.',
        BookingNotAssignableException(:final message) => message,
        TimeoutException() => 'The server is taking too long. Please try again.',
        _ => 'Could not save. Check your connection and try again.',
      };
}
