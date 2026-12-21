import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/api_error_mapper.dart';
import '../models/assignment_option.dart';

enum ClashKind { van, driver }

class ClashException implements Exception {
  const ClashException(this.kind);
  final ClashKind kind;
}

class NotAuthorisedException implements Exception {
  const NotAuthorisedException();
}

/// SQLSTATE VQ001: a With-driver booking needs an available driver (BR-03).
class NoDriverAvailableException implements Exception {
  const NoDriverAvailableException();
}

/// SQLSTATE VQ002: the booking is not PENDING/CONFIRMED (or the van is not available).
class BookingNotAssignableException implements Exception {
  const BookingNotAssignableException(this.message);
  final String message;
}

/// SDS Table 3.3: IAssignmentRepository.
abstract class IAssignmentRepository {
  Future<AssignmentOptions> loadOptions(String bookingId);
  Future<BookingSummary> assign(String bookingId, String vanId, String? driverId);
}

/// Maps database errors to typed exceptions (also used by tests with a fake PostgrestException).
Object mapAssignmentError(Object e) {
  if (e is PostgrestException) {
    switch (e.code) {
      case '23P01':
        return ClashException(e.message.contains('bookings_no_driver_overlap') ? ClashKind.driver : ClashKind.van);
      case '42501':
        return const NotAuthorisedException();
      case 'VQ001':
        return const NoDriverAvailableException();
      case 'VQ002':
        return BookingNotAssignableException(e.message);
    }
  }
  return e;
}

class SupabaseAssignmentRepository implements IAssignmentRepository {
  SupabaseAssignmentRepository(this._client);

  final SupabaseClient _client;
  static const _timeout = Duration(seconds: 15);

  @override
  Future<AssignmentOptions> loadOptions(String bookingId) async {
    try {
      final data = await _client
          .rpc('get_assignment_options', params: {'p_booking_id': bookingId})
          .timeout(_timeout);
      return AssignmentOptions.fromJson(data as Map<String, dynamic>);
    } catch (e) {
      ApiErrorMapper.check(e);
      throw mapAssignmentError(e);
    }
  }

  @override
  Future<BookingSummary> assign(String bookingId, String vanId, String? driverId) async {
    try {
      final data = await _client.rpc('assign_booking', params: {
        'p_booking_id': bookingId,
        'p_van_id': vanId,
        'p_driver_id': driverId,
      }).timeout(_timeout);
      return BookingSummary.fromJson(data as Map<String, dynamic>);
    } catch (e) {
      ApiErrorMapper.check(e);
      throw mapAssignmentError(e);
    }
  }
}
