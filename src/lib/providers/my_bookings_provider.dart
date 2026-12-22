import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/booking_rules.dart';
import '../core/safe_notifier.dart';
import '../models/reservation.dart';
import '../repositories/reservation_repository.dart';
import '../services/file_picker_service.dart';
import '../services/image_compressor.dart';

/// UI-06 My bookings: a live list (Realtime), cancel a Pending booking (BR-08), upload a rejected document again.
class MyBookingsProvider extends ChangeNotifier with SafeNotifier {
  MyBookingsProvider(this._repo, this._picker, {ImageCompressor? compressor})
      : _compressor = compressor ?? NoImageCompressor();

  final IReservationRepository _repo;
  final FilePickerService _picker;
  final ImageCompressor _compressor;
  StreamSubscription<List<CustomerBooking>>? _sub;

  List<CustomerBooking> all = const [];
  bool isLoading = true;
  String? error;
  String? busyId;

  static const loadError = 'Could not load your bookings. Check your connection and tap Try again.';

  /// Upcoming first, soonest at the top.
  List<CustomerBooking> get current => all.where((b) => b.isCurrent).toList()..sort((a, b) => a.start.compareTo(b.start));

  /// Most recent first.
  List<CustomerBooking> get past => all.where((b) => !b.isCurrent).toList()..sort((a, b) => b.start.compareTo(a.start));

  void start() {
    _sub?.cancel();
    isLoading = true;
    error = null;
    notifyListeners();
    _sub = _repo.myBookings().listen(
      (list) {
        all = list;
        isLoading = false;
        error = null;
        notifyListeners();
      },
      onError: (Object e) {
        isLoading = false;
        error = loadError;
        notifyListeners();
      },
    );
  }

  /// Returns null when done, or a message to show.
  Future<String?> cancel(CustomerBooking b) async {
    if (!b.canCancel) return 'Only a pending booking can be cancelled in the app.';
    return _busy(b.bookingId, () => _repo.cancel(b.bookingId));
  }

  /// FR-03 alternative flow: replace a rejected IC/passport or rental form.
  Future<String?> uploadAgain(CustomerBooking b, RejectedDoc doc, DocSource source) async {
    PickedDoc? file;
    try {
      try {
        file = await _picker.pick(source);
      } on CameraDeniedException {
        file = await _picker.pick(DocSource.files); // camera refused: open the phone's files instead
      }
    } catch (_) {
      return 'Could not open the file. Please try again.';
    }
    if (file == null) return null;
    final problem = BookingRules.validateFile(file.bytes);
    if (problem != null) return problem;
    final picked = PickedDoc(name: file.name, bytes: await _compressor.shrink(file.bytes));
    return _busy(b.bookingId, () => _repo.resubmitDocument(b.bookingId, doc, picked));
  }

  Future<String?> _busy(String id, Future<void> Function() action) async {
    busyId = id;
    notifyListeners();
    try {
      await action();
      return null;
    } on BookingRejectedException catch (e) {
      return e.message;
    } on TimeoutException {
      return 'The server is taking too long. Please try again.';
    } catch (_) {
      return 'Could not save. Check your connection and try again.';
    } finally {
      busyId = null;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
