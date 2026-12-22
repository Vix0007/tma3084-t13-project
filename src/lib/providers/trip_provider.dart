import 'package:flutter/foundation.dart';

import '../core/safe_notifier.dart';
import '../data/sample_data.dart' show BookingStatus;
import '../models/trip.dart';
import '../repositories/trip_repository.dart';

enum TripTab { upcoming, completed }

/// UI-07 Trips tab state (FR-21): load, split into Upcoming / Completed, Start and End trip.
class TripProvider extends ChangeNotifier with SafeNotifier {
  TripProvider(this._repo, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final ITripRepository _repo;
  final DateTime Function() _clock;

  List<Trip> trips = const [];
  TripTab tab = TripTab.upcoming;
  bool isLoading = false;
  bool hasLoaded = false;
  bool isUpdating = false;

  /// Set when loading failed; the screen shows a retry banner (SRS FR-21 exception: network loss).
  TripFailure? loadFailure;

  /// Set when Start / End failed; shown as a message, the list stays as it was.
  String? actionError;

  DateTime get now => _clock();

  List<Trip> get upcoming => _sorted(trips.where((t) => !t.isCompleted && t.status != BookingStatus.cancelled));
  List<Trip> get completed => _sorted(trips.where((t) => t.isCompleted));
  List<Trip> get visible => tab == TripTab.upcoming ? upcoming : completed;

  static List<Trip> _sorted(Iterable<Trip> it) => it.toList()..sort((a, b) => a.startAt.compareTo(b.startAt));

  void selectTab(TripTab t) {
    tab = t;
    notifyListeners();
  }

  Future<void> load() async {
    isLoading = true;
    loadFailure = null;
    notifyListeners();
    try {
      trips = await _repo.myTrips();
      hasLoaded = true;
    } on TripFailure catch (f) {
      loadFailure = f;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  /// CONFIRMED -> ONGOING, ONGOING -> COMPLETED. Returns the new status, or null if it failed.
  Future<BookingStatus?> advance(Trip trip) async {
    if (isUpdating) return null;
    final next = switch (trip.status) {
      BookingStatus.confirmed => BookingStatus.ongoing,
      BookingStatus.ongoing => BookingStatus.completed,
      _ => null,
    };
    if (next == null) return null;
    isUpdating = true;
    actionError = null;
    notifyListeners();
    try {
      await _repo.updateStatus(trip.bookingId, next);
      trip.status = next; // only after the server accepted it
      return next;
    } on TripFailure catch (f) {
      actionError = f.message;
      if (!f.isNetwork) await _reloadQuietly();
      return null;
    } finally {
      isUpdating = false;
      notifyListeners();
    }
  }

  Future<void> _reloadQuietly() async {
    try {
      trips = await _repo.myTrips();
    } on TripFailure {
      // keep the current list; the action message is already shown
    }
  }
}
