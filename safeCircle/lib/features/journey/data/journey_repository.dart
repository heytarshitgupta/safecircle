import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  StreamSubscription? _supabaseStreamSub;

  final StreamController<ActiveJourneyModel?> _journeyController =
      StreamController<ActiveJourneyModel?>.broadcast();
  ActiveJourneyModel? _cachedJourney;

  ActiveJourneyModel? get currentJourney => _cachedJourney;

  static final JourneyRepository _instance = JourneyRepository._internal();
  factory JourneyRepository() => _instance;

  JourneyRepository._internal() {
    _initNotifications();
    _initLocalJourney();
  }

  Future<void> _initLocalJourney() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedStr = prefs.getString('active_journey_data');
      if (savedStr != null) {
        final data = jsonDecode(savedStr) as Map<String, dynamic>;
        final journey = ActiveJourneyModel.fromJson(data);
        if (journey.isActive || journey.isOverdue) {
          _cachedJourney = journey;
          _journeyController.add(journey);
          _startOverdueMonitor(journey);
        } else {
          await prefs.remove('active_journey_data');
        }
      }
    } catch (e) {
      debugPrint('[JourneyRepository] Failed to load persisted journey: $e');
    }

    _listenToSupabaseJourneys();
  }

  void _listenToSupabaseJourneys() {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) return;

    try {
      _supabaseStreamSub?.cancel();
      _supabaseStreamSub = _supabase
          .from('active_journeys')
          .stream(primaryKey: ['id'])
          .eq('user_id', userId)
          .listen(
        (data) {
          final active = data
              .where((d) => d['status'] == 'active' || d['status'] == 'overdue')
              .toList();
          if (active.isEmpty) {
            // Only clear cached if cached journey was from Supabase (not an offline/local-only journey)
            if (_cachedJourney != null && !_cachedJourney!.id.startsWith('jny_local_')) {
              _cachedJourney = null;
              _clearPersistedJourney();
              _journeyController.add(null);
            }
          } else {
            active.sort((a, b) =>
                (b['created_at'] as String).compareTo(a['created_at'] as String));
            final journey = ActiveJourneyModel.fromJson(active.first);
            _cachedJourney = journey;
            _persistJourney(journey);
            _journeyController.add(journey);
          }
        },
        onError: (err) {
          debugPrint('[JourneyRepository] Supabase stream notice: $err');
        },
      );
    } catch (e) {
      debugPrint('[JourneyRepository] Supabase stream init notice: $e');
    }
  }

  Future<void> _persistJourney(ActiveJourneyModel journey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('active_journey_data', jsonEncode(journey.toJson()));
    } catch (e) {
      debugPrint('[JourneyRepository] Save journey to prefs error: $e');
    }
  }

  Future<void> _clearPersistedJourney() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('active_journey_data');
    } catch (e) {
      debugPrint('[JourneyRepository] Clear journey prefs error: $e');
    }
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

  Stream<ActiveJourneyModel?> streamMyActiveJourney() async* {
    yield _cachedJourney;
    yield* _journeyController.stream;
  }

  // ── Start ─────────────────────────────────────────────────────────────────

  Future<ActiveJourneyModel> startJourney({
    required String circleId,
    required String destinationName,
    required double destinationLat,
    required double destinationLng,
    required DateTime expectedArrivalTime,
  }) async {
    final userId = _supabase.auth.currentUser?.id ?? 'local_user';
    final fallbackId = 'jny_local_${DateTime.now().millisecondsSinceEpoch}';

    ActiveJourneyModel journey = ActiveJourneyModel(
      id: fallbackId,
      userId: userId,
      circleId: circleId,
      destinationName: destinationName,
      destinationLat: destinationLat,
      destinationLng: destinationLng,
      expectedArrivalTime: expectedArrivalTime,
      status: 'active',
      createdAt: DateTime.now(),
    );

    // Try Supabase insert if logged in
    if (_supabase.auth.currentUser != null) {
      try {
        final Map<String, dynamic> insertPayload = {
          'user_id': _supabase.auth.currentUser!.id,
          'destination_name': destinationName,
          'destination_lat': destinationLat,
          'destination_lng': destinationLng,
          'expected_arrival_time': expectedArrivalTime.toUtc().toIso8601String(),
          'status': 'active',
        };

        // Only include circle_id if it's a valid UUID
        final isUuid = RegExp(
          r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
        ).hasMatch(circleId);

        if (isUuid) {
          insertPayload['circle_id'] = circleId;
        }

        final response = await _supabase
            .from('active_journeys')
            .insert(insertPayload)
            .select()
            .maybeSingle();

        if (response != null) {
          journey = ActiveJourneyModel.fromJson(response);
        }
      } catch (e) {
        debugPrint('[JourneyRepository] Supabase active_journeys insert error: $e');
        // Continue with local journey model seamlessly
      }
    }

    _cachedJourney = journey;
    await _persistJourney(journey);
    _journeyController.add(journey);

    _startOverdueMonitor(journey);
    try {
      await _showTrackingNotification(journey);
    } catch (e) {
      debugPrint('[JourneyRepository] Notification display error: $e');
    }

    return journey;
  }

  // ── End ───────────────────────────────────────────────────────────────────

  Future<void> completeJourney(String journeyId) async {
    _countdownTimer?.cancel();
    _cachedJourney = null;
    await _clearPersistedJourney();
    _journeyController.add(null);

    try {
      await _supabase.from('active_journeys').update({
        'status': 'completed',
        'completed_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', journeyId);
    } catch (e) {
      debugPrint('[JourneyRepository] Supabase completeJourney error: $e');
    }

    try {
      await _cancelTrackingNotification();
    } catch (_) {}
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
