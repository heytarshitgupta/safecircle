import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/services/widget_service.dart';
import '../../../../core/services/lockscreen_sos_service.dart';
import 'package:flutter/foundation.dart';
import '../../data/models/sos_event_model.dart';
import '../../data/sos_repository.dart';
import '../../../../services/evidence_recorder_service.dart';
import '../../../../services/weather_decoy_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../evidence_vault_screen.dart';
import '../../../location/data/safe_haven_service.dart';
import '../../../location/data/location_service.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/emergency_escalation_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/app_bounce.dart';
import '../../../auth/presentation/screens/safety_setup_wizard_screen.dart';

class SosTriggerScreen extends StatefulWidget {
  const SosTriggerScreen({super.key});

  static _SosTriggerScreenState? _activeState;

  static void triggerEmergencySos(BuildContext context, {String source = 'Shake-to-SOS'}) {
    HapticFeedback.heavyImpact();
    Future.delayed(const Duration(milliseconds: 100), () => HapticFeedback.heavyImpact());
    Future.delayed(const Duration(milliseconds: 200), () => HapticFeedback.heavyImpact());

    if (_activeState != null && _activeState!.mounted) {
      _activeState!._triggerSosDirectly(source);
    } else {
      EmergencyEscalationService().launchEscalationHUD(context);
    }
  }

  @override
  State<SosTriggerScreen> createState() => _SosTriggerScreenState();
}

