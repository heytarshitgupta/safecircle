import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/location_repository.dart';
import '../../data/models/member_location_model.dart';
import '../../../family_circle/presentation/controllers/family_circle_controller.dart';
import '../../../journey/data/safe_zone_repository.dart';
import '../../../journey/data/models/safe_zone_model.dart';

import '../../../journey/services/geofence_service.dart';
import 'package:geolocator/geolocator.dart';
import '../../data/safe_haven_service.dart';

final safeHavenServiceProvider = Provider((ref) => SafeHavenService());

/// Holds the currently active turn-by-turn safe rescue route to render on map
class ActiveSafeRouteNotifier extends Notifier<SafeRouteResult?> {
  @override
  SafeRouteResult? build() => null;

  void setRoute(SafeRouteResult? route) => state = route;
  void clear() => state = null;
}

final activeSafeRouteProvider =
    NotifierProvider<ActiveSafeRouteNotifier, SafeRouteResult?>(
  ActiveSafeRouteNotifier.new,
);

/// Provider to fetch nearest havens dynamically for any position
final dynamicSafeHavensProvider = FutureProvider.family<List<SafeHaven>, Position>((ref, pos) async {
  final service = ref.read(safeHavenServiceProvider);
  return await service.getNearestHavens(pos);
});

final locationRepositoryProvider = Provider<LocationRepository>((ref) {
  return LocationRepository();
});

// A stream provider that depends on the family circle state.
// If the user is in a circle, it streams the locations for that circle.
final familyLocationsProvider = StreamProvider<List<MemberLocationModel>>((ref) {
  final familyState = ref.watch(familyCircleControllerProvider);

  return familyState.maybeWhen(
    data: (state) {
      if (state is FamilyCircleInCircle) {
        final repo = ref.read(locationRepositoryProvider);
        return repo.streamCircleLocations(state.circle.id);
      }
      return Stream.value([]);
    },
    orElse: () => Stream.value([]),
  );
});

final safeZoneRepositoryProvider = Provider((ref) => SafeZoneRepository());

final safeZonesProvider = FutureProvider<List<SafeZoneModel>>((ref) async {
  final familyState = ref.watch(familyCircleControllerProvider).value;
  if (familyState is FamilyCircleInCircle) {
    final zones = await ref.read(safeZoneRepositoryProvider).fetchCircleSafeZones(familyState.circle.id);
    
    // Sync geofences when zones are loaded
    await GeofenceService.syncSafeZones(familyState.circle.id, zones);
    
    return zones;
  }
  return [];
});
