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

class SosTriggerScreen extends StatefulWidget {
  const SosTriggerScreen({super.key});

  @override
  State<SosTriggerScreen> createState() => _SosTriggerScreenState();
}

class _SosTriggerScreenState extends State<SosTriggerScreen> with SingleTickerProviderStateMixin {
  bool _isSosTriggered = false;
  String _triggerSource = '';
  bool _isLoading = true;
  bool _lockScreenGuardEnabled = false;

  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  SosEventModel? _activeSosEvent;

  int _localTapCount = 0;
  Timer? _localTapTimer;

  final EvidenceRecorderService _evidenceService = EvidenceRecorderService();
  final WeatherDecoyService _decoyService = WeatherDecoyService();

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.88, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _loadStatus();
    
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
            // Check if there is any active unresolved SOS for the current user or others
            // For the "Resolve" button, we usually want to resolve the most recent one.
            final activeEvents = events.where((e) => e.resolvedAt == null).toList();
            if (activeEvents.isNotEmpty) {
              _activeSosEvent = activeEvents.first;
              _isSosTriggered = true; // Sync UI state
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
    _pulseController.dispose();
    _localTapTimer?.cancel();
    if (!kIsWeb) {
      _evidenceService.removeListener(_onEvidenceServiceUpdate);
      _decoyService.removeListener(_onEvidenceServiceUpdate);
    }
    super.dispose();
  }

  Future<void> _loadStatus() async {
    final status = await WidgetService.getWidgetStatus();
    if (mounted) {
      setState(() {
        _isSosTriggered = status['isTriggered'] as bool || _activeSosEvent != null;
        if (status['isTriggered'] == true && _triggerSource.isEmpty) {
          _triggerSource = 'Home Screen Widget';
        }
        _isLoading = false;
      });
    }
  }

