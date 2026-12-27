import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/api_error_mapper.dart';
import '../core/money.dart';
import '../data/sample_data.dart' show BookingStatus;
import '../models/admin_booking.dart';

class AdminBookingFailure implements Exception {
  const AdminBookingFailure(this.message);
  final String message;

  static const network = AdminBookingFailure('Could not reach VanQ. Check your connection and try again.');
  static const notAllowed = AdminBookingFailure('Only the Admin can review bookings.');
}

/// FR-20 / UI-08 / UI-11: the Admin's live view of bookings and their documents.
abstract class IAdminBookingRepository {
  /// Every booking, soonest start first. The Admin's RLS policy lets this read all rows.
  Future<List<AdminBooking>> bookings();

  /// Every van, for the dashboard's fleet list.
  Future<List<AdminVan>> vans();

  /// The current pricing rules (read only).
  Future<List<AdminPriceRule>> pricing();

  /// A short-lived private link to open one document (BR-10: never shared with drivers).
  Future<String> documentUrl(String storagePath);

  /// Marks one document VERIFIED. The database confirms the booking when everything else is ready (BR-06).
  Future<void> verifyDocument(String documentId);

  /// Marks one document REJECTED with a reason. The customer is told to upload it again.
  Future<void> rejectDocument(String documentId, String reason);
}

class SupabaseAdminBookingRepository implements IAdminBookingRepository {
  SupabaseAdminBookingRepository(this._client);

  final SupabaseClient _client;
  static const _timeout = Duration(seconds: 15);
  static const bucket = 'booking-docs';

  static const _select = 'booking_id, booking_ref, status, rental_mode, start_at, end_at, group_size, '
      'pickup_location, quoted_price, driver_id, van_id, '
      'customer:profiles!customer_id(full_name, phone), '
      'van:vans(model, plate_no), '
      'destination:destinations(name), '
      'driver:drivers(profiles(full_name)), '
      'booking_documents(document_id, doc_type, storage_path, review_status, reject_reason), '
      'deposits(amount, status)';

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call().timeout(_timeout);
    } on PostgrestException catch (e) {
      ApiErrorMapper.check(e);
      if (e.code == '42501') throw AdminBookingFailure.notAllowed;
      throw AdminBookingFailure(e.message);
    } on AdminBookingFailure {
      rethrow;
    } catch (e) {
      ApiErrorMapper.check(e);
      throw AdminBookingFailure.network;
    }
  }

  @override
  Future<List<AdminBooking>> bookings() => _guard(() async {
        final rows = await _client.from('bookings').select(_select).order('start_at', ascending: true) as List;
        return [for (final r in rows) AdminBooking.fromJson(r as Map<String, dynamic>)];
      });

  @override
  Future<List<AdminVan>> vans() => _guard(() async {
        final rows = await _client.from('vans').select('van_id, model, plate_no, seats, status').order('model') as List;
        return [for (final r in rows) AdminVan.fromJson(r as Map<String, dynamic>)];
      });

  @override
  Future<List<AdminPriceRule>> pricing() => _guard(() async {
        final rows = await _client
            .from('pricing_rules')
            .select('pricing_type, rate, driver_addon_fee, effective_from')
            .lte('effective_from', DateTime.now().toUtc().toIso8601String())
            .order('effective_from', ascending: false) as List;
        // The newest rule of each type is the current one.
        final seen = <String>{};
        return [
          for (final r in rows)
            if (seen.add((r as Map<String, dynamic>)['pricing_type'] as String)) AdminPriceRule.fromJson(r),
        ];
      });

  @override
  Future<String> documentUrl(String storagePath) =>
      _guard(() => _client.storage.from(bucket).createSignedUrl(storagePath, 300));

  @override
  Future<void> verifyDocument(String documentId) => _guard(() async {
        await _client.from('booking_documents').update({
          'review_status': 'VERIFIED',
          'reviewed_by': _client.auth.currentUser?.id,
          'reject_reason': null,
        }).eq('document_id', documentId);
      });

  @override
  Future<void> rejectDocument(String documentId, String reason) => _guard(() async {
        await _client.from('booking_documents').update({
          'review_status': 'REJECTED',
          'reviewed_by': _client.auth.currentUser?.id,
          'reject_reason': reason,
        }).eq('document_id', documentId);
      });
}

