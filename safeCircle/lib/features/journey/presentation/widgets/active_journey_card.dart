import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/journey_repository.dart';
import '../../data/models/active_journey_model.dart';
import '../../../../features/location/data/location_service.dart';

final journeyRepositoryProvider = Provider((ref) => JourneyRepository());

final activeJourneyProvider = StreamProvider<ActiveJourneyModel?>((ref) {
  final repo = ref.watch(journeyRepositoryProvider);
  return repo.streamMyActiveJourney();
});

// ─────────────────────────────────────────────────────────────────────────────
// Design tokens (kept consistent with FamilyMapScreen)
// ─────────────────────────────────────────────────────────────────────────────
const _bgCard = Color(0xFF1A2640);
const _accentBlue = Color(0xFF3B82F6);
const _accentGreen = Color(0xFF22C55E);
const _accentRed = Color(0xFFEF4444);

class ActiveJourneyCard extends ConsumerStatefulWidget {
  const ActiveJourneyCard({super.key});

  @override
  ConsumerState<ActiveJourneyCard> createState() => _ActiveJourneyCardState();
}

class _ActiveJourneyCardState extends ConsumerState<ActiveJourneyCard> {
  Timer? _ticker;
  String? _lastKnownJourneyId;
  bool _isSyncingTracking = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _syncTrackingMode(ActiveJourneyModel? journey) async {
    if (_isSyncingTracking) return;
    if (journey != null && (journey.isActive || journey.isOverdue)) {
      if (_lastKnownJourneyId != journey.id) {
        _lastKnownJourneyId = journey.id;
        _isSyncingTracking = true;
        try {
          await locationService.startJourneyTracking(journey.id);
        } finally {
          _isSyncingTracking = false;
        }
      }
    } else {
      if (_lastKnownJourneyId != null) {
        _lastKnownJourneyId = null;
        _isSyncingTracking = true;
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

        final cardColor = isOverdue ? const Color(0xFF3B0000) : _bgCard;
        final borderColor = isOverdue ? _accentRed : _accentBlue;
        final glowColor = isOverdue ? _accentRed : _accentBlue;
        final countdownColor = isOverdue ? _accentRed : _accentBlue;

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Container(
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: borderColor.withValues(alpha: 0.7), width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: glowColor.withValues(alpha: 0.25),
                  blurRadius: 20,
                  spreadRadius: 0,
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // ── Header ───────────────────────────────────────────────
                  Row(
                    children: [
                      // Animated status dot
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: isOverdue ? _accentRed : _accentGreen,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: (isOverdue ? _accentRed : _accentGreen).withValues(alpha: 0.6),
                              blurRadius: 8,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isOverdue ? '⚠️ Overdue — not arrived yet' : '🗺️ Heading to ${journey.destinationName}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 10),

                  // ── Countdown display ────────────────────────────────────
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        Text(
                          isOverdue ? 'Late by' : 'Arriving in',
                          style: const TextStyle(color: Colors.white54, fontSize: 11, letterSpacing: 1.0),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _formatDuration(durationLeft.abs()),
                          style: TextStyle(
                            color: countdownColor,
                            fontSize: 34,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 3,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  // ── Arrived safely button ────────────────────────────────
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                      label: const Text(
                        'I Arrived Safely',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _accentGreen,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        elevation: 0,
                      ),
                      onPressed: () async {
                        await ref.read(journeyRepositoryProvider).completeJourney(journey.id);
                        await locationService.stopJourneyTracking();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, e) => const SizedBox.shrink(),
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
