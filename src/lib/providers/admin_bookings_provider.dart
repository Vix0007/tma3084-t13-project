import 'package:flutter/foundation.dart';

import '../core/money.dart';
import '../core/safe_notifier.dart';
import '../data/sample_data.dart' show BookingStatus, FleetVan, VanState;
import '../models/admin_booking.dart';
import '../models/finance.dart' show DepositMethod;
import '../repositories/admin_booking_repository.dart';
import '../repositories/finance_repository.dart';

/// FR-20 state for UI-08 (dashboard), the Bookings list and UI-11 (booking review).
///
/// The database owns the BR-06 rule: it confirms a booking by itself when the documents are verified, the
/// deposit is received and a driver is assigned. This provider only performs the steps and reloads.
class AdminBookingsProvider extends ChangeNotifier with SafeNotifier {
  AdminBookingsProvider(this._repo, this._finance);

  final IAdminBookingRepository _repo;
  final IFinanceRepository _finance;

  /// The deposit amount shown on UI-11 (RM 100.00, bank transfer).
  static final defaultDeposit = Money.fromRm(100);

  List<AdminBooking> bookings = const [];
  List<AdminVan> vans = const [];
  List<AdminPriceRule> priceRules = const [];
  bool isLoading = false;
  bool hasLoaded = false;
  bool isBusy = false;
  String? loadError;
  String? actionError;

  /// Set when an action moved a booking from Pending to Confirmed. Read once with [takeConfirmedRef].
  String? _confirmedRef;

  List<AdminBooking> get pending => bookings.where((b) => b.isPending).toList();

  int get confirmedCount => bookings.where((b) => b.status == BookingStatus.confirmed).length;
  int get ongoingCount => bookings.where((b) => b.status == BookingStatus.ongoing).length;

  /// Pending first (they need the Admin), then the rest, each group soonest start first.
  List<AdminBooking> get sortedForList {
    final all = [...bookings];
    all.sort((a, b) {
      if (a.isPending != b.isPending) return a.isPending ? -1 : 1;
      return a.startAt.compareTo(b.startAt);
    });
    return all;
  }

  /// The "Fleet today" rows: maintenance, on a trip now (Ongoing), or booked (Confirmed or Pending) today.
  List<FleetVan> fleetToday(DateTime now) {
    final day = _mytDay(now);
    return [
      for (final v in vans)
        FleetVan(v.model, _fleetDetail(v, now), _fleetState(v, day)),
    ];
  }

  VanState _fleetState(AdminVan v, DateTime day) {
    if (v.inMaintenance) return VanState.maintenance;
    final today = bookings.where((b) => b.vanId == v.vanId && _coversDay(b, day));
    if (today.any((b) => b.status == BookingStatus.ongoing)) return VanState.onTrip;
    if (today.any((b) => b.status == BookingStatus.confirmed || b.status == BookingStatus.pending)) {
      return VanState.booked;
    }
    return VanState.available;
  }

  String _fleetDetail(AdminVan v, DateTime now) {
    final base = '${v.plateNo} · ${v.seats} seats';
    final day = _mytDay(now);
    for (final b in bookings) {
      if (b.vanId == v.vanId && b.status == BookingStatus.ongoing && _coversDay(b, day) && b.driverName != null) {
        return '$base · Driver ${b.driverName}';
      }
    }
    return base;
  }

  static bool _coversDay(AdminBooking b, DateTime mytDay) {
    final start = _mytDay(b.startAt);
    final end = _mytDay(b.endAt);
    return !mytDay.isBefore(start) && !mytDay.isAfter(end) &&
        b.status != BookingStatus.completed && b.status != BookingStatus.cancelled;
  }

  static DateTime _mytDay(DateTime t) {
    final m = t.toUtc().add(const Duration(hours: 8));
    return DateTime.utc(m.year, m.month, m.day);
  }

  AdminBooking? byId(String bookingId) {
    for (final b in bookings) {
      if (b.bookingId == bookingId) return b;
    }
    return null;
  }

  String? takeConfirmedRef() {
    final r = _confirmedRef;
    _confirmedRef = null;
    return r;
  }

  Future<void> load() async {
    isLoading = true;
    loadError = null;
    notifyListeners();
    try {
      bookings = await _repo.bookings();
      hasLoaded = true;
      // The fleet and the price list are extras: if they fail, the booking list is still usable.
      try {
        vans = await _repo.vans();
        priceRules = await _repo.pricing();
      } on AdminBookingFailure {
        // keep what we have
      }
    } on AdminBookingFailure catch (f) {
      loadError = f.message;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  /// Reloads after a change elsewhere (for example the assign screen) without the loading spinner.
  Future<void> refresh(String bookingId) async {
    final before = byId(bookingId)?.status;
    try {
      bookings = await _repo.bookings();
    } on AdminBookingFailure {
      // keep the current list
    }
    _noteConfirmation(bookingId, before);
    notifyListeners();
  }

  Future<bool> verify(AdminBooking booking, AdminDocument doc) =>
      _act(booking.bookingId, () => _repo.verifyDocument(doc.documentId));

  Future<bool> reject(AdminBooking booking, AdminDocument doc, String reason) =>
      _act(booking.bookingId, () => _repo.rejectDocument(doc.documentId, reason));

  Future<bool> receiveDeposit(AdminBooking booking) => _act(
        booking.bookingId,
        () => _finance.recordDeposit(booking.bookingId, defaultDeposit, DepositMethod.bankTransfer),
      );

  /// A private link for one document, or null (with [actionError] set) if it could not be made.
  Future<String?> documentUrl(AdminDocument doc) async {
    actionError = null;
    try {
      return await _repo.documentUrl(doc.storagePath);
    } on AdminBookingFailure catch (f) {
      actionError = f.message;
      notifyListeners();
      return null;
    }
  }

  Future<bool> _act(String bookingId, Future<void> Function() step) async {
    if (isBusy) return false;
    isBusy = true;
    actionError = null;
    notifyListeners();
    final before = byId(bookingId)?.status;
    try {
      await step();
      bookings = await _repo.bookings();
      _noteConfirmation(bookingId, before);
      return true;
    } on AdminBookingFailure catch (f) {
      actionError = f.message;
      return false;
    } on FinanceFailure catch (f) {
      actionError = f.message;
      return false;
    } finally {
      isBusy = false;
      notifyListeners();
    }
  }

  void _noteConfirmation(String bookingId, BookingStatus? before) {
    final now = byId(bookingId);
    if (now != null && before == BookingStatus.pending && now.status == BookingStatus.confirmed) {
      _confirmedRef = now.ref;
    }
  }
}
