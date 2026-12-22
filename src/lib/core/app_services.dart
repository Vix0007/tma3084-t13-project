import 'package:supabase_flutter/supabase_flutter.dart';

import '../repositories/assignment_repository.dart';
import '../repositories/auth_repository.dart';
import '../repositories/demo_repositories.dart';
import '../repositories/finance_repository.dart';
import '../repositories/place_repository.dart';
import '../repositories/trip_repository.dart';
import '../services/ai_service.dart';

/// One place that decides which implementation each interface gets (Supabase or demo).
class AppServices {
  AppServices({
    this.auth,
    required this.assignment,
    required this.finance,
    required this.ai,
    required this.places,
    required this.trips,
  });

  /// Null in demo mode (the prototype's role buttons are used instead of real sign-in).
  final IAuthRepository? auth;
  final IAssignmentRepository assignment;
  final IFinanceRepository finance;
  final AiService ai;
  final PlaceRepository places;
  final ITripRepository trips;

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
      );

  /// Set in main(); demo by default so widget tests need no setup.
  static AppServices instance = AppServices.demo();
}
