import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'models/safe_zone_model.dart';
import '../../../main.dart';
import '../../../core/services/supabase_service.dart';
import 'models/active_journey_model.dart';
import 'journey_repository.dart';

class GeofenceService {
  final FlutterLocalNotificationsPlugin _notificationsPlugin = FlutterLocalNotificationsPlugin();
  
  // Track which zones the user is currently inside to detect entry/exit events
  final Set<String> _insideZones = {};

  GeofenceService() {
    _initNotifications();
  }

  Future<void> _initNotifications() async {
    const androidInitSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInitSettings);
    await _notificationsPlugin.initialize(settings: initSettings);
  }

  void checkGeofences(Position position, List<SafeZoneModel> safeZones) {
    for (final zone in safeZones) {
      final distance = Geolocator.distanceBetween(
        position.latitude, position.longitude,
        zone.latitude, zone.longitude,
      );

      final isInsideNow = distance <= zone.radiusMeters;
      final wasInsideBefore = _insideZones.contains(zone.id);

      if (isInsideNow && !wasInsideBefore) {
        // ENTERED ZONE
        _insideZones.add(zone.id);
        _triggerGeofenceAlert('Entered Safe Zone', 'You have arrived at ${zone.name}.');
        _checkAndCompleteActiveJourney(zone);
        _logGeofenceEvent(zone, 'entered');
      } else if (!isInsideNow && wasInsideBefore) {
        // EXITED ZONE
        _insideZones.remove(zone.id);
        _triggerGeofenceAlert('Left Safe Zone', 'You have left ${zone.name}.');
        _logGeofenceEvent(zone, 'exited');
      }
    }
  }

  Future<void> _checkAndCompleteActiveJourney(SafeZoneModel zone) async {
    try {
      final userId = SupabaseService.client.auth.currentUser?.id;
      if (userId == null) return;
      
      final response = await SupabaseService.client
          .from('active_journeys')
          .select()
          .eq('user_id', userId)
          .eq('status', 'active');
          
      if (response.isNotEmpty) {
        final journey = ActiveJourneyModel.fromJson(response.first);
        if (journey.destinationName == zone.name) {
           await JourneyRepository().completeJourney(journey.id);
           
           rootScaffoldMessengerKey.currentState?.showSnackBar(
              SnackBar(
                content: Text('Welcome to ${zone.name}! Journey auto-completed.'),
                backgroundColor: Colors.green,
                behavior: SnackBarBehavior.floating,
              ),
           );
        }
      }
    } catch (e) {
      // ignore
    }
  }

  Future<void> _logGeofenceEvent(SafeZoneModel zone, String eventType) async {
    try {
      final userId = SupabaseService.client.auth.currentUser?.id;
      if (userId == null) return;
      await SupabaseService.client.from('geofence_events').insert({
        'user_id': userId,
        'circle_id': zone.circleId,
        'zone_id': zone.id,
        'event_type': eventType,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (e) {
      // ignore
    }
  }

  Future<void> _triggerGeofenceAlert(String title, String body) async {
    const androidDetails = AndroidNotificationDetails(
      'geofence_alerts',
      'Safe Zone Alerts',
      channelDescription: 'Notifications when entering or leaving a Safe Zone',
      importance: Importance.high,
      priority: Priority.high,
      playSound: false,
      enableVibration: true,
    );
    const notificationDetails = NotificationDetails(android: androidDetails);
    
    await _notificationsPlugin.show(
      id: DateTime.now().millisecondsSinceEpoch % 100000, // random ID
      title: title,
      body: body,
      notificationDetails: notificationDetails,
    );
  }
}

// Global instance for the location service to use
final geofenceService = GeofenceService();
