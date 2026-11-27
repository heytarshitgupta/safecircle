import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../family_circle/presentation/controllers/family_circle_controller.dart';
import '../../data/sos_repository.dart';
import '../screens/sos_trigger_screen.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/app_bounce.dart';

class CrashImpactDialog extends ConsumerStatefulWidget {
  final double gForce;
  final bool isVehicleCollision;

  const CrashImpactDialog({
    super.key,
    required this.gForce,
    this.isVehicleCollision = false,
  });

  @override
  ConsumerState<CrashImpactDialog> createState() => _CrashImpactDialogState();
}

class _CrashImpactDialogState extends ConsumerState<CrashImpactDialog>
    with SingleTickerProviderStateMixin {
  int _secondsRemaining = 15;
  Timer? _countdownTimer;
  late AnimationController _pulseController;
  bool _isDispatching = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..repeat(reverse: true);

    _startCountdown();
  }

  void _startCountdown() {
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();

      if (_secondsRemaining > 1) {
        setState(() => _secondsRemaining--);
      } else {
        _countdownTimer?.cancel();
        _autoDispatchSos();
      }
    });
  }

  Future<void> _autoDispatchSos() async {
    if (_isDispatching) return;
    setState(() => _isDispatching = true);

    try {
      final circleState = ref.read(familyCircleControllerProvider).value;
      if (circleState is FamilyCircleInCircle) {
        final source = widget.isVehicleCollision
            ? 'automated_vehicle_collision_${widget.gForce.toStringAsFixed(1)}g'
            : 'automated_hard_fall_${widget.gForce.toStringAsFixed(1)}g';
        await SosRepository().triggerSos(circleState.circle.id, source);
      }
    } catch (_) {}

    if (mounted) {
      Navigator.of(context).pop();
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const SosTriggerScreen()),
      );
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final alertRed = AppTheme.emergencyRed;

    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: AppTheme.surfaceDark,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: alertRed, width: 1.8),
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Pulsing Warning Icon
              ScaleTransition(
                scale: Tween<double>(begin: 0.9, end: 1.15).animate(_pulseController),
                child: Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: alertRed.withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                    border: Border.all(color: alertRed, width: 1.8),
                  ),
                  child: Icon(
                    widget.isVehicleCollision
                        ? Icons.car_crash_rounded
                        : Icons.personal_injury_rounded,
                    color: alertRed,
                    size: 42,
                  ),
                ),
              ),
              const SizedBox(height: 18),

              Text(
                widget.isVehicleCollision
                    ? '💥 High-G Impact Detected!'
                    : '⚠️ Severe Fall / Impact Detected!',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),

              Text(
                'Sensor detected sudden ${widget.gForce.toStringAsFixed(1)}G impact force.\nTriggering emergency SOS to your circle in:',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),

              // Giant Countdown display
              Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: alertRed, width: 2.5),
                  color: alertRed.withValues(alpha: 0.15),
                ),
                alignment: Alignment.center,
                child: Text(
                  '$_secondsRemaining',
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 44,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(height: 24),

              // "I am OK" vs "Send SOS Now" buttons
              Row(
                children: [
                  Expanded(
                    child: AppBounce(
                      scaleFactor: 0.95,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          side: const BorderSide(color: AppTheme.safeGreen, width: 1.5),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () {
                          _countdownTimer?.cancel();
                          Navigator.of(context).pop();
                        },
                        child: const Text(
                          'I am OK',
                          style: TextStyle(
                            color: AppTheme.safeGreen,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AppBounce(
                      scaleFactor: 0.95,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: alertRed,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        onPressed: _autoDispatchSos,
                        child: const Text(
                          'SOS Now',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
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
      ),
    );
  }
}
