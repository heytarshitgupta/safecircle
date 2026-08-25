import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/services/supabase_service.dart';
import 'models/member_location_model.dart';
import '../../../../shared/models/user_profile.dart';

class LocationRepository {
  final SupabaseClient _supabase = SupabaseService.client;

  Stream<List<MemberLocationModel>> streamCircleLocations(String circleId) {
    return _supabase
        .from('member_locations')
        .stream(primaryKey: ['user_id'])
        .eq('circle_id', circleId)
        .asyncMap((locationsData) async {
          if (locationsData.isEmpty) return [];

          final userIds = locationsData.map((l) => l['user_id'] as String).toList();
          
          // Fetch profiles to enrich the location data
          final profilesResponse = await _supabase
              .from('profiles')
              .select()
              .inFilter('id', userIds);

          final profilesMap = {
            for (var p in profilesResponse) 
              p['id'] as String: UserProfile.fromJson(p)
          };

          return locationsData.map((loc) {
            final userId = loc['user_id'] as String;
            final baseModel = MemberLocationModel.fromJson(loc);
            
            // Inject profile if it exists
            return baseModel.copyWith(profile: profilesMap[userId]);
          }).toList();
        });
  }
}
