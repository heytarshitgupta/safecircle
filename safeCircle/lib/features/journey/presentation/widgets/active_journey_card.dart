import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import '../../data/journey_repository.dart';
import '../../data/models/active_journey_model.dart';
import '../../services/safe_transit_ai_service.dart';
import '../../../../features/location/data/location_service.dart';
import '../../../../features/location/presentation/controllers/location_controller.dart';
import '../../../../features/sos/presentation/screens/sos_trigger_screen.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/app_bounce.dart';

final journeyRepositoryProvider = Provider((ref) => JourneyRepository());

final activeJourneyProvider = StreamProvider<ActiveJourneyModel?>((ref) {
  final repo = ref.watch(journeyRepositoryProvider);
  return repo.streamMyActiveJourney();
});

// ─────────────────────────────────────────────────────────────────────────────
// Design tokens (Aligned with AppTheme Slate System)
// ─────────────────────────────────────────────────────────────────────────────
const _bgCard = AppTheme.surfaceDark;
const _accentBlue = AppTheme.accentBlue;
const _accentGreen = AppTheme.safeGreen;
const _accentAmber = AppTheme.warningAmber;
const _accentRed = AppTheme.emergencyRed;
const _borderSubtle = AppTheme.cardBorder;
const _accentLime = AppTheme.accentLime;

class ActiveJourneyCard extends ConsumerStatefulWidget {
  const ActiveJourneyCard({super.key});

  @override
  ConsumerState<ActiveJourneyCard> createState() => _ActiveJourneyCardState();
}

class _ActiveJourneyCardState extends ConsumerState<ActiveJourneyCard> {
  Timer? _ticker;
  String? _lastKnownJourneyId;
  bool _isSyncingTracking = false;

  final SafeTransitAiService _aiService = SafeTransitAiService();

  double? _initialPlannedDistKm;
  double _distanceTraveledKm = 0.0;
  int _idleMinutes = 0;
  DateTime? _lastMoveTime;
  Position? _anchorPos;
  bool _userConfirmedSafe = false;

