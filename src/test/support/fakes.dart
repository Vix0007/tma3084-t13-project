import 'dart:async';

import 'package:vanq/models/app_user.dart';
import 'package:vanq/models/assignment_option.dart';
import 'package:vanq/models/suggestion.dart';
import 'package:vanq/repositories/assignment_repository.dart';
import 'package:vanq/repositories/auth_repository.dart';
import 'package:vanq/repositories/place_repository.dart';
import 'package:vanq/services/ai_service.dart';

class FakeAuthRepository implements IAuthRepository {
  FakeAuthRepository({this.user, this.failure, this.signOutThrows = false, this.currentUserThrows = false});
  AppUser? user;
  AuthFailure? failure;
  bool signOutThrows;
  bool currentUserThrows;
  int signOutCalls = 0;
  final changes = StreamController<AuthChange>.broadcast();

  @override
  Future<AppUser> signIn(String email, String password) async {
    if (failure != null) throw failure!;
    return user!;
  }

  @override
  Future<AppUser> registerCustomer(
          {required String fullName, required String email, required String phone, required String password}) async =>
      user!;

  @override
  Future<void> signOut() async {
    signOutCalls++;
    changes.add(AuthChange.signedOut); // gotrue emits signedOut before its network call
    await Future<void>.delayed(Duration.zero);
    if (signOutThrows) throw Exception('offline');
  }

  @override
  Future<AppUser?> currentUser() async {
    if (currentUserThrows) throw Exception('offline');
    return user;
  }

  @override
  Stream<AuthChange> authChanges() => changes.stream;

  @override
  Future<void> saveFcmToken(String token) async {}
}

AppUser userWith(UserRole role) => AppUser(id: 'u1', fullName: 'Test', email: 't@vanq.test', role: role);

class FakeAssignmentRepository implements IAssignmentRepository {
  FakeAssignmentRepository(this.options, {this.assignError, this.summary});
  AssignmentOptions options;
  Object? assignError;
  BookingSummary? summary;
  int loadCalls = 0;
  int assignCalls = 0;

  @override
  Future<AssignmentOptions> loadOptions(String bookingId) async {
    loadCalls++;
    return options;
  }

  @override
  Future<BookingSummary> assign(String bookingId, String vanId, String? driverId) async {
    assignCalls++;
    if (assignError != null) throw assignError!;
    return summary!;
  }
}

class FakeAiService implements AiService {
  FakeAiService({this.places = const [], this.error});
  List<PlaceSuggestion> places;
  AiException? error;
  int calls = 0;
  SuggestionRequest? lastRequest;

  @override
  Future<List<PlaceSuggestion>> getPlaceSuggestions(SuggestionRequest r) async {
    calls++;
    lastRequest = r;
    if (error != null) throw error!;
    return places;
  }
}

class FakePlaceRepository implements PlaceRepository {
  @override
  Future<List<PlaceSuggestion>> getPopularPlaces() async => const [
        PlaceSuggestion(name: 'Popular A', category: 'Nature', reason: 'Saved on the phone.'),
        PlaceSuggestion(name: 'Popular B', category: 'Culture', reason: 'Saved on the phone.'),
      ];
}

List<PlaceSuggestion> places(int n) => [
      for (var i = 1; i <= n; i++)
        PlaceSuggestion(name: 'Place $i', category: 'nature', reason: 'A good reason number $i.'),
    ];
