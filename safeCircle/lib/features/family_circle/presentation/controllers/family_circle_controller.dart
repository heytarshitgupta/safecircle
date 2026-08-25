import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../shared/models/user_profile.dart';
import '../../data/family_circle_repository.dart';
import '../../data/models/circle_model.dart';
import '../../../../core/services/supabase_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../location/data/location_service.dart';

final familyCircleRepositoryProvider = Provider((ref) {
  return FamilyCircleRepository(SupabaseService.client);
});

final familyCircleControllerProvider = AsyncNotifierProvider<FamilyCircleController, FamilyCircleState>(
  () => FamilyCircleController(),
);

abstract class FamilyCircleState {}

class FamilyCircleUnauthenticated extends FamilyCircleState {}

class FamilyCircleNoCircle extends FamilyCircleState {}

class FamilyCircleInCircle extends FamilyCircleState {
  final CircleModel circle;
  final List<UserProfile> members;

  FamilyCircleInCircle(this.circle, this.members);
}

class FamilyCircleController extends AsyncNotifier<FamilyCircleState> {
  StreamSubscription<List<UserProfile>>? _membersSubscription;

  @override
  Future<FamilyCircleState> build() async {
    ref.onDispose(() {
      _membersSubscription?.cancel();
      locationService.stopTracking();
    });

    final session = SupabaseService.client.auth.currentSession;
    if (session == null) {
      return FamilyCircleUnauthenticated();
    }

    final repo = ref.read(familyCircleRepositoryProvider);
    try {
      final circle = await repo.fetchMyCircle();
      if (circle == null) {
        return FamilyCircleNoCircle();
      }

      _listenToMembers(circle.id);
      locationService.startTracking(circle.id);
      
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('active_circle_id', circle.id);
      
      return FamilyCircleInCircle(circle, []);
    } catch (e) {
      return FamilyCircleNoCircle();
    }
  }

  void _listenToMembers(String circleId) {
    _membersSubscription?.cancel();
    final repo = ref.read(familyCircleRepositoryProvider);
    _membersSubscription = repo.streamCircleMembers(circleId).listen((members) {
      final currentState = state.value;
      if (currentState is FamilyCircleInCircle) {
        state = AsyncData(FamilyCircleInCircle(currentState.circle, members));
      } else {
        // Fallback if state hasn't caught up
        repo.fetchMyCircle().then((circle) {
          if (circle != null) {
            state = AsyncData(FamilyCircleInCircle(circle, members));
          }
        });
      }
    });
  }

  Future<void> createCircle(String name) async {
    state = const AsyncLoading();
    final repo = ref.read(familyCircleRepositoryProvider);
    try {
      final circle = await repo.createCircle(name);
      _listenToMembers(circle.id);
      locationService.startTracking(circle.id);
      
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('active_circle_id', circle.id);
      
      state = AsyncData(FamilyCircleInCircle(circle, []));
    } catch (e, st) {
      state = AsyncError(e, st);
    }
  }

  Future<void> joinCircle(String inviteCode) async {
    state = const AsyncLoading();
    final repo = ref.read(familyCircleRepositoryProvider);
    try {
      final circle = await repo.joinCircle(inviteCode);
      _listenToMembers(circle.id);
      locationService.startTracking(circle.id);
      
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('active_circle_id', circle.id);
      
      state = AsyncData(FamilyCircleInCircle(circle, []));
    } catch (e, st) {
      state = AsyncError(e, st);
    }
  }
}
