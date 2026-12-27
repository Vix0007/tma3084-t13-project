import 'package:supabase_flutter/supabase_flutter.dart';

import '../repositories/admin_booking_repository.dart';
import '../repositories/assignment_repository.dart';
import '../repositories/auth_repository.dart';
import '../repositories/demo_repositories.dart';
import '../repositories/finance_repository.dart';
import '../repositories/place_repository.dart';
import '../repositories/demo_reservation_repository.dart';
import '../repositories/reservation_repository.dart';
import '../repositories/trip_repository.dart';
import '../services/ai_service.dart';
import '../services/file_picker_service.dart';
import '../services/image_compressor.dart';

/// One place that decides which implementation each interface gets (Supabase or demo).
class AppServices {
  AppServices({
    this.auth,
    required this.assignment,
    required this.finance,
    required this.ai,
    required this.places,
    required this.trips,
    IReservationRepository? reservation,
    IAdminBookingRepository? adminBookings,
    FilePickerService? filePicker,
    ImageCompressor? compressor,
  })  : reservation = reservation ?? DemoReservationRepository(),
        adminBookings = adminBookings ?? DemoAdminBookingRepository(),
        filePicker = filePicker ?? DemoFilePickerService(),
        compressor = compressor ?? NoImageCompressor();

  /// Null in demo mode (the prototype's role buttons are used instead of real sign-in).
  final IAuthRepository? auth;
  final IAssignmentRepository assignment;
  final IFinanceRepository finance;
  final AiService ai;
  final PlaceRepository places;
  final ITripRepository trips;

  /// FR-01 to FR-03 and UI-06 (Izzat). Optional in the constructor so the other test set-ups stay unchanged.
  final IReservationRepository reservation;

  /// FR-20: the Admin's live booking list and document review (UI-08, UI-11).
  final IAdminBookingRepository adminBookings;
  final FilePickerService filePicker;
  final ImageCompressor compressor;

  bool get isDemo => auth == null;

  factory AppServices.demo() => AppServices(
        assignment: DemoAssignmentRepository(),
        finance: DemoFinanceRepository(),
        ai: DemoAiService(),
        places: DemoPlaceRepository(),
        trips: DemoTripRepository(),
      );

  factory AppServices.supabase(SupabaseClient client) => AppServices(
        auth: SupabaseAuthRepository(client),
        assignment: SupabaseAssignmentRepository(client),
        finance: SupabaseFinanceRepository(client),
        ai: SupabaseAiService.fromClient(client),
        places: SupabasePlaceRepository(client),
        trips: SupabaseTripRepository(client),
        reservation: SupabaseReservationRepository(client),
        adminBookings: SupabaseAdminBookingRepository(client),
        filePicker: DeviceFilePickerService(),
        compressor: DeviceImageCompressor(),
      );

  /// Set in main(); demo by default so widget tests need no setup.
  static AppServices instance = AppServices.demo();
}
