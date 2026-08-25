import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/services/supabase_service.dart';
import 'models/safe_zone_model.dart';

class SafeZoneRepository {
  final SupabaseClient _supabase = SupabaseService.client;

  Future<List<SafeZoneModel>> fetchCircleSafeZones(String circleId) async {
    final response = await _supabase
        .from('safe_zones')
        .select()
        .eq('circle_id', circleId)
        .order('created_at', ascending: false);

    return (response as List<dynamic>)
        .map((json) => SafeZoneModel.fromJson(json))
        .toList();
  }

  Future<SafeZoneModel> addSafeZone({
    required String circleId,
    required String name,
    required double latitude,
    required double longitude,
    required double radiusMeters,
  }) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('Not authenticated');

    final response = await _supabase.from('safe_zones').insert({
      'circle_id': circleId,
      'created_by': userId,
      'name': name,
      'latitude': latitude,
      'longitude': longitude,
      'radius_meters': radiusMeters,
    }).select().single();

    return SafeZoneModel.fromJson(response);
  }

  Future<void> deleteSafeZone(String id) async {
    await _supabase.from('safe_zones').delete().eq('id', id);
  }
}
