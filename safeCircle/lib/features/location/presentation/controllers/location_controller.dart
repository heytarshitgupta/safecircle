import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/location_repository.dart';
import '../../data/models/member_location_model.dart';
import '../../../family_circle/presentation/controllers/family_circle_controller.dart';
import '../../../journey/data/safe_zone_repository.dart';
import '../../../journey/data/models/safe_zone_model.dart';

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
    return ref.read(safeZoneRepositoryProvider).fetchCircleSafeZones(familyState.circle.id);
  }
  return [];
});
