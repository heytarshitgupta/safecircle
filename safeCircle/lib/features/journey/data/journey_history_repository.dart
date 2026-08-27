import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../../../core/services/supabase_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Data models
// ─────────────────────────────────────────────────────────────────────────────

class LocationPing {
  final String id;
  final double latitude;
  final double longitude;
  final int batteryLevel;
  final DateTime recordedAt;
  final String? activeJourneyId;

  const LocationPing({
    required this.id,
    required this.latitude,
    required this.longitude,
    required this.batteryLevel,
    required this.recordedAt,
    this.activeJourneyId,
  });

  factory LocationPing.fromJson(Map<String, dynamic> json) {
    return LocationPing(
      id: json['id'] as String,
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      batteryLevel: (json['battery_level'] as num?)?.toInt() ?? 100,
      recordedAt: DateTime.parse(json['recorded_at'] as String).toLocal(),
      activeJourneyId: json['active_journey_id'] as String?,
    );
  }

  LatLng get latLng => LatLng(latitude, longitude);
}

class DayJourneySummary {
  final String journeyId;
  final String destinationName;
  final DateTime startedAt;
  final DateTime expectedArrival;
  final String status;       // 'active' | 'completed' | 'overdue'
  final DateTime? completedAt;
  final double distanceMeters;
  final List<LatLng> pingPath;

  const DayJourneySummary({
    required this.journeyId,
    required this.destinationName,
    required this.startedAt,
    required this.expectedArrival,
    required this.status,
    this.completedAt,
    required this.distanceMeters,
    required this.pingPath,
  });

  String get arrivalStatusLabel {
    if (status == 'completed' && completedAt != null) {
      return completedAt!.isAfter(expectedArrival) ? 'Arrived late' : 'On time';
    }
    if (status == 'overdue') return 'Overdue';
    if (status == 'active') return 'In progress';
    return status;
  }

  bool get wasOnTime =>
      status == 'completed' &&
      completedAt != null &&
      !completedAt!.isAfter(expectedArrival);
}

class DayStats {
  final double totalDistanceMeters;
  final int journeyCount;
  final Duration timeOnMove;
  final Duration timeStationary;

