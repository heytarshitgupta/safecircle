import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';
import '../../features/family_circle/presentation/screens/family_circle_screen.dart';
import '../../features/family_circle/presentation/controllers/family_circle_controller.dart';
import '../../features/location/presentation/screens/family_map_screen.dart';
import '../../features/sos/presentation/screens/sos_trigger_screen.dart';
import '../../features/settings/presentation/screens/safety_settings_screen.dart';
import '../../features/sos/data/sos_repository.dart';
import '../../features/sos/data/models/sos_event_model.dart';
import '../../features/sos/presentation/widgets/member_sos_alert_dialog.dart';
import '../../core/services/supabase_service.dart';
import '../../features/location/data/risk_evaluator_service.dart';
import '../../features/location/presentation/screens/area_safety_details_screen.dart';
import '../../core/services/notification_service.dart';
import 'package:geolocator/geolocator.dart';
import '../../features/sos/services/sensor_safety_service.dart';
import '../../features/sos/presentation/widgets/crash_impact_dialog.dart';
import '../../core/theme/app_theme.dart';
import 'app_bounce.dart';

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> with WidgetsBindingObserver {
  int _currentIndex = 0;
  StreamSubscription<Position>? _positionStream;
  StreamSubscription<String>? _notificationSub;
  StreamSubscription<List<SosEventModel>>? _sosEventsSubscription;
  final Set<String> _alertedSosIds = {};
  SosEventModel? _activeRemoteSos;
  String _activeRemoteSosMemberName = 'Circle Member';
  String? _activeRemoteSosMemberPhone;
  String? _activeRemoteSosDistance;
  bool _isSosDialogShowing = false;
  Position? _lastKnownPosition;
  String? _subscribedCircleId;

  final RiskEvaluatorService _riskService = RiskEvaluatorService();
  String? _lastNotifiedArea;
  DateTime? _lastNotificationTime;

  final List<Widget> _screens = const [
    SosTriggerScreen(),
    FamilyCircleScreen(),
    FamilyMapScreen(),
    SafetySettingsScreen(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startLiveLocationTracking();
    
    _notificationSub = LocalNotificationService.selectNotificationStream.stream.listen((String payload) {
      _handleNotificationPayload(payload);
    });

    // Handle cold start taps if a payload was stored during app launch
    if (LocalNotificationService.pendingPayload != null) {
      _handleNotificationPayload(LocalNotificationService.pendingPayload!);
      LocalNotificationService.pendingPayload = null;
    }

    _checkWidgetPayloads();
    _initSensorSafety();
    _initSosMonitoring();
    _syncProfilePhone();
  }

  Future<void> _syncProfilePhone() async {
    try {
      final userId = SupabaseService.client.auth.currentUser?.id;
      if (userId == null) return;
      final prefs = await SharedPreferences.getInstance();
      final phone = prefs.getString('user_phone_number');
      if (phone != null && phone.trim().isNotEmpty) {
        await SupabaseService.client.from('profiles').upsert({
          'id': userId,
          'phone_number': phone.trim(),
        }, onConflict: 'id');
      }
    } catch (_) {}
  }

  void _initSosMonitoring() {
    final circleState = ref.read(familyCircleControllerProvider).value;
    if (circleState is FamilyCircleInCircle) {
      _subscribeToCircleSos(circleState.circle.id);
    }
  }

  void _subscribeToCircleSos(String circleId) {
    if (_subscribedCircleId == circleId && _sosEventsSubscription != null) return;
    _subscribedCircleId = circleId;
    _sosEventsSubscription?.cancel();

    _sosEventsSubscription = SosRepository()
        .getActiveSosEventsStream(circleId)
        .listen((events) async {
      if (!mounted) return;
      final currentUserId = SupabaseService.client.auth.currentUser?.id;

      // Filter events where unresolved and triggered by another member
      final remoteEvents = events
          .where((e) => e.resolvedAt == null && e.userId != currentUserId)
          .toList();

      if (remoteEvents.isEmpty) {
        if (_activeRemoteSos != null && mounted) {
          setState(() {
            _activeRemoteSos = null;
          });
        }
        return;
      }

      final latestEvent = remoteEvents.first;

      // Resolve member name and phone
      String memberName = 'Circle Member';
      String? memberPhone;

      final circleState = ref.read(familyCircleControllerProvider).value;
      if (circleState is FamilyCircleInCircle) {
        final match = circleState.members
            .where((m) => m.id == latestEvent.userId)
            .firstOrNull;
        if (match != null) {
          if (match.fullName.isNotEmpty) memberName = match.fullName;
          memberPhone = match.phoneNumber;
        }
      }

      if (memberName == 'Circle Member') {
        try {
          final profileData = await SupabaseService.client
              .from('profiles')
              .select('full_name, phone_number')
              .eq('id', latestEvent.userId)
              .maybeSingle();
          if (profileData != null) {
            final name = profileData['full_name'] as String?;
            if (name != null && name.isNotEmpty) {
              memberName = name;
            }
            memberPhone = profileData['phone_number'] as String?;
          }
        } catch (_) {}
      }

      String? distText;
      if (_lastKnownPosition != null &&
          latestEvent.latitude != null &&
          latestEvent.longitude != null) {
        final distM = Geolocator.distanceBetween(
          _lastKnownPosition!.latitude,
          _lastKnownPosition!.longitude,
          latestEvent.latitude!,
          latestEvent.longitude!,
        );
        distText = distM >= 1000
            ? '${(distM / 1000).toStringAsFixed(1)} km'
            : '${distM.toStringAsFixed(0)} m';
      }

      if (mounted) {
        setState(() {
          _activeRemoteSos = latestEvent;
          _activeRemoteSosMemberName = memberName;
          _activeRemoteSosMemberPhone = memberPhone;
          _activeRemoteSosDistance = distText;
        });
      }

      // Check if we need to alert the user
      if (!_alertedSosIds.contains(latestEvent.id)) {
        _alertedSosIds.add(latestEvent.id);

        await LocalNotificationService.showSosEmergencyNotification(
          memberName: memberName,
          latitude: latestEvent.latitude ?? 0.0,
          longitude: latestEvent.longitude ?? 0.0,
          distanceText: distText,
          batteryLevel: latestEvent.batteryLevel,
          sosEventId: latestEvent.id,
        );

        HapticFeedback.heavyImpact();

        if (!_isSosDialogShowing && mounted) {
          _isSosDialogShowing = true;
          final targetContext = rootNavigatorKey.currentContext ?? context;
          showDialog(
            context: targetContext,
            barrierDismissible: false,
            builder: (_) => MemberSosAlertDialog(
              event: latestEvent,
              memberName: memberName,
              memberPhone: memberPhone,
              distanceText: distText,
              onNavigateToMap: () {
                if (mounted) {
                  setState(() => _currentIndex = 2);
                }
              },
            ),
          ).then((_) {
            _isSosDialogShowing = false;
          }).catchError((_) {
            _isSosDialogShowing = false;
          });
        }
      }
    });
  }

  bool _isImpactDialogShowing = false;

  void _initSensorSafety() {
    sensorSafetyService.startListening(
      onImpact: (severity, gForce) {
        if (!mounted || _isImpactDialogShowing) return;
        _isImpactDialogShowing = true;

        final targetContext = rootNavigatorKey.currentContext ?? context;
        showDialog(
          context: targetContext,
          barrierDismissible: false,
          builder: (_) => CrashImpactDialog(
            gForce: gForce,
            isVehicleCollision: severity == ImpactSeverity.vehicleCrash,
          ),
        ).then((_) {
          _isImpactDialogShowing = false;
        }).catchError((_) {
          _isImpactDialogShowing = false;
        });
      },
      onShake: () {
        if (!mounted) return;
        final targetContext = rootNavigatorKey.currentContext ?? context;
        if (mounted) {
          setState(() => _currentIndex = 0);
        }
        ScaffoldMessenger.of(targetContext).showSnackBar(
          const SnackBar(
            content: Row(
              children: [
                Icon(Icons.vibration_rounded, color: Colors.white, size: 20),
                SizedBox(width: 8),
                Expanded(
                  child: Text('📳 3 Continuous Shakes! Triggering Emergency SOS...'),
                ),
              ],
            ),
            backgroundColor: AppTheme.emergencyRed,
            duration: Duration(seconds: 3),
          ),
        );
        SosTriggerScreen.triggerEmergencySos(targetContext, source: '3 Continuous Shakes');
      },
    );
  }

  Future<void> _checkWidgetPayloads() async {
    try {
      final payload = await HomeWidget.getWidgetData<String>('live_sos_trigger_payload');
      if (payload == 'open_details') {
        await HomeWidget.saveWidgetData<String>('live_sos_trigger_payload', '');
        if (mounted) {
          // We can show the details screen with the last known risk data
          final lastRiskData = await _riskService.evaluateRisk(await Geolocator.getCurrentPosition());
          if (lastRiskData != null) {
            Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => AreaSafetyDetailsScreen(riskData: lastRiskData),
            ));
          }
        }
      }
    } catch (_) {}
  }

  void _handleNotificationPayload(String payload) {
    try {
      if (payload.startsWith('sos_navigate:')) {
        if (mounted) {
          setState(() => _currentIndex = 2);
        }
        return;
      }

      if (payload.isNotEmpty && payload != 'risk_alert' && payload != 'simulation') {
        final riskData = jsonDecode(payload);
        if (mounted) {
          // Automatically share location to circle members when notification is tapped
          final circleState = ref.read(familyCircleControllerProvider).value;
          if (circleState is FamilyCircleInCircle) {
             SosRepository().triggerSos(circleState.circle.id, 'Location Shared via Notification');
             rootScaffoldMessengerKey.currentState?.showSnackBar(
               const SnackBar(
                 content: Text('Alert: Live location shared with Family Circle!'),
                 backgroundColor: Colors.green,
               )
             );
          }
          
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => AreaSafetyDetailsScreen(riskData: riskData),
          ));
        }
      }
    } catch (e) {
      debugPrint('Failed to parse notification payload: $e');
    }
  }

  Future<void> _startLiveLocationTracking() async {
    await _riskService.initialize();

    try {
      _lastKnownPosition = await Geolocator.getLastKnownPosition();
    } catch (_) {}

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.always || permission == LocationPermission.whileInUse) {
      _positionStream = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 100, // Update every 100 meters
        ),
      ).listen((Position position) async {
        _lastKnownPosition = position;
        final riskData = await _riskService.evaluateRisk(position);
        if (riskData != null) {
          final isHighRisk = riskData['Status'] == 'High Alert' || riskData['Status'] == 'Caution';
          final areaName = riskData['Area_Name'];
          
          // Push updates to Android App Widget
          try {
            await HomeWidget.saveWidgetData<String>('live_area_name', areaName);
            await HomeWidget.saveWidgetData<String>('live_risk_status', riskData['Status']);
            await HomeWidget.updateWidget(
              name: 'LiveSafetyWidgetProvider',
              androidName: 'LiveSafetyWidgetProvider',
            );
          } catch (_) {}
          
          final now = DateTime.now();
          // Notify if the area changes, OR if 30 minutes have passed since last notification
          final canNotify = _lastNotifiedArea != areaName || 
                           (_lastNotificationTime != null && now.difference(_lastNotificationTime!).inMinutes > 30);
          
          if (canNotify) {
            _lastNotifiedArea = areaName;
            _lastNotificationTime = now;
            
            await LocalNotificationService.showLocationNotification(
              areaName: areaName,
              status: riskData['Status'],
              payload: jsonEncode(riskData),
              isHighRisk: isHighRisk,
            );
          }
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkWidgetPayloads();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    sensorSafetyService.stopListening();
    _positionStream?.cancel();
    _notificationSub?.cancel();
    _sosEventsSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<FamilyCircleState>>(familyCircleControllerProvider, (prev, next) {
      final state = next.value;
      if (state is FamilyCircleInCircle) {
        if (_subscribedCircleId != state.circle.id) {
          _subscribeToCircleSos(state.circle.id);
        }
      } else {
        _sosEventsSubscription?.cancel();
        _sosEventsSubscription = null;
        _subscribedCircleId = null;
        if (_activeRemoteSos != null) {
          setState(() {
            _activeRemoteSos = null;
          });
        }
      }
    });

    return Scaffold(
      backgroundColor: AppTheme.getCanvasColor(context),
      body: Column(
        children: [
          if (_activeRemoteSos != null)
            SafeArea(
              bottom: false,
              child: _buildActiveSosWarningBanner(),
            ),
          Expanded(
            child: IndexedStack(
              index: _currentIndex,
              children: _screens,
            ),
          ),
        ],
      ),
      bottomNavigationBar: _buildModernBottomBar(),
    );
  }

  Widget _buildActiveSosWarningBanner() {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 8, 14, 4),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF7F1D1D), Color(0xFF991B1B), Color(0xFFDC2626)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEF4444), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFEF4444).withValues(alpha: 0.35),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            if (_activeRemoteSos != null) {
              showDialog(
                context: context,
                builder: (_) => MemberSosAlertDialog(
                  event: _activeRemoteSos!,
                  memberName: _activeRemoteSosMemberName,
                  memberPhone: _activeRemoteSosMemberPhone,
                  distanceText: _activeRemoteSosDistance,
                  onNavigateToMap: () => setState(() => _currentIndex = 2),
                ),
              );
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.warning_amber_rounded,
                    color: Color(0xFFDC2626),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '🚨 ${_activeRemoteSosMemberName.toUpperCase()} PRESSED SOS!',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                          letterSpacing: 0.3,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_activeRemoteSosDistance != null ? '📍 $_activeRemoteSosDistance away • ' : ''}Tap to view alert & details',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: () => setState(() => _currentIndex = 2),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFFDC2626),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    elevation: 0,
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.map_rounded, size: 14, color: Color(0xFFDC2626)),
                      SizedBox(width: 4),
                      Text(
                        'MAP',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildModernBottomBar() {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.getSurfaceColor(context),
        border: Border(
          top: BorderSide(color: AppTheme.getBorderColor(context), width: 1.0),
        ),
        boxShadow: [
          BoxShadow(
            color: AppTheme.getCardShadowColor(context),
            blurRadius: 10,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      padding: EdgeInsets.fromLTRB(12, 6, 12, bottomInset > 0 ? bottomInset : 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildNavItem(
            index: 0,
            icon: Icons.shield_rounded,
            label: 'SOS',
            activeColor: AppTheme.emergencyRed,
          ),
          _buildNavItem(
            index: 1,
            icon: Icons.groups_rounded,
            label: 'Family',
            activeColor: AppTheme.emergencyRed,
          ),
          _buildNavItem(
            index: 2,
            icon: Icons.map_rounded,
            label: 'Map',
            activeColor: AppTheme.emergencyRed,
            isEmergencyActive: _activeRemoteSos != null,
          ),
          _buildNavItem(
            index: 3,
            icon: Icons.settings_rounded,
            label: 'Settings',
            activeColor: AppTheme.emergencyRed,
          ),
        ],
      ),
    );
  }

  Widget _buildNavItem({
    required int index,
    required IconData icon,
    required String label,
    required Color activeColor,
    bool isAlert = false,
    bool isEmergencyActive = false,
  }) {
    final bool isSelected = _currentIndex == index;
    return AppBounce(
      scaleFactor: 0.92,
      onTap: () => setState(() => _currentIndex = index),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: const BoxDecoration(
          color: Colors.transparent,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  icon,
                  size: 24,
                  color: isSelected ? activeColor : AppTheme.textMuted,
                ),
                if (isEmergencyActive)
                  Positioned(
                    top: -2,
                    right: -2,
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: AppTheme.emergencyRed,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.5),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.emergencyRed.withValues(alpha: 0.8),
                            blurRadius: 4,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? activeColor : AppTheme.textMuted,
                letterSpacing: 0.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}


