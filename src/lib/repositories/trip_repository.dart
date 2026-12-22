import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/api_error_mapper.dart';
import '../data/sample_data.dart' show BookingStatus;
import '../models/trip.dart';

class TripFailure implements Exception {
  const TripFailure(this.message, {this.isNetwork = false});
  final String message;

  /// True when the request did not reach the server (drives the retry banner).
  final bool isNetwork;

  static const network = TripFailure('No connection. Check your internet and try again.', isNetwork: true);
  static const notFound = TripFailure('This trip is no longer assigned to you.');
  static const wrongStep = TripFailure('This trip cannot be changed to that status.');
}

/// SDS 3.3 FR-21: the signed-in driver's own trips only (enforced by `get_my_trips()` on the server).
abstract class ITripRepository {
  Future<List<Trip>> myTrips();
  Future<void> updateStatus(String bookingId, BookingStatus next);
}

class SupabaseTripRepository implements ITripRepository {
  SupabaseTripRepository(this._client);

  final SupabaseClient _client;
  static const _timeout = Duration(seconds: 15);

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call().timeout(_timeout);
    } on PostgrestException catch (e) {
      ApiErrorMapper.check(e);
      if (e.code == '42501') throw TripFailure.notFound;
      if (e.code == 'VQ003') throw TripFailure.wrongStep;
      throw TripFailure(e.message);
    } on TripFailure {
      rethrow;
    } catch (e) {
      ApiErrorMapper.check(e);
      throw TripFailure.network;
    }
  }

  @override
  Future<List<Trip>> myTrips() => _guard(() async {
        final rows = await _client.rpc('get_my_trips') as List;
        final trips = [for (final r in rows) Trip.fromJson(r as Map<String, dynamic>)];
        trips.sort((a, b) => a.startAt.compareTo(b.startAt));
        return trips;
      });

  @override
  Future<void> updateStatus(String bookingId, BookingStatus next) => _guard(() =>
      _client.rpc('update_trip_status', params: {'p_booking_id': bookingId, 'p_status': tripStatusToDb(next)}));
}
