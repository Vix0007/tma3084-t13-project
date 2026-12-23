import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/api_error_mapper.dart';
import '../core/booking_rules.dart';
import '../core/money.dart';
import '../models/reservation.dart';

/// 23P01: another booking took the van first (BR-01, FR-01 AC2).
class VanTakenException implements Exception {
  const VanTakenException();
}

/// VQ001: no driver is free for the whole period (BR-03).
class NoDriverException implements Exception {
  const NoDriverException();
}

/// VQ003 / 23514 / 42501 from the booking functions, with a message the customer can read.
class BookingRejectedException implements Exception {
  const BookingRejectedException(this.message);
  final String message;
}

/// SDS 3.3.1: the Reservation component's data access (FR-01 to FR-03, UI-06).
abstract class IReservationRepository {
  Future<List<VanChoice>> availableVans(TripPeriod period, int groupSize);
  Future<DriverCapacity> driverCapacity(TripPeriod period);
  Future<List<Destination>> destinations();
  Future<PriceRule> priceRule();
  Future<DraftDocument> uploadDocument(String requestId, DocType type, PickedDoc file);
  Future<SubmittedBooking> submit(BookingRequest request);
  Stream<List<CustomerBooking>> myBookings();
  Future<void> cancel(String bookingId);

  /// Upload again after the Admin rejected a document; the booking goes back to "documents to check".
  Future<void> resubmitDocument(String bookingId, RejectedDoc doc, PickedDoc file);
}

/// Maps database errors to typed exceptions (also used by tests with a fake PostgrestException).
Object mapReservationError(Object e) {
  if (e is PostgrestException) {
    switch (e.code) {
      case '23P01':
        return const VanTakenException();
      case 'VQ001':
        return const NoDriverException();
      case 'VQ003':
        return BookingRejectedException(_plain(e.message));
      case '23514':
        return const BookingRejectedException('Please check the dates and group size.');
      case '42501':
        return const BookingRejectedException('This request is not allowed for your account.');
    }
  }
  return e;
}

/// "Trips must start at least 24 hours from now (BR-04)" -> without the rule ID.
String _plain(String message) => message.replaceAll(RegExp(r'\s*\(BR-\d+\)'), '').trim();

class SupabaseReservationRepository implements IReservationRepository {
  SupabaseReservationRepository(this._client);