  const DayStats({
    required this.totalDistanceMeters,
    required this.journeyCount,
    required this.timeOnMove,
    required this.timeStationary,
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// Repository
// ─────────────────────────────────────────────────────────────────────────────

class JourneyHistoryRepository {
  // Threshold: if consecutive pings are less than this apart, treat as
  // "stationary" for time-on-move calculation.
  static const _movementThresholdMeters = 15.0;

  // ── Public API ────────────────────────────────────────────────────────────

  Future<List<LocationPing>> fetchDayPings(
    String userId,
    String circleId,
    DateTime date,
  ) async {
    // Use local midnight → next local midnight (exclusive) so no pings near
    // end of day are missed due to millisecond rounding.
    final start = DateTime(date.year, date.month, date.day)
        .toUtc()
        .toIso8601String();
    final end = DateTime(date.year, date.month, date.day + 1)
        .toUtc()
        .toIso8601String(); // exclusive upper bound — use .lt below

    final response = await SupabaseService.client
        .from('location_pings')
        .select('id, latitude, longitude, battery_level, recorded_at, active_journey_id')
        .eq('user_id', userId)
        .eq('circle_id', circleId)
        .gte('recorded_at', start)
        .lt('recorded_at', end)   // exclusive: < next midnight
        .order('recorded_at', ascending: true);

    return (response as List).map((r) => LocationPing.fromJson(r)).toList();
  }

  Future<List<DayJourneySummary>> fetchDayJourneys(
    String userId,
    String circleId,
    DateTime date,
    List<LocationPing> pings,
  ) async {
    final start = DateTime(date.year, date.month, date.day)
        .toUtc()
        .toIso8601String();
    final end = DateTime(date.year, date.month, date.day + 1)
        .toUtc()
        .toIso8601String(); // exclusive upper bound

    final response = await SupabaseService.client
        .from('active_journeys')
        .select(
          'id, destination_name, expected_arrival_time, status, created_at, completed_at',
        )
        .eq('user_id', userId)
        .eq('circle_id', circleId)
        .gte('created_at', start)
        .lt('created_at', end)   // exclusive: < next midnight
        .order('created_at', ascending: true);

    final journeys = <DayJourneySummary>[];
    for (final row in response as List) {
      final journeyId = row['id'] as String;

      // Collect pings that belong to this journey.
      final journeyPings = pings
          .where((p) => p.activeJourneyId == journeyId)
          .toList();

      final path = journeyPings.map((p) => p.latLng).toList();
      final dist = _totalDistanceMeters(journeyPings);

      journeys.add(DayJourneySummary(
        journeyId: journeyId,
        destinationName: row['destination_name'] as String,
        startedAt: DateTime.parse(row['created_at'] as String).toLocal(),
        expectedArrival:
            DateTime.parse(row['expected_arrival_time'] as String).toLocal(),
        status: row['status'] as String,
        completedAt: row['completed_at'] != null
            ? DateTime.parse(row['completed_at'] as String).toLocal()
            : null,
        distanceMeters: dist,
        pingPath: path,
      ));
    }
    return journeys;
  }

  DayStats computeDayStats(List<LocationPing> pings, int journeyCount) {
    final totalDist = _totalDistanceMeters(pings);

    Duration onMove = Duration.zero;
    Duration stationary = Duration.zero;

    for (int i = 1; i < pings.length; i++) {
      final gap = pings[i].recordedAt.difference(pings[i - 1].recordedAt);
      final dist = _distanceBetween(pings[i - 1], pings[i]);
      if (dist >= _movementThresholdMeters) {
        onMove += gap;
      } else {
        stationary += gap;
      }
    }

    return DayStats(
      totalDistanceMeters: totalDist,
      journeyCount: journeyCount,
      timeOnMove: onMove,
      timeStationary: stationary,
    );
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  double _totalDistanceMeters(List<LocationPing> pings) {
    double total = 0.0;
    for (int i = 1; i < pings.length; i++) {
      total += _distanceBetween(pings[i - 1], pings[i]);
    }
    return total;
  }

  double _distanceBetween(LocationPing a, LocationPing b) {
    const r = 6371000.0; // Earth radius in metres
    final lat1 = a.latitude * math.pi / 180;
    final lat2 = b.latitude * math.pi / 180;
    final dLat = (b.latitude - a.latitude) * math.pi / 180;
    final dLon = (b.longitude - a.longitude) * math.pi / 180;
    final x = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return r * 2 * math.atan2(math.sqrt(x), math.sqrt(1 - x));
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Timeline Models & Fetching
// ─────────────────────────────────────────────────────────────────────────────

enum TimelineEventType {
  journeyStarted,
  journeyCompleted,
  journeyOverdue,
  safeZoneEntered,
  safeZoneExited,
  sosTriggered,
  sosResolved,
}

class TimelineEvent {
  final DateTime timestamp;
  final TimelineEventType type;
  final String title;
  final String? subtitle;

  TimelineEvent({
    required this.timestamp,
    required this.type,
    required this.title,
    this.subtitle,
  });
}

extension TimelineEventFetch on JourneyHistoryRepository {
  Future<List<TimelineEvent>> fetchDayTimeline(
    String userId,
    String circleId,
    DateTime date,
  ) async {
    final start = DateTime(date.year, date.month, date.day).toUtc().toIso8601String();
    final end = DateTime(date.year, date.month, date.day + 1).toUtc().toIso8601String();

    final client = SupabaseService.client;
    final List<TimelineEvent> events = [];

    // 1. Fetch Safe Zone Events
    try {
      final szResponse = await client
          .from('safe_zone_events')
          .select('event_type, occurred_at, safe_zones(name)')
          .eq('user_id', userId)
          .eq('circle_id', circleId)
          .gte('occurred_at', start)
          .lt('occurred_at', end);

      for (final row in szResponse as List) {
        final zoneName = (row['safe_zones'] as Map?)?['name'] as String? ?? 'Safe Zone';
        final isEntry = row['event_type'] == 'entered';
        events.add(TimelineEvent(
          timestamp: DateTime.parse(row['occurred_at']).toLocal(),
          type: isEntry ? TimelineEventType.safeZoneEntered : TimelineEventType.safeZoneExited,
          title: isEntry ? 'Arrived at $zoneName' : 'Left $zoneName',
        ));
      }
    } catch (_) {}

    // 2. Fetch Active Journeys (starts and completions)
    try {
      final ajResponse = await client
          .from('active_journeys')
          .select('destination_name, status, created_at, completed_at, expected_arrival_time')
          .eq('user_id', userId)
          .eq('circle_id', circleId)
          .gte('created_at', start)
          .lt('created_at', end);

      for (final row in ajResponse as List) {
        final dest = row['destination_name'] as String;
        final startDt = DateTime.parse(row['created_at']).toLocal();
        final status = row['status'] as String;
        
        events.add(TimelineEvent(
          timestamp: startDt,
          type: TimelineEventType.journeyStarted,
          title: 'Journey started',
          subtitle: 'Heading to $dest',
        ));

        if (row['completed_at'] != null) {
          final endDt = DateTime.parse(row['completed_at']).toLocal();
          events.add(TimelineEvent(
            timestamp: endDt,
            type: status == 'overdue' ? TimelineEventType.journeyOverdue : TimelineEventType.journeyCompleted,
            title: status == 'overdue' ? 'Journey overdue' : 'Arrived safely',
            subtitle: 'Destination: $dest',
          ));
        }
      }
    } catch (_) {}

    // 3. Fetch SOS Events
    try {
      final sosResponse = await client
          .from('sos_events')
          .select('created_at, resolved_at')
          .eq('user_id', userId)
          .eq('circle_id', circleId)
          .gte('created_at', start)
          .lt('created_at', end);

      for (final row in sosResponse as List) {
        final startDt = DateTime.parse(row['created_at']).toLocal();
        events.add(TimelineEvent(
          timestamp: startDt,
          type: TimelineEventType.sosTriggered,
          title: 'SOS Triggered',
          subtitle: 'Emergency alert sent to circle',
        ));

        if (row['resolved_at'] != null) {
          final endDt = DateTime.parse(row['resolved_at']).toLocal();
          events.add(TimelineEvent(
            timestamp: endDt,
            type: TimelineEventType.sosResolved,
            title: 'SOS Resolved',
            subtitle: 'Marked as safe',
          ));
        }
      }
    } catch (_) {}

    // Sort chronologically (oldest to newest) or descending. Let's do descending (newest first).
    events.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    
    return events;
  }
}

final journeyHistoryRepositoryProvider =
    Provider((ref) => JourneyHistoryRepository());
