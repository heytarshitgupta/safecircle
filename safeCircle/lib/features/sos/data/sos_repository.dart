import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/services/supabase_service.dart';
import 'models/sos_event_model.dart';
import 'dart:async';
import 'package:geolocator/geolocator.dart';
import 'package:battery_plus/battery_plus.dart';

class SosRepository {
  Future<SosEventModel?> triggerSos(String circleId, String activationSource) async {
    final userId = SupabaseService.client.auth.currentUser?.id;
    if (userId == null) return null;

    double? lat;
    double? lng;
    try {
      Position? position = await Geolocator.getLastKnownPosition();
      if (position == null) {
        position = await Geolocator.getCurrentPosition(timeLimit: const Duration(seconds: 3));
      }
      lat = position.latitude;
      lng = position.longitude;
    } catch (_) {}

    int? batteryLevel;
    try {
      batteryLevel = await Battery().batteryLevel;
    } catch (_) {}

    final response = await SupabaseService.client.from('sos_events').insert({
      'user_id': userId,
      'circle_id': circleId,
      'activation_source': activationSource,
      if (lat != null) 'latitude': lat,
      if (lng != null) 'longitude': lng,
      if (batteryLevel != null) 'battery_level': batteryLevel,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    }).select().maybeSingle();

    if (lat != null && lng != null) {
      try {
        await SupabaseService.client.from('member_locations').upsert({
          'user_id': userId,
          'circle_id': circleId,
          'latitude': lat,
          'longitude': lng,
          'battery_level': batteryLevel ?? 100,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }, onConflict: 'user_id');
      } catch (_) {}
    }

    if (response == null) return null;
    return SosEventModel.fromJson(response);
  }

  static final Set<String> _locallyResolvedEvents = {};

  Future<void> resolveSos(String eventId) async {
    final userId = SupabaseService.client.auth.currentUser?.id;
    if (userId == null) return;

    _locallyResolvedEvents.add(eventId);

    try {
      await SupabaseService.client.from('sos_events').update({
        'resolved_at': DateTime.now().toUtc().toIso8601String(),
        'resolved_by': userId,
      }).eq('id', eventId);
    } catch (e) {
      print('Mock resolving due to Supabase error: $e');
    }
  }

  Stream<List<SosEventModel>> getActiveSosEventsStream(String circleId) {
    // Return events from the last 24 hours for the given circle
    // We must respect the sos_notify_scope preference of the user who triggered the SOS.
    return SupabaseService.client
        .from('sos_events')
        .stream(primaryKey: ['id'])
        .eq('circle_id', circleId)
        .order('created_at', ascending: false)
        .asyncMap((maps) async {
          final yesterday = DateTime.now().subtract(const Duration(hours: 24)).toUtc();
          final events = maps
            .map((map) => SosEventModel.fromJson(map))
            .where((event) => event.createdAt.toUtc().isAfter(yesterday) && event.resolvedAt == null && !_locallyResolvedEvents.contains(event.id))
            .toList();
          
          if (events.isEmpty) return [];

          final currentUserId = SupabaseService.client.auth.currentUser?.id;
          if (currentUserId == null) return [];

          // Fetch profiles of all users who triggered these SOS events to check their scope
          final triggeringUserIds = events.map((e) => e.userId).toSet().toList();
          final profilesResponse = await SupabaseService.client
              .from('profiles')
              .select('id, sos_notify_scope')
              .inFilter('id', triggeringUserIds);
          
          final Map<String, String> scopes = {};
          for (var p in profilesResponse) {
            scopes[p['id'] as String] = p['sos_notify_scope'] as String? ?? 'all_circle';
          }

          // Also check trusted contacts for 'trusted_only' scope
          final trustedContactsResponse = await SupabaseService.client
              .from('trusted_contacts')
              .select('owner_user_id')
              .eq('trusted_user_id', currentUserId);
          
          final trustedBy = (trustedContactsResponse as List).map((row) => row['owner_user_id'] as String).toSet();

          // Filter events
          return events.where((event) {
            if (event.userId == currentUserId) return true; // Can always see own SOS
            final scope = scopes[event.userId] ?? 'all_circle';
            if (scope == 'all_circle') return true;
            return trustedBy.contains(event.userId);
          }).toList();
        });
  }
}

final sosRepositoryProvider = Provider((ref) => SosRepository());