class _SosTriggerScreenState extends State<SosTriggerScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  bool _isSosTriggered = false;
  String _triggerSource = '';
  bool _isLoading = true;
  bool _lockScreenGuardEnabled = false;
  bool _isAccessibilityActive = false;

  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  SosEventModel? _activeSosEvent;

  int _localTapCount = 0;
  Timer? _localTapTimer;

  final EvidenceRecorderService _evidenceService = EvidenceRecorderService();
  final WeatherDecoyService _decoyService = WeatherDecoyService();
  final SafeHavenService _safeHavenService = SafeHavenService();

  List<SafeHaven>? _nearestHavens;
  bool _isLoadingHavens = false;
  Position? _currentGpsPosition;
  StreamSubscription<Position>? _realtimeGpsSub;

  @override
  void initState() {
    super.initState();
    SosTriggerScreen._activeState = this;
    WidgetsBinding.instance.addObserver(this);

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.94, end: 1.06).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _loadStatus();
    _checkAccessibility();
    _fetchNearestHavens();

    // Continuously listen to live GPS position so nearby havens adapt as user moves
    _realtimeGpsSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 25,
      ),
    ).listen((pos) {
      if (mounted) {
        setState(() => _currentGpsPosition = pos);
        _safeHavenService.getNearestHavens(pos, k: 4).then((havens) {
          if (mounted) {
            setState(() {
              _nearestHavens = havens;
              _isLoadingHavens = false;
            });
          }
        }).catchError((_) {});
      }
    });

    if (!kIsWeb) {
      WidgetService.onSosTapped(() => _onSosTrigger('Home Screen Widget'));
      LockscreenSosService.initialize().then((_) {
        if (mounted) {
          setState(() {
            _lockScreenGuardEnabled = LockscreenSosService.isGuardEnabled();
          });
        }
      }).catchError((_) {});

      _evidenceService.initialize();
      _decoyService.initialize();
      _evidenceService.addListener(_onEvidenceServiceUpdate);
      _decoyService.addListener(_onEvidenceServiceUpdate);

      _listenToActiveSos();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkAccessibility();
    }
  }

  Future<void> _checkAccessibility() async {
    final active = await EmergencyEscalationService().isAccessibilityEnabled();
    if (mounted) {
      setState(() => _isAccessibilityActive = active);
    }
  }

  void _onEvidenceServiceUpdate() {
    if (mounted) setState(() {});
  }

  Future<void> _listenToActiveSos() async {
    final prefs = await SharedPreferences.getInstance();
    final activeCircleId = prefs.getString('active_circle_id');
    if (activeCircleId != null) {
      SosRepository().getActiveSosEventsStream(activeCircleId).listen((events) {
        if (mounted) {
          setState(() {
            final activeEvents =
                events.where((e) => e.resolvedAt == null).toList();
            if (activeEvents.isNotEmpty) {
              _activeSosEvent = activeEvents.first;
              _isSosTriggered = true;
              if (_nearestHavens == null || _nearestHavens!.isEmpty) {
                _fetchNearestHavens();
              }
            } else {
              _activeSosEvent = null;
              _isSosTriggered = false;
            }
          });
        }
      });
    }
  }

  @override
  void dispose() {
    if (SosTriggerScreen._activeState == this) {
      SosTriggerScreen._activeState = null;
    }
    WidgetsBinding.instance.removeObserver(this);
    _pulseController.dispose();
    _localTapTimer?.cancel();
    _realtimeGpsSub?.cancel();
    if (!kIsWeb) {
      _evidenceService.removeListener(_onEvidenceServiceUpdate);
      _decoyService.removeListener(_onEvidenceServiceUpdate);
    }
    super.dispose();
  }

  void _triggerSosDirectly(String source) {
    if (!mounted) return;
    setState(() {
      _isSosTriggered = true;
      _triggerSource = source;
      _localTapCount = 0;
    });
    _localTapTimer?.cancel();

    if (!kIsWeb) {
      _evidenceService.startSilentRecording();
    }
    _dispatchLocationAlert(source: source);
    EmergencyEscalationService().launchEscalationHUD(context);
    _fetchNearestHavens();
  }

  Future<void> _loadStatus() async {
    final status = await WidgetService.getWidgetStatus();
    if (mounted) {
      setState(() {
        _isSosTriggered =
            status['isTriggered'] as bool || _activeSosEvent != null;
        if (status['isTriggered'] == true && _triggerSource.isEmpty) {
          _triggerSource = 'Home Screen Widget';
        }
        _isLoading = false;
      });
      if (_isSosTriggered &&
          (_nearestHavens == null || _nearestHavens!.isEmpty)) {
        _fetchNearestHavens();
      }
    }
  }

  void _handleInAppSosTap() {
    final nextTap = _localTapCount + 1;
    setState(() {
      _localTapCount = nextTap;
    });

    _localTapTimer?.cancel();

    // ─────────────────────────────────────────────────────────────────────────
    // CLICK 1: Immediately activate SOS, broadcast location & launch Escalation HUD!
    // ─────────────────────────────────────────────────────────────────────────
    if (nextTap == 1) {
      HapticFeedback.heavyImpact();
      setState(() {
        _isSosTriggered = true;
        _triggerSource = 'Single-Tap SOS';
      });
      _dispatchLocationAlert(source: 'Single-Tap SOS');
      EmergencyEscalationService().launchEscalationHUD(context);
      _fetchNearestHavens();
    }
    // ─────────────────────────────────────────────────────────────────────────
    // CLICK 2: Intermediate tap confirmation
    // ─────────────────────────────────────────────────────────────────────────
    else if (nextTap == 2) {
      HapticFeedback.heavyImpact();
    }
    // ─────────────────────────────────────────────────────────────────────────
    // CLICK 3: Immediately start Video/Audio Evidence Recording!
    // ─────────────────────────────────────────────────────────────────────────
    else if (nextTap >= 3) {
      _localTapTimer?.cancel();
      setState(() {
        _localTapCount = 0;
        _isSosTriggered = true;
        _triggerSource = '3-Tap Emergency Recording';
      });

      // Triple distinct haptic vibration pulses
      HapticFeedback.heavyImpact();
      Future.delayed(const Duration(milliseconds: 100), () => HapticFeedback.heavyImpact());
      Future.delayed(const Duration(milliseconds: 200), () => HapticFeedback.heavyImpact());

      if (!kIsWeb) {
        _evidenceService.startSilentRecording();
      }

      _fetchNearestHavens();

      final modeLabel = _evidenceService.recordingMode == 'camera_only'
          ? 'Video Recording'
          : (_evidenceService.recordingMode == 'mic_only'
              ? 'Audio Recording'
              : 'Video & Audio Recording');

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.videocam_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '3-Tap SOS: $modeLabel started & saving to Vault!',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          backgroundColor: AppTheme.emergencyRed,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  Future<void> _dispatchLocationAlert({required String source}) async {
    _fetchNearestHavens();
    Future.microtask(() async {
      await WidgetService.saveSosTrigger();
      try {
        final prefs = await SharedPreferences.getInstance();
        Position? position = locationService.currentPosition ??
            await Geolocator.getLastKnownPosition();
        if (position == null) {
          try {
            position = await Geolocator.getCurrentPosition(
              timeLimit: const Duration(seconds: 4),
            );
          } catch (_) {}
        }

        if (position != null) {
          if (mounted) setState(() => _currentGpsPosition = position);
          await EmergencyEscalationService().broadcastSosCoordinatesToCircle(
            position: position,
            source: source,
          );
        }

        final activeCircleId = prefs.getString('active_circle_id');
        if (activeCircleId != null && activeCircleId.isNotEmpty) {
          final event = await SosRepository()
              .triggerSos(activeCircleId, 'app');
          if (event != null && mounted) {
            setState(() => _activeSosEvent = event);
          }
        }
      } catch (e) {
        debugPrint('[SosTriggerScreen] Location alert error: $e');
      }
    });
  }

  Future<void> _onSosTrigger(String source) async {
    if (mounted) {
      setState(() {
        _isSosTriggered = true;
        _triggerSource = source;
      });
      _fetchNearestHavens();
    }

    Future.microtask(() async {
      await HapticFeedback.heavyImpact();
      await Future.delayed(const Duration(milliseconds: 120));
      await HapticFeedback.heavyImpact();
      await Future.delayed(const Duration(milliseconds: 120));
      await HapticFeedback.heavyImpact();

      await WidgetService.saveSosTrigger();

      try {
        final prefs = await SharedPreferences.getInstance();
        String? activeCircleId = prefs.getString('active_circle_id');

        Position? position = locationService.currentPosition ??
            await Geolocator.getLastKnownPosition();
        if (position == null) {
          try {
            position = await Geolocator.getCurrentPosition(
              timeLimit: const Duration(seconds: 4),
            );
          } catch (_) {}
        }

        if (position != null) {
          if (mounted) setState(() => _currentGpsPosition = position);
          await EmergencyEscalationService().broadcastSosCoordinatesToCircle(
            position: position,
            source: source,
          );
        }

        activeCircleId = prefs.getString('active_circle_id');
        if (activeCircleId != null && activeCircleId.isNotEmpty) {
          final activationSource =
              source == 'Home Screen Widget' ? 'home_widget' : 'app';
          final event = await SosRepository()
              .triggerSos(activeCircleId, activationSource);
          if (event != null && mounted) {
            setState(() => _activeSosEvent = event);
          }
        }
      } catch (e) {
        debugPrint('[SosTriggerScreen] SOS background trigger error: $e');
      }
    });
  }

  Future<void> _resetState() async {
    if (mounted) {
      setState(() {
        _isSosTriggered = false;
        _triggerSource = '';
      });
    }

    Future.microtask(() async {
      await HapticFeedback.mediumImpact();
      await WidgetService.resetWidgetState();

      try {
        if (_activeSosEvent != null) {
          await SosRepository().resolveSos(_activeSosEvent!.id);
          if (mounted) setState(() => _activeSosEvent = null);
        }
      } catch (e) {
        if (mounted) {
          setState(() => _isSosTriggered = true);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to resolve SOS: $e'),
              backgroundColor: AppTheme.emergencyRed,
            ),
          );
        }
      }
    });
  }

  Future<void> _fetchNearestHavens() async {
    setState(() => _isLoadingHavens = true);
    try {
      Position? position;
      try {
        // High-accuracy live position
        position = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high,
          timeLimit: const Duration(seconds: 4),
        );
      } catch (_) {}

      position ??= locationService.currentPosition ??
          locationService.lastLoggedPosition ??
          await Geolocator.getLastKnownPosition();

      position ??= Position(
        latitude: 28.6139,
        longitude: 77.2090,
        timestamp: DateTime.now(),
        accuracy: 10.0,
        altitude: 0.0,
        altitudeAccuracy: 0.0,
        heading: 0.0,
        headingAccuracy: 0.0,
        speed: 0.0,
        speedAccuracy: 0.0,
      );

      if (mounted) setState(() => _currentGpsPosition = position);
      final havens = await _safeHavenService.getNearestHavens(position, k: 4);
      if (mounted) {
        setState(() {
          _nearestHavens = havens;
          _isLoadingHavens = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingHavens = false);
    }
  }

  Future<void> _openDirections(double destLat, double destLng) async {
    final url = Uri.parse(
        'https://www.google.com/maps/dir/?api=1&destination=$destLat,$destLng');
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Widget _buildActiveHavenItem(SafeHaven haven, bool isDark) {
    final isPolice = haven.isPolice;
    final iconColor = isPolice ? AppTheme.emergencyRed : const Color(0xFF0D9488);
    final bgColor = isPolice
        ? (isDark ? const Color(0xFF450A0A) : const Color(0xFFFEE2E2))
        : (isDark ? const Color(0xFF042F2E) : const Color(0xFFCCFBF1));
    final distanceText = haven.distanceInKm < 1.0
        ? '${(haven.distanceInKm * 1000).round()}m away'
        : '${haven.distanceInKm.toStringAsFixed(1)}km away';

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E131D) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          width: 1.0,
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: bgColor,
              shape: BoxShape.circle,
            ),
            child: Icon(
              isPolice ? Icons.local_police_rounded : Icons.local_hospital_rounded,
              color: iconColor,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  haven.name,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: AppTheme.getTextPrimary(context),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Text(
                      distanceText,
                      style: TextStyle(
                        color: iconColor,
                        fontWeight: FontWeight.w700,
                        fontSize: 11.5,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '• 24x7 Emergency',
                      style: TextStyle(
                        color: AppTheme.getTextSecondary(context),
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          AppBounce(
            scaleFactor: 0.92,
            onTap: () => _openDirections(haven.lat, haven.lng),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppTheme.accentBlue.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.directions_rounded, size: 14, color: AppTheme.accentBlue),
                  SizedBox(width: 4),
                  Text('Map', style: TextStyle(color: AppTheme.accentBlue, fontWeight: FontWeight.bold, fontSize: 11.5)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          AppBounce(
            scaleFactor: 0.92,
            onTap: () => EmergencyEscalationService().makePhoneCall(isPolice ? '112' : '108'),
            child: Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.call_rounded, size: 15, color: iconColor),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openMaps(double lat, double lng) async {
    final url = Uri.parse(
        'https://www.google.com/maps/search/?api=1&query=$lat,$lng');
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        backgroundColor: AppTheme.canvasLight,
        body: Center(
            child: CircularProgressIndicator(color: AppTheme.emergencyRed)),
      );
    }

    if (_isSosTriggered) {
      return _buildActiveSosView();
    }

    return _buildIdleSosView();
  }

  // ─────────────────────────────────────────────────────────────────────────────
  // Screen 1: Emergency SOS (Idle State — Mockup Pixel Match)
  // ─────────────────────────────────────────────────────────────────────────────
  Widget _buildIdleSosView() {
    final canvasColor = AppTheme.getCanvasColor(context);
    final surfaceColor = AppTheme.getSurfaceColor(context);
    final borderColor = AppTheme.getBorderColor(context);
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);
    final shadowColor = AppTheme.getCardShadowColor(context);

    return Scaffold(
      backgroundColor: canvasColor,
      appBar: AppBar(
        backgroundColor: canvasColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.shield_outlined,
              color: textPrimary, size: 24),
          tooltip: 'SafeCircle Guard',
          onPressed: () {},
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16.0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppTheme.safeGreenLight,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppTheme.safeGreenBorder, width: 1.0),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, color: AppTheme.safeGreen, size: 8),
                  SizedBox(width: 6),
                  Text(
                    'Guard Armed',
                    style: TextStyle(
                      color: AppTheme.safeGreen,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            children: [
              const Spacer(flex: 1),

              // Hero Circular 3D Glowing SOS Button
              _buildHeroCircularSosButton(),

              const SizedBox(height: 28),

              // Title & Subtitle matching Mockup Screen 1
              Text(
                'Tap for Emergency Help',
                style: TextStyle(
                  color: textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                _localTapCount == 0
                    ? '1st tap shares location • 3rd tap records video/audio'
                    : (_localTapCount == 1
                        ? 'Location shared! Tap 2 more times to record'
                        : 'Tap 1 more time to start recording!'),
                style: TextStyle(
                  color: _localTapCount > 0 ? AppTheme.emergencyRed : textSecondary,
                  fontSize: 13.5,
                  fontWeight: _localTapCount > 0 ? FontWeight.w700 : FontWeight.w500,
                ),
                textAlign: TextAlign.center,
              ),

              if (_localTapCount > 0) ...[
                const SizedBox(height: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: _localTapCount == 1
                        ? AppTheme.safeGreenLight
                        : AppTheme.emergencyRedLight,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: _localTapCount == 1
                          ? AppTheme.safeGreen
                          : AppTheme.emergencyRed,
                      width: 1.5,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _localTapCount == 1
                            ? Icons.check_circle_rounded
                            : Icons.videocam_rounded,
                        size: 16,
                        color: _localTapCount == 1
                            ? AppTheme.safeGreen
                            : AppTheme.emergencyRed,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _localTapCount == 1
                            ? 'Tap 1 of 3: Location Dispatched! (Tap 2 more for Video)'
                            : 'Tap 2 of 3: Tap once more for Evidence Recording!',
                        style: TextStyle(
                          color: _localTapCount == 1
                              ? const Color(0xFF065F46)
                              : AppTheme.emergencyRed,
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const Spacer(flex: 2),

              // Live Nearby Police & Hospital preview
              if (_nearestHavens != null && _nearestHavens!.isNotEmpty) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: surfaceColor,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.shield_outlined, color: AppTheme.emergencyRed, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Nearest Help: ${_nearestHavens!.first.name} (${_nearestHavens!.first.distanceInKm < 1 ? '${(_nearestHavens!.first.distanceInKm * 1000).round()}m' : '${_nearestHavens!.first.distanceInKm.toStringAsFixed(1)}km'})',
                          style: TextStyle(
                            color: textPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.safeGreen.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'LIVE GPS',
                          style: TextStyle(
                            color: AppTheme.safeGreen,
                            fontWeight: FontWeight.bold,
                            fontSize: 9.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Bottom Protection Card matching Mockup Screen 1
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                decoration: BoxDecoration(
                  color: surfaceColor,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: borderColor, width: 1.0),
                  boxShadow: [
                    BoxShadow(
                      color: shadowColor,
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: AppTheme.safeGreen,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.safeGreen.withValues(alpha: 0.3),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: const Icon(Icons.check_rounded,
                          color: Colors.white, size: 24),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'You are protected',
                            style: TextStyle(
                              color: textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'All safety features active',
                            style: TextStyle(
                              color: textSecondary,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded,
                        color: AppTheme.getTextMuted(context), size: 24),
                  ],
                ),
              ),

              const SizedBox(height: 14),
            ],
          ),
        ),
      ),
    );
  }

  // Circular Hero 3D Glowing SOS Button
  Widget _buildHeroCircularSosButton() {
    return AnimatedBuilder(
      animation: _pulseAnimation,
      builder: (_, __) {
        return SizedBox(
          width: 250,
          height: 250,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Outer Soft Ripple Glow 2
              Container(
                width: 250 * _pulseAnimation.value,
                height: 250 * _pulseAnimation.value,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.emergencyRed.withValues(alpha: 0.05),
                ),
              ),
              // Outer Soft Ripple Glow 1
              Container(
                width: 215 * _pulseAnimation.value,
                height: 215 * _pulseAnimation.value,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.emergencyRed.withValues(alpha: 0.10),
                ),
              ),
              // Main Elevated Tactile Red Button
              AppBounce(
                scaleFactor: 0.93,
                onTap: _handleInAppSosTap,
                child: Container(
                  width: 175,
                  height: 175,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const RadialGradient(
                      center: Alignment(-0.25, -0.35),
                      radius: 0.95,
                      colors: [
                        Color(0xFFFF5E5E),
                        Color(0xFFEF4444),
                        Color(0xFFDC2626),
                        Color(0xFFB91C1C),
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.emergencyRed.withValues(alpha: 0.45),
                        blurRadius: 30,
                        spreadRadius: 4,
                        offset: const Offset(0, 10),
                      ),
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.15),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Siren Graphic
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.20),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.notifications_active_rounded,
                            color: Colors.white, size: 24),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'SOS',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 34,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 2.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ─────────────────────────────────────────────────────────────────────────────
  // Screen 4: SOS Active (Mockup Pixel Match)
  // ─────────────────────────────────────────────────────────────────────────────
  Widget _buildActiveSosView() {
    final lat = _currentGpsPosition?.latitude.toStringAsFixed(5) ??
        locationService.currentPosition?.latitude.toStringAsFixed(5) ??
        '30.51615';
    final lng = _currentGpsPosition?.longitude.toStringAsFixed(5) ??
        locationService.currentPosition?.longitude.toStringAsFixed(5) ??
        '76.66047';
    final isDark = AppTheme.isDark(context);
    final surfaceColor = AppTheme.getSurfaceColor(context);
    final borderColor = AppTheme.getBorderColor(context);
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);
    final shadowColor = AppTheme.getCardShadowColor(context);

    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isDark
                ? const [
                    Color(0xFF2D1016),
                    Color(0xFF1E131D),
                    Color(0xFF0F172A),
                  ]
                : const [
                    Color(0xFFFFEEEE),
                    Color(0xFFFFF7F7),
                    Color(0xFFFFFFFF),
                  ],
            stops: const [0.0, 0.4, 1.0],
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 16),

                // Top Siren Graphic in Pulsing Badge
                AnimatedBuilder(
                  animation: _pulseAnimation,
                  builder: (_, __) {
                    return Center(
                      child: Container(
                        width: 90 * _pulseAnimation.value,
                        height: 90 * _pulseAnimation.value,
                        decoration: BoxDecoration(
                          color: AppTheme.emergencyRed.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Container(
                            width: 68,
                            height: 68,
                            decoration: BoxDecoration(
                              color: AppTheme.emergencyRed,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: AppTheme.emergencyRed
                                      .withValues(alpha: 0.45),
                                  blurRadius: 18,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: const Icon(Icons.crisis_alert_rounded,
                                color: Colors.white, size: 36),
                          ),
                        ),
                      ),
                    );
                  },
                ),

                const SizedBox(height: 20),

                // Emergency SOS Active Title
                const Text(
                  'Emergency SOS Active',
                  style: TextStyle(
                    color: AppTheme.emergencyRed,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.3,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Your location is being shared with your family via WhatsApp',
                  style: TextStyle(
                    color: textSecondary,
                    fontSize: 13.5,
                    height: 1.35,
                  ),
                  textAlign: TextAlign.center,
                ),

                const SizedBox(height: 24),

                // Live Location Shared Status Badge matching Screen 4
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  decoration: BoxDecoration(
                    color: surfaceColor,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: borderColor, width: 1.0),
                    boxShadow: [
                      BoxShadow(
                        color: shadowColor,
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color:
                                  AppTheme.emergencyRed.withValues(alpha: 0.1),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.location_on_rounded,
                                color: AppTheme.emergencyRed, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            'Live Location Shared',
                            style: TextStyle(
                              color: textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: AppTheme.safeGreen,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.check_rounded,
                            color: Colors.white, size: 16),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // Coordinates preview card
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: surfaceColor,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.my_location_rounded,
                              color: AppTheme.textMuted, size: 16),
                          const SizedBox(width: 8),
                          Text(
                            'GPS: $lat, $lng',
                            style: TextStyle(
                              color: textSecondary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      AppBounce(
                        scaleFactor: 0.92,
                        onTap: () {
                          Clipboard.setData(
                              ClipboardData(text: '$lat, $lng'));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Coordinates copied!'),
                              backgroundColor: AppTheme.safeGreen,
                              duration: Duration(seconds: 1),
                            ),
                          );
                        },
                        child: const Icon(Icons.copy_rounded,
                            color: AppTheme.accentBlue, size: 18),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // ── Real-Time Nearest Police & Hospitals ────────────────────
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: surfaceColor,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: borderColor, width: 1.0),
                    boxShadow: [
                      BoxShadow(
                        color: shadowColor,
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: AppTheme.emergencyRed.withValues(alpha: 0.12),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.shield_rounded, color: AppTheme.emergencyRed, size: 18),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Nearest Police & Hospitals',
                                    style: TextStyle(
                                      color: textPrimary,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    'Live facilities near your location',
                                    style: TextStyle(color: textSecondary, fontSize: 11),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppTheme.safeGreen.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Row(
                              children: [
                                Icon(Icons.radar_rounded, size: 12, color: AppTheme.safeGreen),
                                SizedBox(width: 4),
                                Text(
                                  'LIVE RADAR',
                                  style: TextStyle(
                                    color: AppTheme.safeGreen,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (_isLoadingHavens) ...[
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.emergencyRed)),
                                SizedBox(width: 10),
                                Text('Locating nearest police & hospitals...', style: TextStyle(fontSize: 12, color: Colors.grey)),
                              ],
                            ),
                          ),
                        ),
                      ] else if (_nearestHavens == null || _nearestHavens!.isEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text('No emergency facilities found nearby.', style: TextStyle(color: textSecondary, fontSize: 12)),
                        ),
                      ] else ...[
                        ..._nearestHavens!.take(3).map((haven) => _buildActiveHavenItem(haven, isDark)),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // Big Green "I'm Safe Now" Button matching Screen 4
                AppBounce(
                  scaleFactor: 0.96,
                  onTap: _resetState,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      color: AppTheme.safeGreen,
                      borderRadius: BorderRadius.circular(30),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.safeGreen.withValues(alpha: 0.35),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.check_rounded,
                            color: Colors.white, size: 24),
                        SizedBox(width: 8),
                        Text(
                          "I'm Safe Now",
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Tap when you are safe',
                  style: TextStyle(
                    color: textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),

                const SizedBox(height: 16),

                // Police Helpline 112 Direct Dial Button
                AppBounce(
                  scaleFactor: 0.96,
                  onTap: () =>
                      EmergencyEscalationService().makePhoneCall('112'),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: AppTheme.emergencyRedLight,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: AppTheme.emergencyRedBorder, width: 1.2),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.call_rounded,
                            color: AppTheme.emergencyRed, size: 18),
                        SizedBox(width: 8),
                        Text(
                          'Dial 112 (Police Helpline)',
                          style: TextStyle(
                            color: AppTheme.emergencyRed,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