  final SupabaseClient _client;
  static const _timeout = Duration(seconds: 15); // CI-06
  static const _uploadTimeout = Duration(seconds: 60);
  static const bucket = 'booking-docs';

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } catch (e) {
      ApiErrorMapper.check(e);
      throw mapReservationError(e);
    }
  }

  @override
  Future<List<VanChoice>> availableVans(TripPeriod period, int groupSize) => _guard(() async {
        final rows = await _client.rpc('available_vans', params: {
          'p_start': period.start.toUtc().toIso8601String(),
          'p_end': period.end.toUtc().toIso8601String(),
          'p_group_size': groupSize,
        }).timeout(_timeout);
        return [for (final r in rows as List) VanChoice.fromJson(r as Map<String, dynamic>)];
      });

  @override
  Future<DriverCapacity> driverCapacity(TripPeriod period) => _guard(() async {
        final rows = await _client.rpc('driver_capacity', params: {
          'p_start': period.start.toUtc().toIso8601String(),
          'p_end': period.end.toUtc().toIso8601String(),
        }).timeout(_timeout);
        return DriverCapacity.fromJson((rows as List).first as Map<String, dynamic>);
      });

  /// FR-03 step 1: featured (popular) places first.
  @override
  Future<List<Destination>> destinations() => _guard(() async {
        final rows = await _client
            .from('destinations')
            .select('destination_id, name, area')
            .order('is_popular', ascending: false)
            .order('name')
            .timeout(_timeout);
        return [for (final r in rows) Destination.fromJson(r)];
      });

  @override
  Future<PriceRule> priceRule() => _guard(() async {
        final row = await _client
            .from('pricing_rules')
            .select('rate, driver_addon_fee')
            .eq('pricing_type', 'PER_TRIP')
            .lte('effective_from', DateTime.now().toUtc().toIso8601String())
            .order('effective_from', ascending: false)
            .limit(1)
            .maybeSingle()
            .timeout(_timeout);
        if (row == null) {
          throw const BookingRejectedException('No price set yet. Please contact Van Sewa Samariang.');
        }
        return PriceRule.fromJson(row);
      });

  /// FR-03 step 3: private bucket, `{customer_id}/{client_request_id}/`. Each upload gets its own name, so
  /// Replace never overwrites (the owner may insert but not update); unused files are deleted after 24 h.
  @override
  Future<DraftDocument> uploadDocument(String requestId, DocType type, PickedDoc file) => _guard(() async {
        final uid = _client.auth.currentUser!.id;
        final mime = BookingRules.mimeOf(file.bytes) ?? 'application/octet-stream';
        final path = '$uid/$requestId/${type.fileStem}_${DateTime.now().millisecondsSinceEpoch}'
            '.${BookingRules.extensionFor(mime)}';
        await _client.storage
            .from(bucket)
            .uploadBinary(path, Uint8List.fromList(file.bytes), fileOptions: FileOptions(contentType: mime))
            .timeout(_uploadTimeout);
        return DraftDocument(
            state: UploadState.uploaded, fileName: file.name, storagePath: path, sizeBytes: file.size);
      });

  /// FR-01 step 5: one call; the booking and both documents are stored in one transaction.
  @override
  Future<SubmittedBooking> submit(BookingRequest request) => _guard(() async {
        final data = await _client.rpc('submit_booking', params: request.toParams()).timeout(_timeout);
        return SubmittedBooking.fromJson(data as Map<String, dynamic>);
      });

  /// UI-06: live through Realtime (RLS sends each customer only their own rows, FR-01 AC5). The newest 20
  /// bookings only (SDS 9.1, NFR-SUS-01).
  static const listLimit = 20;

  @override
  Stream<List<CustomerBooking>> myBookings() async* {
    final uid = _client.auth.currentUser!.id;
    final names = await _guard(_names);
    yield* _client
        .from('bookings')
        .stream(primaryKey: ['booking_id'])
        .eq('customer_id', uid)
        .order('start_at', ascending: false)
        .limit(listLimit)
        .asyncMap((rows) async {
      final rejected = await _rejectedDocs();
      return [
        for (final r in rows)
          CustomerBooking(
            bookingId: r['booking_id'] as String,
            bookingRef: r['booking_ref'] as String,
            vanModel: names.vans[r['van_id']] ?? 'Van',
            destinationName: names.destinations[r['destination_id']] ?? '',
            mode: RentalMode.fromDb(r['rental_mode'] as String?),
            start: DateTime.parse(r['start_at'] as String),
            end: DateTime.parse(r['end_at'] as String),
            status: r['status'] as String,
            quotedPrice: Money.fromDb(r['quoted_price']),
            rejectedDocs: rejected[r['booking_id']] ?? const [],
          ),
      ];
    });
  }

  Future<({Map<String, String> vans, Map<String, String> destinations})> _names() async {
    final vans = await _client.from('vans').select('van_id, model').timeout(_timeout);
    final dest = await _client.from('destinations').select('destination_id, name').timeout(_timeout);
    return (
      vans: {for (final v in vans) v['van_id'] as String: v['model'] as String},
      destinations: {for (final d in dest) d['destination_id'] as String: d['name'] as String},
    );
  }

  /// "Action needed: upload your IC again (reason)" on UI-06 (FR-03 output).
  Future<Map<String, List<RejectedDoc>>> _rejectedDocs() async {
    try {
      final rows = await _client
          .from('booking_documents')
          .select('document_id, booking_id, doc_type, reject_reason')
          .eq('review_status', 'REJECTED')
          .timeout(_timeout);
      final out = <String, List<RejectedDoc>>{};
      for (final r in rows) {
        (out[r['booking_id'] as String] ??= []).add(RejectedDoc(
          documentId: r['document_id'] as String,
          type: RejectedDoc.typeFromDb(r['doc_type'] as String?),
          reason: r['reject_reason'] as String? ?? 'please upload again',
        ));
      }
      return out;
    } catch (_) {
      return const {}; // the list still shows; the note comes back on the next update
    }
  }

  /// BR-08: only the customer's own Pending booking.
  @override
  Future<void> cancel(String bookingId) => _guard(() async {
        await _client.rpc('cancel_my_booking', params: {'p_booking_id': bookingId}).timeout(_timeout);
      });

  @override
  Future<void> resubmitDocument(String bookingId, RejectedDoc doc, PickedDoc file) async {
    final uploaded = await uploadDocument(bookingId, doc.type, file);
    await _guard(() => _client.rpc('resubmit_document', params: {
          'p_document_id': doc.documentId,
          'p_storage_path': uploaded.storagePath,
        }).timeout(_timeout));
  }
}