  @override
  void initState() {
    super.initState();
    _aiService.initialize();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        _updateTelemetry();
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _updateTelemetry() {
    final currentPos = locationService.currentPosition;
    if (currentPos != null) {
      if (_anchorPos == null) {
        _anchorPos = currentPos;
        _lastMoveTime = DateTime.now();
        return;
      }

      final movedMeters = Geolocator.distanceBetween(
        _anchorPos!.latitude,
        _anchorPos!.longitude,
        currentPos.latitude,
        currentPos.longitude,
      );

      // Noise filter: indoor GPS jitter is typically 5-15 meters.
      // Only record travel if moved >= 25 meters with reasonable accuracy.
      if (movedMeters >= 25.0 && currentPos.accuracy <= 40.0) {
        _distanceTraveledKm += (movedMeters / 1000.0);
        _anchorPos = currentPos;
        _lastMoveTime = DateTime.now();
        _idleMinutes = 0;
        _userConfirmedSafe = false;
      } else {
        if (_lastMoveTime != null) {
          _idleMinutes = DateTime.now().difference(_lastMoveTime!).inMinutes;
        } else {
          _lastMoveTime = DateTime.now();
        }
      }
    }
  }

  Future<void> _syncTrackingMode(ActiveJourneyModel? journey) async {
    if (_isSyncingTracking) return;
    if (journey != null && (journey.isActive || journey.isOverdue)) {
      if (_lastKnownJourneyId != journey.id) {
        _lastKnownJourneyId = journey.id;
        _isSyncingTracking = true;
        _distanceTraveledKm = 0.0;
        _idleMinutes = 0;
        _lastMoveTime = DateTime.now();
        _initialPlannedDistKm = null;
        _userConfirmedSafe = false;

        try {
          await locationService.startJourneyTracking(journey.id, circleId: journey.circleId);
          Position? pos = locationService.currentPosition;
          pos ??= await Geolocator.getLastKnownPosition();
          if (pos != null) {
            _anchorPos = pos;
            final meters = Geolocator.distanceBetween(
              pos.latitude,
              pos.longitude,
              journey.destinationLat,
              journey.destinationLng,
            );
            _initialPlannedDistKm = max(0.5, meters / 1000.0);
          }
        } finally {
          _isSyncingTracking = false;
        }
      }
    } else {
      if (_lastKnownJourneyId != null) {
        _lastKnownJourneyId = null;
        _isSyncingTracking = true;
        _initialPlannedDistKm = null;
        _anchorPos = null;
        try {
          await locationService.stopJourneyTracking();
        } finally {
          _isSyncingTracking = false;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final journeyAsync = ref.watch(activeJourneyProvider);

    return journeyAsync.when(
      data: (journey) {
        _syncTrackingMode(journey);
        if (journey == null || (!journey.isActive && !journey.isOverdue)) {
          return const SizedBox.shrink();
        }

        final durationLeft = journey.expectedArrivalTime.difference(DateTime.now());
        final isOverdue = durationLeft.isNegative;
        final overdueMins = isOverdue ? durationLeft.inMinutes.abs() : 0;

        // Perform live AI assessment based on real-time GPS telemetry
        final currentPos = locationService.currentPosition;

        // Planned journey distance from navigation route or starting straight-line
        final safeRoute = ref.watch(activeSafeRouteProvider);
        double plannedDist = 10.0;
        if (safeRoute != null && safeRoute.distanceMeters > 0) {
          final routeKm = safeRoute.distanceMeters / 1000.0;
          plannedDist = routeKm;
          _initialPlannedDistKm ??= routeKm;
        } else if (_initialPlannedDistKm != null && _initialPlannedDistKm! > 0) {
          plannedDist = _initialPlannedDistKm!;
        } else if (currentPos != null) {
          final straightDist = Geolocator.distanceBetween(
            currentPos.latitude,
            currentPos.longitude,
            journey.destinationLat,
            journey.destinationLng,
          ) / 1000.0;
          plannedDist = max(0.5, straightDist);
          _initialPlannedDistKm = plannedDist;
        }

        // Live speed with jitter noise gate
        double speed = 0.0;
        if (currentPos != null) {
          final bool goodFix = currentPos.accuracy <= 35.0;
          if (currentPos.speed >= 1.2 && goodFix) {
            speed = currentPos.speed * 3.6;
          } else if (_distanceTraveledKm > 0.05 && _lastMoveTime != null) {
            final secsSinceMove = DateTime.now().difference(_lastMoveTime!).inSeconds;
            if (secsSinceMove < 45) {
              final elapsedHours = max(1, DateTime.now().difference(journey.createdAt).inSeconds) / 3600.0;
              speed = min(75.0, _distanceTraveledKm / elapsedHours);
            }
          }
        }

        // Remaining distance to destination
        double remainingDistKm = plannedDist;
        if (currentPos != null) {
          remainingDistKm = Geolocator.distanceBetween(
            currentPos.latitude,
            currentPos.longitude,
            journey.destinationLat,
            journey.destinationLng,
          ) / 1000.0;
        }

        final totalTripProjected = _distanceTraveledKm + remainingDistKm;
        final liveDeviationKm = max(0.0, totalTripProjected - plannedDist);
        double actualDist = plannedDist + liveDeviationKm;
        int effectiveIdle = max(_idleMinutes, overdueMins > 10 ? overdueMins : 0);

        String dynamicRoadType = 'Urban';
        if (speed > 55) {
          dynamicRoadType = 'Highway';
        } else if (speed < 15 && (DateTime.now().hour >= 22 || DateTime.now().hour < 5)) {
          dynamicRoadType = 'Rural';
        }

        final assessment = _aiService.assessJourneyTelemetry(
          plannedDistanceKm: plannedDist,
          actualDistanceKm: actualDist,
          currentSpeedKmph: speed,
          idleMinutes: effectiveIdle,
          areaType: dynamicRoadType,
        );

        final bool isStoppageAlert = assessment.isStoppageAnomaly && !_userConfirmedSafe;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final isThreat = isStoppageAlert || assessment.isCriticalDivergence || isOverdue;

        Color statusColor = _accentGreen;
        IconData statusIcon = Icons.shield_rounded;
        String statusPillText = 'RideCheck Active';

        if (isOverdue) {
          statusColor = _accentRed;
          statusIcon = Icons.timer_off_rounded;
          statusPillText = 'Overdue';
        } else if (isStoppageAlert) {
          statusColor = _accentAmber;
          statusIcon = Icons.pause_circle_rounded;
          statusPillText = 'Halt (${effectiveIdle}m)';
        } else if (assessment.isCriticalDivergence) {
          statusColor = _accentRed;
          statusIcon = Icons.alt_route_rounded;
          statusPillText = 'Off-Route';
        } else if (assessment.isCaution) {
          statusColor = _accentBlue;
          statusIcon = Icons.traffic_rounded;
          statusPillText = 'Paused';
        }

        final cardColor = isThreat
            ? (isDark ? const Color(0xFF261219) : const Color(0xFFFFF1F2))
            : (isDark ? const Color(0xFF1E293B) : Colors.white);
        final borderColor = isThreat
            ? _accentRed
            : (assessment.isCaution
                ? _accentAmber
                : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)));
        final titleTextColor = isDark ? Colors.white : const Color(0xFF0F172A);
        final subTextColor = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
        final countdownColor = isOverdue
            ? _accentRed
            : (isDark ? _accentLime : const Color(0xFF059669));

        final total = max(0.1, plannedDist);
        final progress = (1.0 - (remainingDistKm / total)).clamp(0.05, 1.0);

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: borderColor, width: isThreat ? 1.8 : 1.2),
              boxShadow: [
                BoxShadow(
                  color: isThreat
                      ? _accentRed.withValues(alpha: 0.25)
                      : (isDark ? Colors.black.withValues(alpha: 0.3) : const Color(0x14000000)),
                  blurRadius: 14,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // ── Row 1: Destination & RideCheck Status Badge ─────────────
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: statusColor.withValues(alpha: 0.7),
                            blurRadius: 6,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isOverdue ? '⚠️ Overdue — not arrived yet' : '🗺️ Heading to ${journey.destinationName}',
                        style: TextStyle(
                          color: titleTextColor,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    // RideCheck Telemetry info pill
                    AppBounce(
                      scaleFactor: 0.94,
                      onTap: () => _openRideCheckInfoSheet(context, assessment, speed, effectiveIdle, dynamicRoadType, isDark),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: statusColor.withValues(alpha: 0.5)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(statusIcon, color: statusColor, size: 12),
                            const SizedBox(width: 4),
                            Text(
                              statusPillText,
                              style: TextStyle(
                                color: statusColor,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(width: 3),
                            Icon(Icons.info_outline_rounded, color: subTextColor, size: 11),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 8),

                // ── Row 2: ETA & Distance Remaining ────────────────────────
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Row(
                      children: [
                        Text(
                          isOverdue ? 'Late by ' : 'Arriving in ',
                          style: TextStyle(
                            color: subTextColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          _formatDuration(durationLeft.abs()),
                          style: TextStyle(
                            color: countdownColor,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    Text(
                      '${remainingDistKm.toStringAsFixed(1)} km left',
                      style: TextStyle(
                        color: subTextColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 6),

                // ── Row 3: Slim Route Progress Bar ─────────────────────────
                Stack(
                  children: [
                    Container(
                      height: 4,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    FractionallySizedBox(
                      widthFactor: progress,
                      child: Container(
                        height: 4,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: isThreat
                                ? [const Color(0xFFFF4757), const Color(0xFFDC2626)]
                                : [const Color(0xFF3B82F6), const Color(0xFF10B981)],
                          ),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ],
                ),

                // ── Stoppage Safety Check Prompt (Only if halted >5m) ──────
                if (isStoppageAlert) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppTheme.warningAmber.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.warningAmber.withValues(alpha: 0.5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.shield_outlined, color: AppTheme.warningAmber, size: 16),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'RideCheck: Stationary for ${effectiveIdle}m. Are you safe?',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: AppBounce(
                                scaleFactor: 0.95,
                                onTap: () {
                                  setState(() {
                                    _userConfirmedSafe = true;
                                    _idleMinutes = 0;
                                    _lastMoveTime = DateTime.now();
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                  decoration: BoxDecoration(
                                    color: AppTheme.safeGreen,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  alignment: Alignment.center,
                                  child: const Text(
                                    '✓ I am Safe',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: AppBounce(
                                scaleFactor: 0.95,
                                onTap: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(builder: (_) => const SosTriggerScreen()),
                                  );
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                  decoration: BoxDecoration(
                                    color: AppTheme.emergencyRed,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  alignment: Alignment.center,
                                  child: const Text(
                                    '🚨 Emergency SOS',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],

                // ── Overdue / Critical Divergence Emergency Alert Banner ───
                if (isOverdue || assessment.isCriticalDivergence) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: _accentRed.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: _accentRed.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.warning_amber_rounded, color: _accentRed, size: 14),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            isOverdue
                                ? 'Arrival time exceeded. Confirm safe arrival!'
                                : 'Vehicle divergent from destination.',
                            style: const TextStyle(color: Colors.white, fontSize: 11),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        InkWell(
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => const SosTriggerScreen()),
                            );
                          },
                          child: const Text(
                            'SOS →',
                            style: TextStyle(
                              color: _accentRed,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 10),

                // ── Row 4: Primary "I Arrived Safely" Action Button ────────
                SizedBox(
                  width: double.infinity,
                  child: AppBounce(
                    scaleFactor: 0.98,
                    onTap: () async {
                      ref.read(activeSafeRouteProvider.notifier).clear();
                      await ref.read(journeyRepositoryProvider).completeJourney(journey.id);
                      await locationService.stopJourneyTracking();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: _accentGreen,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: _accentGreen.withValues(alpha: 0.3),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.check_circle_rounded, color: Colors.white, size: 17),
                          SizedBox(width: 6),
                          Text(
                            'I Arrived Safely',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, e) => const SizedBox.shrink(),
    );
  }

  /// Clean, professional RideCheck info bottom sheet — Supports Light & Dark Themes
  void _openRideCheckInfoSheet(
    BuildContext context,
    SafeTransitAssessment assessment,
    double speed,
    int effectiveIdle,
    String dynamicRoadType,
    bool isDark,
  ) {
    final sheetBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final gridBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final gridBorder = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final subColor = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final valColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final infoBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFEFF6FF);
    final infoBorder = isDark ? const Color(0xFF334155) : const Color(0xFFBFDBFE);
    final infoText = isDark ? const Color(0xFF94A3B8) : const Color(0xFF1E40AF);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: sheetBg,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: gridBorder, width: 1.2),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white24 : Colors.black12,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.safeGreen.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.shield_rounded, color: AppTheme.safeGreen, size: 22),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'RideCheck Telemetry Guard',
                        style: TextStyle(
                          color: titleColor,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Autonomous In-Transit Protection',
                        style: TextStyle(
                          color: subColor,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                assessment.statusDescription,
                style: TextStyle(
                  color: subColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 16),
              // Real-time telemetry summary grid
              Container(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                decoration: BoxDecoration(
                  color: gridBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: gridBorder),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _telemetryTile(
                      'Current Speed',
                      '${speed.toStringAsFixed(0)} km/h',
                      valColor,
                      subColor,
                    ),
                    _telemetryTile(
                      'Halt Duration',
                      '${effectiveIdle}m',
                      effectiveIdle >= 5 ? _accentAmber : valColor,
                      subColor,
                    ),
                    _telemetryTile(
                      'Corridor',
                      dynamicRoadType,
                      valColor,
                      subColor,
                    ),
                    _telemetryTile(
                      'ML Model',
                      'DBRA24',
                      _accentGreen,
                      subColor,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: infoBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: infoBorder),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline_rounded, color: AppTheme.accentBlue, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'RideCheck monitors your transit pattern using the Kaggle DBRA24 model. If an unexpected halt (>5m) occurs away from your destination, a discreet safety check is initiated.',
                        style: TextStyle(
                          color: infoText,
                          fontSize: 11,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _telemetryTile(String label, String value, Color valueColor, Color labelColor) {
    return Column(
      children: [
        Text(label, style: TextStyle(color: labelColor, fontSize: 10, fontWeight: FontWeight.w500)),
        const SizedBox(height: 3),
        Text(
          value,
          style: TextStyle(
            color: valueColor,
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  String _formatDuration(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final m = two(d.inMinutes.remainder(60));
    final s = two(d.inSeconds.remainder(60));
    if (d.inHours > 0) return '${d.inHours}:$m:$s';
    return '$m:$s';
  }
}
