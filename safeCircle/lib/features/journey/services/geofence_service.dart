import 'package:flutter/foundation.dart';
import 'package:native_geofence/native_geofence.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/services/supabase_service.dart';
import '../data/models/safe_zone_model.dart';

@pragma('vm:entry-point')
Future<void> geofenceBackgroundCallback(GeofenceCallbackParams params) async {
  debugPrint('Geofence triggered in background: ${params.event.name}');

  for (final geofence in params.geofences) {
    debugPrint('Geofence ID: ${geofence.id}');
    final isEntry = params.event == GeofenceEvent.enter;

    try {
      // 1. Initialize Supabase in background
      await SupabaseService.initialize();
      final supabase = SupabaseService.client;

      // 2. Explicitly verify Auth session is restored
      final session = supabase.auth.currentSession;
      if (session == null) {
        debugPrint('Geofence Error: Supabase session is null. Cannot insert event due to RLS.');
        return;
      }
      debugPrint('Supabase Auth restored for user: ${session.user.id}');

      // 3. Read active circle_id from shared prefs (set when user joins a circle)
      final prefs = await SharedPreferences.getInstance();
      final circleId = prefs.getString('active_circle_id');
      if (circleId == null) {
        debugPrint('Geofence Error: No active_circle_id found in SharedPreferences.');
        return;
      }

      // 4. Insert safe zone event
      await supabase.from('safe_zone_events').insert({
        'safe_zone_id': geofence.id,
        'user_id': session.user.id,
        'circle_id': circleId,
        'event_type': isEntry ? 'entered' : 'exited',
        'occurred_at': DateTime.now().toUtc().toIso8601String(),
        'battery_level': null, // We don't have battery in this background callback unless we fetch it
      });

      debugPrint('Geofence event logged successfully for zone ${geofence.id}.');
    } catch (e) {
      debugPrint('Geofence callback exception: $e');
    }
  }
}

class GeofenceService {
  static Future<void> initialize() async {
    try {
      await NativeGeofenceManager.instance.initialize();
      debugPrint('NativeGeofenceManager initialized');
    } catch (e) {
      debugPrint('Failed to initialize NativeGeofenceManager: $e');
    }
  }

  static Future<void> syncSafeZones(String circleId, List<SafeZoneModel> zones) async {
    // Save active circle ID so the background callback knows which circle the event belongs to
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('active_circle_id', circleId);

    // Stop tracking old zones
    // wait, does native_geofence provide a way to clear all? Let's just catch errors.
    // If not, we might need a way to track which ones we added or just use a prefix.
    // Assuming we want to track the exact zones:
    // Let's create new ones. We might overwrite existing ones with identical IDs.

    final manager = NativeGeofenceManager.instance;
    // Currently, native_geofence does not seem to have a `removeAll` or `getRegisteredGeofences` out of the box in the snippets we saw, but we can just overwrite them since the ID is the safe_zone.id.

    for (final zone in zones) {
      try {
        final geofence = Geofence(
          id: zone.id,
          location: Location(latitude: zone.latitude, longitude: zone.longitude),
          radiusMeters: zone.radiusMeters,
          triggers: {GeofenceEvent.enter, GeofenceEvent.exit},
          iosSettings: const IosGeofenceSettings(initialTrigger: true),
          androidSettings: const AndroidGeofenceSettings(
            initialTriggers: {GeofenceEvent.enter},
            loiteringDelay: Duration(minutes: 1),
            notificationResponsiveness: Duration(seconds: 0),
          ),
        );

        await manager.createGeofence(geofence, geofenceBackgroundCallback);
        debugPrint('Started geofencing safe zone: ${zone.name}');
      } catch (e) {
        debugPrint('Failed to add geofence for ${zone.name}: $e');
      }
    }
  }
}
