import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/booking_rules.dart';
import '../core/formatters.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../core/safe_notifier.dart';
import '../models/reservation.dart';
import '../repositories/reservation_repository.dart';
import '../services/file_picker_service.dart';
import '../services/image_compressor.dart';

/// State for the booking flow UI-02 → UI-03 → UI-04 → Booking submitted (SDS 3.3.1, FR-01 to FR-03).
class ReservationProvider extends ChangeNotifier with SafeNotifier {
  ReservationProvider(this._repo, this._picker, {ImageCompressor? compressor, DateTime Function()? clock})
      : _compressor = compressor ?? NoImageCompressor(),
        _clock = clock ?? DateTime.now {
    final n = toMyt(_clock());
    // Same shape as the Figma example: pickup in 2 days at 9 AM, return 2 days later at 6 PM (Malaysia time).
    start = fromMyt(n.year, n.month, n.day + 2, 9);
    end = fromMyt(n.year, n.month, n.day + 4, 18);
  }

  final IReservationRepository _repo;
  final FilePickerService _picker;
  final ImageCompressor _compressor;
  final DateTime Function() _clock;

  // SRS messages (FR-01 to FR-03).
  static const noVansMessage = 'No vans are available for these dates. Try different dates.';
  static const vanTakenMessage = 'Sorry, this van has just been booked. Please choose another van or other dates.';
  static const noDriverMessage = 'No driver is free for these dates. Self-drive is still available.';
  static const cameraDeniedMessage = 'Camera access is off. Choose the file from your phone instead.';
  static const uploadFailedMessage = 'Upload failed. Tap Retry.';
  static const offlineMessage = 'Could not reach VanQ. Check your connection and try again.';
  static const slowMessage = 'The server is taking too long. Please try again.';

  // ---------------------------------------------------------------- UI-02 search
  late DateTime start;
  late DateTime end;
  int groupSize = 8;

  /// The period and group of the last search that was sent; the draft uses these, not the fields being edited.
  TripPeriod? searchedPeriod;
  int searchedGroup = 0;
  List<VanChoice> vans = const [];
  PriceRule? rule;
  bool isSearching = false;
  String? searchError;

  int get freeCount => vans.where((v) => v.isFree).length;

  void setStart(DateTime value) {
    start = value;
    // Keep the return after pickup so the customer does not have to fix both fields.
    if (!end.isAfter(start)) end = start.add(const Duration(days: 1));
    searchError = null;
    notifyListeners();
  }

  void setEnd(DateTime value) {
    end = value;
    searchError = null;
    notifyListeners();
  }

  void setGroupSize(int? value) {
    groupSize = value ?? 0;
    searchError = null;
    notifyListeners();
  }

  /// FR-01 steps 1–2. Wrong input is shown at once and nothing is sent (FR-01 AC4).
  Future<void> search() async {
    final error = BookingRules.validatePeriod(start, end, now: _clock()) ?? BookingRules.validateGroupSize(groupSize);
    if (error != null) {
      searchError = error;
      notifyListeners();
      return;
    }
    isSearching = true;
    searchError = null;
    notifyListeners();
    try {
      final period = TripPeriod(start, end);
      final results = await Future.wait([_repo.availableVans(period, groupSize), _rule()]);
      vans = results[0] as List<VanChoice>;
      searchedPeriod = period;
      searchedGroup = groupSize;
      if (freeCount == 0) searchError = noVansMessage;
    } catch (e) {
      searchError = _message(e);
    } finally {
      isSearching = false;
      notifyListeners();
    }
  }

  Future<PriceRule> _rule() async => rule ??= await _repo.priceRule();

  // ---------------------------------------------------------------- UI-03 booking form
  VanChoice? van;
  RentalMode mode = RentalMode.selfDrive;
  bool hasLicence = false;
  DriverCapacity? capacity;
  List<Destination> destinations = const [];
  Destination? destination;
  String pickup = pickupOptions.first;
  bool isLoadingForm = false;
  String? formError;

  static const pickupOptions = [
    'Van Sewa Samariang base',
    'Kuching International Airport',
    'Kuching Waterfront Hotel',
  ];

  /// Made once per draft and reused on a retry, so "Submit booking" never makes two bookings (CI-09).
  String requestId = newRequestId();

  bool get withDriverAvailable => capacity?.withDriverAvailable ?? true;

  Money get vanCharge => (rule != null && searchedPeriod != null) ? rule!.vanCharge(searchedPeriod!) : const Money.zero();
  Money get driverFee =>
      (rule != null && searchedPeriod != null) ? rule!.driverFee(mode, searchedPeriod!) : const Money.zero();
  Money get estimate => vanCharge + driverFee;

  bool get canContinue =>
      van != null &&
      destination != null &&
      !isLoadingForm &&
      (mode == RentalMode.withDriver ? withDriverAvailable : hasLicence);

  /// FR-01 step 3 / FR-02 step 1: open UI-03 for a free van and load what the form needs.
  Future<void> selectVan(VanChoice choice) async {
    van = choice;
    mode = RentalMode.selfDrive;
    hasLicence = false;
    formError = null;
    submitError = null;
    requestId = newRequestId();
    docs = {for (final t in DocType.values) t: const DraftDocument()};
    isLoadingForm = true;
    notifyListeners();
    try {
      final period = searchedPeriod!;
      final results = await Future.wait([
        _repo.driverCapacity(period),
        destinations.isEmpty ? _repo.destinations() : Future.value(destinations),
        _rule(),
      ]);
      capacity = results[0] as DriverCapacity;
      destinations = results[1] as List<Destination>;
      destination ??= destinations.isEmpty ? null : destinations.first;
    } catch (e) {
      formError = _message(e);
    } finally {
      isLoadingForm = false;
      notifyListeners();
    }
  }

