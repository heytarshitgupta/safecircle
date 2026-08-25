import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:battery_plus/battery_plus.dart';
import '../../../core/services/supabase_service.dart';
import '../../journey/data/geofence_service.dart';
import '../../journey/data/safe_zone_repository.dart';
import '../../journey/data/models/safe_zone_model.dart';

/// Tracking mode controls GPS accuracy and ping frequency.
enum _TrackingMode {
  /// Idle: low-power, large distance filter, no pings to location_pings.
  idle,

  /// Active journey: high accuracy, frequent updates, writes to location_pings.
  journey,
}

class LocationService {
  final Battery _battery = Battery();
  final SafeZoneRepository _safeZoneRepo = SafeZoneRepository();

  StreamSubscription<Position>? _positionStream;
  String? _activeCircleId;
  String? _activeJourneyId;
  _TrackingMode _mode = _TrackingMode.idle;

  List<SafeZoneModel> _cachedSafeZones = [];
  Position? _lastLoggedPosition;
  DateTime? _lastLoggedTime;

  // ── Public API ────────────────────────────────────────────────────────────

  /// Start location tracking at idle (low-power) accuracy.
  /// Call this once when the user enters their circle (e.g. after login).
  Future<void> startTracking(String circleId) async {
    _activeCircleId = circleId;
    _mode = _TrackingMode.idle;

    if (!await _ensurePermission()) return;

    try {
      _cachedSafeZones = await _safeZoneRepo.fetchCircleSafeZones(circleId);
    } catch (e) {
      debugPrint('Failed to load safe zones: $e');
    }

    await _restartStream();
  }

  /// Upgrade to high-accuracy journey tracking and tag pings with [journeyId].
  /// Call immediately after a journey row is created in Supabase.
  Future<void> startJourneyTracking(String journeyId) async {
    _activeJourneyId = journeyId;
    _mode = _TrackingMode.journey;
    // Reset ping throttle so we log a ping immediately at journey start.
    _lastLoggedPosition = null;
    _lastLoggedTime = null;
    await _restartStream();
    debugPrint('[LocationService] Switched to JOURNEY mode — journeyId: $journeyId');
  }

  /// Revert to idle low-power tracking.
  /// Call immediately after the journey is marked completed/cancelled.
  Future<void> stopJourneyTracking() async {
    _activeJourneyId = null;
    _mode = _TrackingMode.idle;
    _lastLoggedPosition = null;
    _lastLoggedTime = null;
    await _restartStream();
    debugPrint('[LocationService] Reverted to IDLE mode.');
  }

  /// Fully stop tracking (e.g. on sign-out).
  Future<void> stopTracking() async {
    await _positionStream?.cancel();
    _positionStream = null;
    _activeCircleId = null;
    _activeJourneyId = null;
    _mode = _TrackingMode.idle;
    _lastLoggedPosition = null;
    _lastLoggedTime = null;
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  Future<bool> _ensurePermission() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      debugPrint('[LocationService] Location services are disabled.');
      return false;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      debugPrint('[LocationService] Location permission denied.');
      return false;
    }
    return true;
  }

  Future<void> _restartStream() async {
    await _positionStream?.cancel();
    _positionStream = null;

    final int batteryLevel = await _battery.batteryLevel;
    final bool isLowBattery = batteryLevel < 20;

    LocationSettings locationSettings;

    final isJourney = _mode == _TrackingMode.journey;

    LocationAccuracy accuracy = isJourney ? LocationAccuracy.high : LocationAccuracy.medium;
    int distanceFilter = isJourney ? 30 : (isLowBattery ? 100 : 50);



    if (defaultTargetPlatform == TargetPlatform.android) {
      locationSettings = AndroidSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
        forceLocationManager: false,
        intervalDuration: const Duration(seconds: 10),
        foregroundNotificationConfig: isJourney
            ? const ForegroundNotificationConfig(
                notificationText: "SafeCircle is tracking your journey",
                notificationTitle: "Journey Active",
                enableWakeLock: true,
              )
            : null,
      );
    } else if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      locationSettings = AppleSettings(
        accuracy: accuracy,
        activityType: ActivityType.fitness,
        distanceFilter: distanceFilter,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: isJourney,
        allowBackgroundLocationUpdates: isJourney,
      );
    } else {
      locationSettings = LocationSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
      );
    }

    _positionStream = Geolocator.getPositionStream(
      locationSettings: locationSettings,
    ).listen((Position position) async {
      await _processPosition(position);
    });
  }

  Future<void> _processPosition(Position position) async {
    if (_activeCircleId == null) return;
    final userId = SupabaseService.client.auth.currentUser?.id;
    if (userId == null) return;

    // Security: drop mocked locations.
    if (position.isMocked) {
      debugPrint('[LocationService] Mock location detected — dropping payload.');
      return;
    }

    try {
      final batteryLevel = await _battery.batteryLevel;
      final batteryState = await _battery.batteryState;
      final isCharging = batteryState == BatteryState.charging ||
          batteryState == BatteryState.full;

      // Always update the current-position row (realtime source for family map).
      await SupabaseService.client.from('member_locations').upsert({
        'user_id': userId,
        'circle_id': _activeCircleId,
        'latitude': position.latitude,
        'longitude': position.longitude,
        'heading': position.heading,
        'speed': position.speed,
        'battery_level': batteryLevel,
        'is_charging': isCharging,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });

      // Throttle logic: log a breadcrumb if ≥30 m moved OR ≥60 s elapsed.
      bool shouldLog = false;
      if (_lastLoggedPosition == null || _lastLoggedTime == null) {
        shouldLog = true;
      } else {
        final distance = Geolocator.distanceBetween(
          _lastLoggedPosition!.latitude,
          _lastLoggedPosition!.longitude,
          position.latitude,
          position.longitude,
        );
        final elapsed = DateTime.now().difference(_lastLoggedTime!);
        shouldLog = distance >= 30.0 || elapsed.inSeconds >= 60;
      }

      if (shouldLog) {
        if (_mode == _TrackingMode.journey && _activeJourneyId != null) {
          // Journey mode → write to location_pings (tagged with journey ID).
          await SupabaseService.client.from('location_pings').insert({
            'user_id': userId,
            'circle_id': _activeCircleId,
            'active_journey_id': _activeJourneyId,
            'latitude': position.latitude,
            'longitude': position.longitude,
            'battery_level': batteryLevel,
            'recorded_at': DateTime.now().toUtc().toIso8601String(),
          });
        } else {
          // Idle mode → write to location_pings without journey ID (history).
          await SupabaseService.client.from('location_pings').insert({
            'user_id': userId,
            'circle_id': _activeCircleId,
            'active_journey_id': null,
            'latitude': position.latitude,
            'longitude': position.longitude,
            'battery_level': batteryLevel,
            'recorded_at': DateTime.now().toUtc().toIso8601String(),
          });
        }
        _lastLoggedPosition = position;
        _lastLoggedTime = DateTime.now();
      }

      // Geofence checks (safe zone entry/exit).
      geofenceService.checkGeofences(position, _cachedSafeZones);

      debugPrint(
          '[LocationService] [${_mode.name}] ${position.latitude.toStringAsFixed(5)}, ${position.longitude.toStringAsFixed(5)}');
    } catch (e) {
      debugPrint('[LocationService] Error uploading position: $e');
    }
  }
}

// Singleton used across the app.
final locationService = LocationService();