  void _handleInAppSosTap() {
    setState(() {
      _localTapCount++;
    });

    _localTapTimer?.cancel();
    _localTapTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _localTapCount = 0);
      }
    });

    if (_localTapCount == 1) {
      _onSosTrigger('In-App Button');
    }

    if (_localTapCount == 3) {
      _localTapCount = 0;
      if (!kIsWeb) {
        _evidenceService.simulateTap();
        _evidenceService.simulateTap();
        _evidenceService.startSilentRecording();
      } else {
        // Mock recording for Web UI testing
        setState(() {
          _isSosTriggered = true;
          _evidenceService.status = "RECORDING (Web Mock)";
        });
        Future.delayed(const Duration(seconds: 8), () {
          if (mounted) {
            setState(() {
              _evidenceService.status = "Idle";
            });
          }
        });
      }
    }
  }

  Future<void> _onSosTrigger(String source) async {
    // 1. Optimistic Update IMMEDIATELY
    if (mounted) {
      setState(() {
        _isSosTriggered = true;
        _triggerSource = source;
      });
    }

    // 2. Haptics and heavy lifting in background
    Future.microtask(() async {
      await HapticFeedback.heavyImpact();
      await Future.delayed(const Duration(milliseconds: 120));
      await HapticFeedback.heavyImpact();
      await Future.delayed(const Duration(milliseconds: 120));
      await HapticFeedback.heavyImpact();

      await WidgetService.saveSosTrigger();

      try {
        final prefs = await SharedPreferences.getInstance();
        final activeCircleId = prefs.getString('active_circle_id');
        if (activeCircleId != null) {
          final activationSource = source == 'Home Screen Widget' ? 'home_widget' : 'app';
          final event = await SosRepository().triggerSos(activeCircleId, activationSource);
          if (event != null && mounted) {
            setState(() => _activeSosEvent = event);
          }
        }
      } catch (e) {
        // Revert on failure
        if (mounted) {
          setState(() {
            _isSosTriggered = false;
            _triggerSource = '';
          });
        }
      }
    });
  }

  Future<void> _resetState() async {
    // 1. Optimistic Update IMMEDIATELY
    if (mounted) {
      setState(() {
        _isSosTriggered = false;
        _triggerSource = '';
      });
    }

    // 2. Haptics and heavy lifting in background
    Future.microtask(() async {
      await HapticFeedback.mediumImpact();
      await WidgetService.resetWidgetState();
      
      try {
        if (_activeSosEvent != null) {
          await SosRepository().resolveSos(_activeSosEvent!.id);
          if (mounted) setState(() => _activeSosEvent = null);
        }
      } catch (e) {
        // Revert on failure
        if (mounted) {
          setState(() {
            _isSosTriggered = true; // revert back
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to verify safety on server. Please try again or check connection.\nError: $e'),
              backgroundColor: const Color(0xFFC23B3B),
            ),
          );
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        backgroundColor: Color(0xFF141414),
        body: Center(child: CircularProgressIndicator(color: Color(0xFFC23B3B))),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF141414),
      appBar: AppBar(
        backgroundColor: const Color(0xFF141414),
        title: const Text('Emergency Assistance'),
        actions: [
          IconButton(
            icon: const Icon(Icons.history_rounded, color: Color(0xFF6D9BF0)),
            tooltip: 'Evidence History',
            onPressed: () {
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EvidenceVaultScreen()));
            },
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Transparency Notice
              _buildTransparencyNotice(),
              const SizedBox(height: 36),

              // 2. Large Primary SOS Button
              _buildMainSosButton(),
              const SizedBox(height: 24),

              // 3. Dot Progress
              _buildDotProgress(),
              const SizedBox(height: 32),

              // 4. Resolve Button (Only if Active)
              if (_isSosTriggered) ...[
                _buildResolveButton(),
                const SizedBox(height: 32),
              ],

              // 5. Status Cards
              _buildStatusCards(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTransparencyNotice() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.privacy_tip, color: Color(0xFF6D9BF0), size: 20),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              "Your OS will show a green/orange dot indicator when the camera or mic is active. This is a system security feature and cannot be hidden.",
              style: TextStyle(color: Colors.white60, fontSize: 12, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainSosButton() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.maxWidth * 0.65;
        final maxDim = size > 250.0 ? 250.0 : size;
        return Center(
          child: AnimatedBuilder(
            animation: _pulseAnimation,
            builder: (_, __) {
              final scale = _isSosTriggered ? _pulseAnimation.value : 1.0;
              return SizedBox(
                width: maxDim,
                height: maxDim,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Outer Pulse Ring
                    Container(
                      width: maxDim * scale,
                      height: maxDim * scale,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFC23B3B).withValues(alpha: 0.15), width: 1.5),
                      ),
                    ),
                    // Inner Pulse Ring
                    Container(
                      width: maxDim * 0.85 * scale,
                      height: maxDim * 0.85 * scale,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFC23B3B).withValues(alpha: 0.3), width: 1.5),
                      ),
                    ),
                    // Main Button
                    GestureDetector(
                      onTap: _handleInAppSosTap,
                      child: Container(
                        width: maxDim * 0.68,
                        height: maxDim * 0.68,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFFC23B3B),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFFC23B3B).withValues(alpha: 0.35),
                              blurRadius: 20,
                              spreadRadius: 4,
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: const [
                            Icon(Icons.shield, color: Colors.white, size: 44),
                            SizedBox(height: 6),
                            Text(
                              'SOS',
                              style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold, letterSpacing: 2),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildDotProgress() {
    final status = _evidenceService.status;
    
    // BUG FIX (Stuck Recording Pill):
    // Originally, we used `status.contains("RECORDING")`. However, when a recording 
    // successfully finishes and saves to the vault, the service sets the status 
    // to "RECORDING SAVED". Because "RECORDING SAVED" contains the word "RECORDING", 
    // the UI evaluated `isRecording` as true and left the amber pill permanently stuck 
    // on the screen. By enforcing a strict string match to "RECORDING IN BACKGROUND (SILENT)",
    // we ensure the UI correctly reverts to idle when the recording completes.
    final isRecording = status == "RECORDING IN BACKGROUND (SILENT)" || status == "RECORDING (Web Mock)";

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(_localTapCount >= 1 ? Icons.circle : Icons.circle_outlined, size: 10, color: const Color(0xFFC23B3B)),
            const SizedBox(width: 8),
            Icon(_localTapCount >= 2 ? Icons.circle : Icons.circle_outlined, size: 10, color: const Color(0xFFC23B3B)),
            const SizedBox(width: 8),
            Icon(_localTapCount >= 3 ? Icons.circle : Icons.circle_outlined, size: 10, color: const Color(0xFFC23B3B)),
          ],
        ),
        const SizedBox(height: 8),
        if (_localTapCount > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              '$_localTapCount of 3 taps',
              style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
            ),
          ),
        const Text(
          '1 tap alerts family, 3 taps starts recording',
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF1E1E1E),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isRecording 
                  ? const Color(0xFFF59E0B).withValues(alpha: 0.3) 
                  : (_isSosTriggered ? const Color(0xFFC23B3B).withValues(alpha: 0.3) : const Color(0xFF22C58E).withValues(alpha: 0.3)),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isRecording 
                    ? Icons.emergency_recording 
                    : (_isSosTriggered ? Icons.warning_rounded : Icons.check_circle_rounded),
                size: 16,
                color: isRecording 
                    ? const Color(0xFFF59E0B) 
                    : (_isSosTriggered ? const Color(0xFFC23B3B) : const Color(0xFF22C58E)),
              ),
              const SizedBox(width: 8),
              Text(
                isRecording 
                    ? 'SOS Sent & Recording...' 
                    : (_isSosTriggered ? 'SOS Alert Sent' : 'Ready to Help'),
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: isRecording 
                      ? const Color(0xFFF59E0B) 
                      : (_isSosTriggered ? const Color(0xFFC23B3B) : const Color(0xFF22C58E)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildResolveButton() {
    return ElevatedButton.icon(
      onPressed: _resetState,
      style: ElevatedButton.styleFrom(
        backgroundColor: Colors.transparent,
        foregroundColor: const Color(0xFF22C58E),
        elevation: 0,
        side: const BorderSide(color: Color(0xFF22C58E), width: 1.5),
        padding: const EdgeInsets.symmetric(vertical: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      icon: const Icon(Icons.check_circle_outline, size: 24),
      label: const Text(
        'I am safe now',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildStatusCards() {
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: () async {
              final newVal = !_lockScreenGuardEnabled;
              await LockscreenSosService.toggleGuard(newVal);
              setState(() => _lockScreenGuardEnabled = newVal);
            },
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E1E),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Icon(Icons.screen_lock_portrait, color: Color(0xFF6D9BF0), size: 26),
                      SizedBox(
                        height: 24,
                        child: Switch(
                          value: _lockScreenGuardEnabled,
                          activeColor: const Color(0xFF22C58E),
                          onChanged: (val) async {
                            await LockscreenSosService.toggleGuard(val);
                            setState(() => _lockScreenGuardEnabled = val);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text('Lock screen alert', style: TextStyle(color: Colors.white, fontSize: 12)),
                  const SizedBox(height: 4),
                  Text(
                    _lockScreenGuardEnabled ? 'ON' : 'OFF',
                    style: TextStyle(
                      color: _lockScreenGuardEnabled ? const Color(0xFF22C58E) : Colors.white54,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: GestureDetector(
            onTap: _showCaptureModeSheet,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E1E),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    _evidenceService.recordingMode == 'mic_only'
                        ? Icons.mic
                        : (_evidenceService.recordingMode == 'camera_only' ? Icons.videocam : Icons.emergency_recording),
                    color: const Color(0xFF6D9BF0),
                    size: 26,
                  ),
                  const SizedBox(height: 12),
                  const Text('Capture mode', style: TextStyle(color: Colors.white, fontSize: 12)),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _evidenceService.recordingMode == 'both'
                            ? 'Video + Mic'
                            : (_evidenceService.recordingMode == 'camera_only' ? 'Video Only' : 'Mic Only'),
                        style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      const Icon(Icons.chevron_right, color: Colors.white54, size: 18),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text('Tap to change', style: TextStyle(color: Color(0xFF6D9BF0), fontSize: 10)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _showCaptureModeSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Select Capture Mode', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 16),
                _buildModeOption('mic_only', 'Audio Only', Icons.mic),
                _buildModeOption('camera_only', 'Video Only', Icons.videocam),
                _buildModeOption('both', 'Video + Audio', Icons.emergency_recording),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildModeOption(String mode, String title, IconData icon) {
    final isSelected = _evidenceService.recordingMode == mode;
    return ListTile(
      leading: Icon(icon, color: isSelected ? const Color(0xFF6D9BF0) : Colors.white54),
      title: Text(title, style: TextStyle(color: isSelected ? const Color(0xFF6D9BF0) : Colors.white)),
      trailing: isSelected ? const Icon(Icons.check, color: Color(0xFF6D9BF0)) : null,
      onTap: () {
        _evidenceService.setRecordingMode(mode);
        setState(() {});
        Navigator.pop(context);
      },
    );
  }
}