  /// FR-02: With driver is refused at once when no driver is free (BR-03); Self-drive stays possible.
  void setMode(RentalMode value) {
    if (value == RentalMode.withDriver && !withDriverAvailable) {
      formError = noDriverMessage;
      notifyListeners();
      return;
    }
    mode = value;
    formError = null;
    notifyListeners();
  }

  void setLicence(bool value) {
    hasLicence = value;
    notifyListeners();
  }

  void selectDestination(Destination value) {
    destination = value;
    notifyListeners();
  }

  /// Chips and AI ideas give a name; match it to a destination row (first word, case-insensitive).
  void selectDestinationByName(String name) {
    final lower = name.toLowerCase();
    final match = destinations.where((d) => d.name.toLowerCase() == lower).firstOrNull ??
        destinations.where((d) => lower.contains(d.name.split(' ').first.toLowerCase())).firstOrNull;
    if (match != null) selectDestination(match);
  }

  void setPickup(String value) {
    pickup = value;
    notifyListeners();
  }

  // ---------------------------------------------------------------- UI-04 documents and submit
  Map<DocType, DraftDocument> docs = {for (final t in DocType.values) t: const DraftDocument()};
  final _lastPicked = <DocType, PickedDoc>{};
  bool isSubmitting = false;
  String? submitError;
  SubmittedBooking? submitted;

  bool get docsReady => docs.values.every((d) => d.state == UploadState.uploaded);
  bool get canSubmit => canContinue && docsReady && !isSubmitting;

  /// FR-03 steps 2–3 (SDS A4): pick, check type and size on the original file, compress, then upload to the
  /// private bucket. If camera access is refused, the phone's files open instead.
  Future<void> attachDocument(DocType type, DocSource source) async {
    final before = docs[type]!;
    PickedDoc? file;
    String? note;
    try {
      try {
        file = await _picker.pick(source);
      } on CameraDeniedException {
        note = cameraDeniedMessage;
        file = await _picker.pick(DocSource.files);
      }
    } catch (_) {
      _setDoc(type, _withError(before, 'Could not open the file. Please try again.'));
      return;
    }
    if (file == null) {
      if (note != null) _setDoc(type, _withError(before, note));
      return; // the customer closed the picker
    }
    final problem = BookingRules.validateFile(file.bytes);
    if (problem != null) {
      _setDoc(type, _withError(before, problem)); // nothing is uploaded; an earlier good file is kept
      return;
    }
    final upload = PickedDoc(name: file.name, bytes: await _compressor.shrink(file.bytes));
    _lastPicked[type] = upload;
    await _upload(type, upload);
  }

  /// FR-03 alternative flow: upload interrupted → Retry sends the same file again.
  Future<void> retry(DocType type) async {
    final file = _lastPicked[type];
    if (file != null) await _upload(type, file);
  }

  Future<void> _upload(DocType type, PickedDoc file) async {
    _setDoc(type, DraftDocument(state: UploadState.uploading, fileName: file.name, sizeBytes: file.size));
    try {
      _setDoc(type, await _repo.uploadDocument(requestId, type, file));
    } catch (_) {
      _setDoc(type,
          DraftDocument(state: UploadState.failed, fileName: file.name, sizeBytes: file.size, error: uploadFailedMessage));
    }
  }

  DraftDocument _withError(DraftDocument d, String message) => d.state == UploadState.uploaded
      ? DraftDocument(
          state: UploadState.uploaded,
          fileName: d.fileName,
          storagePath: d.storagePath,
          sizeBytes: d.sizeBytes,
          error: message)
      : DraftDocument(state: UploadState.empty, error: message);

  void _setDoc(DocType type, DraftDocument value) {
    docs = {...docs, type: value};
    notifyListeners();
  }

  /// FR-01 step 5: one call; the server checks every rule again and works out the price (BR-12).
  Future<SubmittedBooking?> submit() async {
    if (!canSubmit) return null;
    isSubmitting = true;
    submitError = null;
    notifyListeners();
    try {
      submitted = await _repo.submit(BookingRequest(
        requestId: requestId,
        vanId: van!.vanId,
        destinationId: destination!.id,
        mode: mode,
        period: searchedPeriod!,
        groupSize: searchedGroup,
        pickup: pickup,
        documents: {for (final e in docs.entries) e.key: e.value.storagePath!},
      ));
      return submitted;
    } on VanTakenException {
      submitError = vanTakenMessage;
      unawaited(search()); // refresh UI-02 so the van now shows as booked
      return null;
    } on NoDriverException {
      submitError = noDriverMessage;
      try {
        capacity = await _repo.driverCapacity(searchedPeriod!);
      } catch (_) {
        // keep the last known figure; the message above is what matters
      }
      return null;
    } catch (e) {
      submitError = _message(e);
      return null;
    } finally {
      isSubmitting = false;
      notifyListeners();
    }
  }

  String _message(Object e) => switch (e) {
        VanTakenException() => vanTakenMessage,
        NoDriverException() => noDriverMessage,
        BookingRejectedException(:final message) => message,
        TimeoutException() => slowMessage,
        _ => offlineMessage,
      };
}
