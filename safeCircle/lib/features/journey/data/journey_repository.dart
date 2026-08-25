import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../../../core/services/supabase_service.dart';
import 'models/active_journey_model.dart';

// Notification IDs — chosen to avoid collision with SOS guard (888).
const _kJourneyTrackingNotifId = 700;
const _kJourneyOverdueNotifId = 701;

class JourneyRepository {
  final SupabaseClient _supabase = SupabaseService.client;
  final FlutterLocalNotificationsPlugin _notif = FlutterLocalNotificationsPlugin();

  Timer? _countdownTimer;

  static final JourneyRepository _instance = JourneyRepository._internal();
  factory JourneyRepository() => _instance;

  JourneyRepository._internal() {
    _initNotifications();
  }

  Future<void> _initNotifications() async {
    // Create the journey tracking channel once.
    const channel = AndroidNotificationChannel(
      'journey_tracking',
      'Journey Tracking',
      description: 'Persistent indicator while a journey is active.',
      importance: Importance.low, // low = silent but persistent in status bar
      playSound: false,
      enableVibration: false,
      showBadge: false,
    );
    await _notif
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);

    const alertChannel = AndroidNotificationChannel(
      'journey_alerts',
      'Journey Alerts',
      description: 'High priority alerts when you fail to check-in on time.',
      importance: Importance.high,
      playSound: true,
      enableVibration: true,
    );
    await _notif
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(alertChannel);

    await _notif.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
  }

  // ── Stream ────────────────────────────────────────────────────────────────

  Stream<ActiveJourneyModel?> streamMyActiveJourney() {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return Stream.value(null);

    return _supabase
        .from('active_journeys')
        .stream(primaryKey: ['id'])
        .eq('user_id', userId)
        .map((data) {
          final active = data.where((d) => d['status'] == 'active' || d['status'] == 'overdue').toList();
          if (active.isEmpty) return null;
          // Return most recent active journey.
          active.sort((a, b) => (b['created_at'] as String).compareTo(a['created_at'] as String));
          return ActiveJourneyModel.fromJson(active.first);
        });
  }

  // ── Start ─────────────────────────────────────────────────────────────────

  Future<ActiveJourneyModel> startJourney({
    required String circleId,
    required String destinationName,
    required double destinationLat,
    required double destinationLng,
    required DateTime expectedArrivalTime,
  }) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('Not authenticated');

    final response = await _supabase.from('active_journeys').insert({
      'user_id': userId,
      'circle_id': circleId,
      'destination_name': destinationName,
      'destination_lat': destinationLat,
      'destination_lng': destinationLng,
      'expected_arrival_time': expectedArrivalTime.toUtc().toIso8601String(),
      'status': 'active',
    }).select().single();

    final journey = ActiveJourneyModel.fromJson(response);
    _startOverdueMonitor(journey);
    await _showTrackingNotification(journey);
    return journey;
  }

  // ── End ───────────────────────────────────────────────────────────────────

  Future<void> completeJourney(String journeyId) async {
    _countdownTimer?.cancel();
    await _supabase.from('active_journeys').update({
      'status': 'completed',
      'completed_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', journeyId);
    await _cancelTrackingNotification();
  }

  // ── Notifications ─────────────────────────────────────────────────────────

  /// Shows a persistent, silent status-bar notification while a journey is active.
  Future<void> _showTrackingNotification(ActiveJourneyModel journey) async {
    await _notif.show(
      id: _kJourneyTrackingNotifId,
      title: '🗺️ Journey Active — heading to ${journey.destinationName}',
      body: 'ETA ${_formatTime(journey.expectedArrivalTime)} · SafeCircle is tracking your route.',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'journey_tracking',
          'Journey Tracking',
          importance: Importance.low,
          priority: Priority.low,
          ongoing: true,
          autoCancel: false,
          showWhen: false,
          playSound: false,
          enableVibration: false,
        ),
      ),
    );
  }

  Future<void> _cancelTrackingNotification() async {
    await _notif.cancel(id: _kJourneyTrackingNotifId);
  }

  // ── Overdue monitor ───────────────────────────────────────────────────────

  void _startOverdueMonitor(ActiveJourneyModel journey) {
    _countdownTimer?.cancel();
    final durationUntilOverdue = journey.expectedArrivalTime.difference(DateTime.now());
    if (durationUntilOverdue.isNegative) {
      _triggerOverdueAlert(journey);
      return;
    }
    _countdownTimer = Timer(durationUntilOverdue, () => _triggerOverdueAlert(journey));
  }

  Future<void> _triggerOverdueAlert(ActiveJourneyModel journey) async {
    try {
      await _supabase
          .from('active_journeys')
          .update({'status': 'overdue'})
          .eq('id', journey.id)
          .eq('status', 'active');
    } catch (e) {
      debugPrint('[JourneyRepository] Failed to mark journey overdue: $e');
    }

    await _notif.show(
      id: _kJourneyOverdueNotifId,
      title: '⚠️ Journey Overdue!',
      body: 'You have not arrived at ${journey.destinationName}. Your family has been alerted.',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'journey_alerts',
          'Journey Alerts',
          importance: Importance.high,
          priority: Priority.high,
          color: Color(0xFFEF4444),
          playSound: true,
          enableVibration: true,
        ),
      ),
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}
