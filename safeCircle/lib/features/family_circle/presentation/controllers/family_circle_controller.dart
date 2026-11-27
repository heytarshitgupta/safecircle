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

      locationService.startTracking(circle.id);
      _listenToMembers(circle);
      return FamilyCircleInCircle(circle, []);
    } catch (e) {
      return FamilyCircleNoCircle();
    }
  }

  void _listenToMembers(CircleModel circle) {
    _membersSubscription?.cancel();
    final repo = ref.read(familyCircleRepositoryProvider);
    _membersSubscription = repo.streamCircleMembers(circle.id).listen(
      (members) {
        state = AsyncData(FamilyCircleInCircle(circle, members));
      },
      onError: (err) {
        // Log stream error gracefully without crashing the UI
      },
    );
  }

  Future<void> createCircle(String name, {String? phoneNumber}) async {
    state = const AsyncLoading();
    final repo = ref.read(familyCircleRepositoryProvider);
    try {
      final circle = await repo.createCircle(name, phoneNumber: phoneNumber);
      locationService.startTracking(circle.id);
      state = AsyncData(FamilyCircleInCircle(circle, []));
      _listenToMembers(circle);
    } catch (e, st) {
      state = AsyncError(e, st);
    }
  }

  Future<void> joinCircle(String inviteCode, {String? phoneNumber}) async {
    state = const AsyncLoading();
    final repo = ref.read(familyCircleRepositoryProvider);
    try {
      final circle = await repo.joinCircle(inviteCode, phoneNumber: phoneNumber);
      locationService.startTracking(circle.id);
      state = AsyncData(FamilyCircleInCircle(circle, []));
      _listenToMembers(circle);
    } catch (e, st) {
      state = AsyncError(e, st);
    }
  }

  void resetToNoCircle() {
    state = AsyncData(FamilyCircleNoCircle());
  }

  Future<void> deleteCircle(String circleId) async {
    state = const AsyncLoading();
    final repo = ref.read(familyCircleRepositoryProvider);
    try {
      _membersSubscription?.cancel();
      _membersSubscription = null;
      locationService.stopTracking();
      await repo.deleteCircle(circleId);
      state = AsyncData(FamilyCircleNoCircle());
    } catch (e, st) {
      state = AsyncError(e, st);
    }
  }
}
