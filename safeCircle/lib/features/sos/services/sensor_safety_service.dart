import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

enum ImpactSeverity {
  hardFall,
  vehicleCrash,
}

class SensorSafetyService {
  static final SensorSafetyService _instance = SensorSafetyService._internal();
  factory SensorSafetyService() => _instance;
  SensorSafetyService._internal();

  StreamSubscription<AccelerometerEvent>? _accelSub;

  // Callbacks
  Function(ImpactSeverity severity, double gForce)? onImpactDetected;
  VoidCallback? onShakeDetected;

  // State trackers
  DateTime _lastImpactAlertTime = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastShakeAlertTime = DateTime.fromMillisecondsSinceEpoch(0);

  // Free-fall tracking: requires sustained weightlessness (< 0.48G for >= 4 samples = 80ms)
  int _consecutiveFreeFallCount = 0;
  DateTime? _lastConfirmedFreeFallTime;

  // Low-pass filter for gravity isolation (alpha = 0.94 at 50Hz)
  double _gravityX = 0.0;
  double _gravityY = 9.80665;
  double _gravityZ = 0.0;
  bool _gravityInitialized = false;

  // Shake detection: 3 continuous distinct strokes
  int _shakeCount = 0;
  int _lastShakePeakMs = 0;

  bool _isListening = false;
  bool get isListening => _isListening;

  /// Start monitoring phone sensors for Crash/Fall impacts and Shake-to-SOS
  void startListening({
    Function(ImpactSeverity severity, double gForce)? onImpact,
    VoidCallback? onShake,
  }) {
    if (onImpact != null) onImpactDetected = onImpact;
    if (onShake != null) onShakeDetected = onShake;

    if (_isListening) return;
    _isListening = true;

    try {
      // 50 Hz sampling (20 ms interval)
      _accelSub = accelerometerEventStream(
        samplingPeriod: const Duration(milliseconds: 20),
      ).listen(
        _handleAccelerometerSample,
        onError: (err) => debugPrint('[SensorSafetyService] Accelerometer error: $err'),
      );
      debugPrint('[SensorSafetyService] High-frequency (50Hz) accelerometer monitoring active.');
    } catch (e) {
      debugPrint('[SensorSafetyService] Failed to start accelerometer: $e');
    }
  }

  void _handleAccelerometerSample(AccelerometerEvent event) {
    final now = DateTime.now();

    // ─────────────────────────────────────────────────────────────────────────
    // 1. Crash & Hard Fall / Impact Detection (Physics-Based Dual-Phase)
    // ─────────────────────────────────────────────────────────────────────────
    // Resultant 3-axis raw acceleration vector magnitude (m/s^2)
    final double rawMag = sqrt(event.x * event.x + event.y * event.y + event.z * event.z);
    final double gForce = rawMag / 9.80665;

    // Phase A: Airborne Weightlessness Detection (< 0.48G in mid-air)
    // Must be weightless for at least 4 consecutive samples (80ms).
    // A hand shake CANNOT be weightless for 80ms because muscular force is continuously applied.
    // However, any dropped phone easily experiences 150-300ms of near-zero gravity.
    if (gForce < 0.48) {
      _consecutiveFreeFallCount++;
      if (_consecutiveFreeFallCount >= 4) {
        _lastConfirmedFreeFallTime = now;
      }
    } else {
      _consecutiveFreeFallCount = 0;
    }

    final bool hadRecentConfirmedFreeFall = _lastConfirmedFreeFallTime != null &&
        now.difference(_lastConfirmedFreeFallTime!).inMilliseconds <= 1000;

    // Cooldown of 4 seconds between impact alerts
    if (now.difference(_lastImpactAlertTime).inSeconds > 4) {
      if (gForce >= 5.5) {
        // High-G severe collision (violent vehicle crash >= 5.5G)
        _lastImpactAlertTime = now;
        _lastConfirmedFreeFallTime = null;
        debugPrint('[SensorSafetyService] 💥 Violent Collision detected: ${gForce.toStringAsFixed(2)}G');
        onImpactDetected?.call(ImpactSeverity.vehicleCrash, gForce);
      } else if (hadRecentConfirmedFreeFall && gForce >= 1.25) {
        // Phone Drop / Fall Confirmed:
        // Phone fell through air (sustained weightlessness < 0.48G for >= 80ms) and landed on bed/cushion/floor >= 1.25G.
        _lastImpactAlertTime = now;
        _lastConfirmedFreeFallTime = null;
        debugPrint('[SensorSafetyService] ⚠️ Phone Drop Confirmed: ${gForce.toStringAsFixed(2)}G (hadConfirmedFreeFall: true)');
        onImpactDetected?.call(ImpactSeverity.hardFall, gForce);
      }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // 2. Shake-to-SOS Detection (Gravity-Free Linear Acceleration)
    // ─────────────────────────────────────────────────────────────────────────
    // Low-pass filter for gravity isolation (alpha = 0.94)
    if (!_gravityInitialized) {
      _gravityX = event.x;
      _gravityY = event.y;
      _gravityZ = event.z;
      _gravityInitialized = true;
    } else {
      const double alpha = 0.94;
      _gravityX = alpha * _gravityX + (1.0 - alpha) * event.x;
      _gravityY = alpha * _gravityY + (1.0 - alpha) * event.y;
      _gravityZ = alpha * _gravityZ + (1.0 - alpha) * event.z;
    }

    // Dynamic linear acceleration with static gravity removed
    final double linX = event.x - _gravityX;
    final double linY = event.y - _gravityY;
    final double linZ = event.z - _gravityZ;
    final double linearMag = sqrt(linX * linX + linY * linY + linZ * linZ);

    final int nowMs = now.millisecondsSinceEpoch;

    // Shaking threshold: dynamic movement >= 9.5 m/s^2 (~1G of hand thrust)
    if (linearMag >= 9.5) {
      // Debounce: must be at least 150ms since last peak stroke (human shake cadence is ~250-400ms)
      if (nowMs - _lastShakePeakMs >= 150) {
        // If within 1100ms of previous stroke, increment sequence
        if (nowMs - _lastShakePeakMs <= 1100) {
          _shakeCount++;
        } else {
          // First stroke of a new shake sequence
          _shakeCount = 1;
        }
        _lastShakePeakMs = nowMs;

        debugPrint('[SensorSafetyService] 📳 Shake stroke: $_shakeCount / 3 (linearMag: ${linearMag.toStringAsFixed(1)} m/s²)');

        // Exactly 3 continuous vigorous shakes required!
        if (_shakeCount >= 3 && now.difference(_lastShakeAlertTime).inSeconds > 5) {
          _lastShakeAlertTime = now;
          _shakeCount = 0;
          debugPrint('[SensorSafetyService] 🚨 3 Continuous Vigorous Shakes Confirmed! Dispatching SOS...');
          onShakeDetected?.call();
        }
      }
    }
  }

  /// Manually simulate an impact event for testing / viva demo
  void simulateImpactTest({double gForce = 3.5, bool isVehicleCollision = false}) {
    onImpactDetected?.call(
      isVehicleCollision ? ImpactSeverity.vehicleCrash : ImpactSeverity.hardFall,
      gForce,
    );
  }

  /// Stop listening to sensors
  void stopListening() {
    _accelSub?.cancel();
    _accelSub = null;
    _isListening = false;
    debugPrint('[SensorSafetyService] Stopped accelerometer stream.');
  }
}

final sensorSafetyService = SensorSafetyService();