/// Demo mode (prototype): the two sample bookings from the Figma screens, kept in memory.
class DemoAdminBookingRepository implements IAdminBookingRepository {
  final List<AdminBooking> _items = [
    AdminBooking(
      bookingId: 'demo-with-driver',
      ref: 'VQ-2026-0014',
      status: BookingStatus.pending,
      withDriver: true,
      startAt: DateTime.utc(2026, 12, 15, 0),
      endAt: DateTime.utc(2026, 12, 15, 10),
      groupSize: 10,
      quoted: Money.fromRm(500),
      vanModel: 'Foton View CS2 2024',
      vanPlate: 'QSB 5678 B',
      destination: 'Kuching City tour',
      pickup: 'Van Sewa Samariang base',
      customerName: 'Lee Wei Ming',
      customerPhone: '016-889 0021',
      documents: const [
        AdminDocument(
            documentId: 'd1', docType: 'IC_PASSPORT', storagePath: 'demo/passport', reviewStatus: 'VERIFIED'),
        AdminDocument(
            documentId: 'd2', docType: 'RENTAL_FORM', storagePath: 'demo/form', reviewStatus: 'PENDING'),
      ],
      depositReceived: false,
    ),
    AdminBooking(
      bookingId: 'demo-self-drive',
      ref: 'VQ-2026-0012',
      status: BookingStatus.pending,
      withDriver: false,
      startAt: DateTime.utc(2026, 12, 10, 1),
      endAt: DateTime.utc(2026, 12, 12, 10),
      groupSize: 8,
      quoted: Money.fromRm(350),
      vanModel: 'Toyota Hiace 2023',
      vanPlate: 'QSA 1234 B',
      destination: 'Bako National Park',
      pickup: 'Van Sewa Samariang base',
      customerName: 'Muhammad Izzat',
      customerPhone: '012-345 6789',
      documents: const [
        AdminDocument(
            documentId: 'd3', docType: 'IC_PASSPORT', storagePath: 'demo/ic', reviewStatus: 'PENDING'),
        AdminDocument(
            documentId: 'd4', docType: 'RENTAL_FORM', storagePath: 'demo/form2', reviewStatus: 'PENDING'),
      ],
      depositReceived: false,
    ),
  ];

  @override
  Future<List<AdminBooking>> bookings() async => List.unmodifiable(_items);

  @override
  Future<List<AdminVan>> vans() async => const [
        AdminVan(vanId: 'v1', model: 'Toyota Hiace 2023', plateNo: 'QSA 1234', seats: 12, inMaintenance: false),
        AdminVan(vanId: 'v2', model: 'Foton View CS2 2024', plateNo: 'QSB 5678', seats: 18, inMaintenance: false),
        AdminVan(vanId: 'v3', model: 'Toyota Hiace 2024', plateNo: 'QSC 2468', seats: 12, inMaintenance: false),
        AdminVan(vanId: 'v4', model: 'Foton View CS2 2025', plateNo: 'QSD 1357', seats: 18, inMaintenance: true),
      ];

  @override
  Future<List<AdminPriceRule>> pricing() async =>
      [AdminPriceRule(type: 'PER_TRIP', rate: Money.fromRm(300), driverAddon: Money.fromRm(150))];

  @override
  Future<String> documentUrl(String storagePath) async => 'https://example.invalid/$storagePath';

  @override
  Future<void> verifyDocument(String documentId) async => _setReview(documentId, 'VERIFIED', null);

  @override
  Future<void> rejectDocument(String documentId, String reason) async =>
      _setReview(documentId, 'REJECTED', reason);

  void _setReview(String documentId, String status, String? reason) {
    for (var i = 0; i < _items.length; i++) {
      final b = _items[i];
      if (b.documents.any((d) => d.documentId == documentId)) {
        _items[i] = AdminBooking(
          bookingId: b.bookingId,
          ref: b.ref,
          status: b.status,
          withDriver: b.withDriver,
          startAt: b.startAt,
          endAt: b.endAt,
          groupSize: b.groupSize,
          quoted: b.quoted,
          vanModel: b.vanModel,
          vanPlate: b.vanPlate,
          destination: b.destination,
          pickup: b.pickup,
          customerName: b.customerName,
          customerPhone: b.customerPhone,
          depositReceived: b.depositReceived,
          depositAmount: b.depositAmount,
          hasDriver: b.hasDriver,
          driverName: b.driverName,
          vanId: b.vanId,
          documents: [
            for (final d in b.documents)
              d.documentId == documentId
                  ? AdminDocument(
                      documentId: d.documentId,
                      docType: d.docType,
                      storagePath: d.storagePath,
                      reviewStatus: status,
                      rejectReason: reason)
                  : d,
          ],
        );
      }
    }
  }
}
