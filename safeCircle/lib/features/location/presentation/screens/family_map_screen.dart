import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:battery_plus/battery_plus.dart';
import '../../../../core/services/supabase_service.dart';
import '../controllers/location_controller.dart';
import '../../data/safe_haven_service.dart';
import '../../data/location_service.dart';
import '../../../journey/presentation/widgets/active_journey_card.dart';
import '../../../journey/presentation/widgets/start_journey_dialog.dart';
import '../../data/models/member_location_model.dart';
import '../../../family_circle/presentation/controllers/family_circle_controller.dart';
import '../../../journey/presentation/screens/journey_history_screen.dart';
import '../../../sos/data/sos_repository.dart';
import '../../../sos/data/models/sos_event_model.dart';
import '../../../journey/data/models/active_journey_model.dart';
import '../../../journey/services/safe_transit_ai_service.dart';
import '../../../sos/presentation/screens/sos_trigger_screen.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/app_bounce.dart';

final activeSosEventsProvider =
    StreamProvider.autoDispose<List<SosEventModel>>((ref) {
  final circleState = ref.watch(familyCircleControllerProvider).value;
  if (circleState is FamilyCircleInCircle) {
    return ref
        .watch(sosRepositoryProvider)
        .getActiveSosEventsStream(circleState.circle.id);
  }
  return Stream.value([]);
});

// ─────────────────────────────────────────────────────────────────────────────
// Speed classification constants (easy to adjust later)
// ─────────────────────────────────────────────────────────────────────────────
/// Below this speed (m/s), member is considered "At rest" (~1.8 km/h)
const double kSpeedAtRestMps = 0.5;

/// Above this speed (m/s), member is classified as "Driving" (~10 km/h)
const double kSpeedDrivingMps = 2.78;

/// Marker animation duration when a pin smoothly moves to a new location
const Duration kMarkerAnimDuration = Duration(milliseconds: 1400);

// ─────────────────────────────────────────────────────────────────────────────
// Design tokens — aligned with AppTheme Slate System
// ─────────────────────────────────────────────────────────────────────────────
const _bgPage   = AppTheme.primaryDark;    // Slate 900 base page
const _bgCard   = AppTheme.surfaceDark;    // Slate 800 card surface
const _bgCardDk = AppTheme.surfaceElevated;// Slate 700 elevated dialogs
const _accent      = AppTheme.accentBlue;  // Blue — nav & info
const _accentGreen = AppTheme.safeGreen;   // Green — safe / resolved
const _accentRed   = AppTheme.emergencyRed;// Red — SOS / danger
const _textPrimary   = AppTheme.textPrimary;
const _textSecondary = AppTheme.textSecondary;
const _textMuted     = AppTheme.textMuted;

/// Fixed palette for per-user pin/card colors.
/// Index 0 (blue) is reserved for "me". Non-me members use indices 1-7.
/// Purple and amber are acceptable for category badges per the design system.
const List<Color> _memberPalette = [
  Color(0xFF6D9BF0), // blue   — reserved for current user
  Color(0xFFA855F7), // purple
  Color(0xFFF59E0B), // amber
  Color(0xFF14B8A6), // teal
  Color(0xFFEC4899), // pink
  Color(0xFF06B6D4), // cyan
  Color(0xFFE879F9), // fuchsia
  Color(0xFF818CF8), // indigo
];

/// Derives a consistent color for a given user_id from the palette.
Color _colorForUser(String userId, {bool isMe = false}) {
  if (isMe) return _memberPalette[0];
  int hash = 0;
  for (final c in userId.runes) {
    hash = (hash * 31 + c) & 0x7FFFFFFF;
  }
  // Skip index 0 (blue) for non-me members so "me" is always uniquely blue.
  return _memberPalette[1 + (hash % (_memberPalette.length - 1))];
}

// ─────────────────────────────────────────────────────────────────────────────
// Speed classification helper
// ─────────────────────────────────────────────────────────────────────────────
enum MemberStatus { atRest, moving, driving }

MemberStatus _classifySpeed(double speedMps) {
  if (speedMps < kSpeedAtRestMps) return MemberStatus.atRest;
  if (speedMps < kSpeedDrivingMps) return MemberStatus.moving;
  return MemberStatus.driving;
}

String _statusLabel(MemberStatus s) {
  switch (s) {
    case MemberStatus.atRest:
      return 'At rest';
    case MemberStatus.moving:
      return 'Moving';
    case MemberStatus.driving:
      return 'Driving';
  }
}



Color _statusColor(MemberStatus s) {
  switch (s) {
    case MemberStatus.atRest:
      return _accent;
    case MemberStatus.moving:
      return _accentGreen;
    case MemberStatus.driving:
      return const Color(0xFFF59E0B);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Per-user animated pin state
// ─────────────────────────────────────────────────────────────────────────────
class _PinState {
  LatLng current;
  LatLng? previous;
  AnimationController? animController;
  Animation<double>? anim;

  _PinState(this.current);
}

// ─────────────────────────────────────────────────────────────────────────────
// Screen
// ─────────────────────────────────────────────────────────────────────────────
class FamilyMapScreen extends ConsumerStatefulWidget {
  const FamilyMapScreen({super.key});

  @override
  ConsumerState<FamilyMapScreen> createState() => _FamilyMapScreenState();
}

class _FamilyMapScreenState extends ConsumerState<FamilyMapScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  GoogleMapController? _googleMapController;
  bool _mapCreated = false;
  Set<Marker> _markers = {};
  Set<Circle> _safeZoneCircles = {};

  /// True after the first successful auto-fit. Camera is user-controlled after.
  bool _hasFittedBounds = false;

  LatLng? _currentCameraCenter;

  /// Per-user animated pin states keyed by user_id.
  final Map<String, _PinState> _pinStates = {};

  /// Cache of generated BitmapDescriptors — expensive to regenerate each frame.
  final Map<String, BitmapDescriptor> _markerIconCache = {};

  /// user_ids of members currently with an active (unresolved) SOS event.
  /// When non-empty, those members' pins turn red on the map.
  Set<String> _activeSosUserIds = {};

  String? _currentJourneyRouteId;
  bool _showSafetyHeatmap = false;

  // Foreground push timer
  Timer? _foregroundRefreshTimer;
  bool _isRefreshing = false;

  // ── Life cycle ──────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startForegroundRefresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _foregroundRefreshTimer?.cancel();
    for (final ps in _pinStates.values) {
      ps.animController?.dispose();
    }
    _googleMapController?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startForegroundRefresh();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _foregroundRefreshTimer?.cancel();
    }
  }

  // ── Foreground refresh ──────────────────────────────────────────────────

  void _startForegroundRefresh() {
    _foregroundRefreshTimer?.cancel();
    _pushMyLocation();
    _foregroundRefreshTimer =
        Timer.periodic(const Duration(seconds: 60), (_) => _pushMyLocation());
  }

  Future<void> _pushMyLocation() async {
    final userId = SupabaseService.client.auth.currentUser?.id;
    if (userId == null) return;
    final circleState = ref.read(familyCircleControllerProvider).value;
    if (circleState is! FamilyCircleInCircle) return;
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) { return; }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
        ),
      );

      int batteryLevel = 100;
      bool isCharging = false;
      try {
        final battery = Battery();
        batteryLevel = await battery.batteryLevel;
        final state = await battery.batteryState;
        isCharging =
            state == BatteryState.charging || state == BatteryState.full;
      } catch (_) {}

      await SupabaseService.client.from('member_locations').upsert(
        {
          'user_id': userId,
          'circle_id': circleState.circle.id,
          'latitude': pos.latitude,
          'longitude': pos.longitude,
          'heading': pos.heading,
          'speed': pos.speed,
          'battery_level': batteryLevel,
          'is_charging': isCharging,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        onConflict: 'user_id',
      );

      if (mounted) ref.invalidate(familyLocationsProvider);
    } catch (e) {
      debugPrint('[FamilyMapScreen] foreground push failed: $e');
    }
  }

  Future<void> _manualRefresh() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      await _pushMyLocation();
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  Future<void> _loadAndDisplayJourneyRoute(ActiveJourneyModel journey) async {
    try {
      Position? position = locationService.lastLoggedPosition;
      position ??= await Geolocator.getLastKnownPosition();
      if (position == null) {
        bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
        if (serviceEnabled) {
          position = await Geolocator.getCurrentPosition(
            desiredAccuracy: LocationAccuracy.medium,
            timeLimit: const Duration(seconds: 4),
          ).catchError((_) => null);
        }
      }

      position ??= Position(
        latitude: 30.9010,
        longitude: 75.8573,
        timestamp: DateTime.now(),
        accuracy: 10.0,
        altitude: 0.0,
        altitudeAccuracy: 0.0,
        heading: 0.0,
        headingAccuracy: 0.0,
        speed: 0.0,
        speedAccuracy: 0.0,
      );

      final service = ref.read(safeHavenServiceProvider);
      final route = await service.getRouteToCoordinates(
        currentPos: position,
        destLat: journey.destinationLat,
        destLng: journey.destinationLng,
        destName: journey.destinationName,
      );

      if (route != null && mounted) {
        ref.read(activeSafeRouteProvider.notifier).setRoute(route);

        if (_googleMapController != null && route.polylinePoints.isNotEmpty) {
          _fitMapToRoute(route.polylinePoints);
        }
      }
    } catch (e) {
      debugPrint('[FamilyMapScreen] Error displaying journey route: $e');
    }
  }

  void _fitMapToRoute(List<LatLng> points) {
    if (points.isEmpty || _googleMapController == null) return;
    double minLat = points.first.latitude;
    double maxLat = points.first.latitude;
    double minLng = points.first.longitude;
    double maxLng = points.first.longitude;
    for (final p in points) {
      minLat = math.min(minLat, p.latitude);
      maxLat = math.max(maxLat, p.latitude);
      minLng = math.min(minLng, p.longitude);
      maxLng = math.max(maxLng, p.longitude);
    }
    _googleMapController!.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLng),
          northeast: LatLng(maxLat, maxLng),
        ),
        70.0,
      ),
    );
  }

  // ── Auto-fit camera bounds ───────────────────────────────────────────────

  /// Fits the map camera to show all members.
  /// Works correctly whether members are in the same block or different cities —
  /// it calculates a real LatLngBounds and lets Google Maps pick the zoom level.
  Future<void> _fitAllMembers(List<MemberLocationModel> locs) async {
    if (!_mapCreated || _googleMapController == null || locs.isEmpty) return;

    if (locs.length == 1) {
      await _googleMapController!.animateCamera(
        CameraUpdate.newLatLngZoom(
          LatLng(locs.first.latitude, locs.first.longitude),
          15.0,
        ),
      );
      return;
    }

    double minLat = locs.first.latitude;
    double maxLat = locs.first.latitude;
    double minLng = locs.first.longitude;
    double maxLng = locs.first.longitude;

    for (final loc in locs) {
      minLat = math.min(minLat, loc.latitude);
      maxLat = math.max(maxLat, loc.latitude);
      minLng = math.min(minLng, loc.longitude);
      maxLng = math.max(maxLng, loc.longitude);
    }

    final bounds = LatLngBounds(
      southwest: LatLng(minLat, minLng),
      northeast: LatLng(maxLat, maxLng),
    );

    // 80px padding ensures pins near edges are not clipped by the status strip
    await _googleMapController!.animateCamera(
      CameraUpdate.newLatLngBounds(bounds, 80.0),
    );
  }

  // ── Marker animation (smooth movement) ───────────────────────────────────

  Future<void> _updateMapMarkersAnimated(
    List<MemberLocationModel> locations,
    String? currentUserId,
  ) async {
    if (!_mapCreated) return;

    // Auto-fit on the very first non-empty emission ONLY.
    // After that, camera is fully user-controlled.
    if (!_hasFittedBounds && locations.isNotEmpty) {
      _hasFittedBounds = true;
      await _fitAllMembers(locations);
    }

    for (final loc in locations) {
      final newPos = LatLng(loc.latitude, loc.longitude);

      if (!_pinStates.containsKey(loc.userId)) {
        // First time we see this user — place immediately, no animation
        _pinStates[loc.userId] = _PinState(newPos);
      } else {
        final ps = _pinStates[loc.userId]!;
        final oldPos = ps.current;

        // Only animate if the position actually changed (avoids noise)
        if (_latLngDistance(oldPos, newPos) > 0.5) {
          ps.previous = oldPos;
          ps.animController?.dispose();

          // AnimationController drives the lerp from 0 → 1
          ps.animController = AnimationController(
            vsync: this,
            duration: kMarkerAnimDuration,
          );
          ps.anim = CurvedAnimation(
            parent: ps.animController!,
            curve: Curves.easeInOut,
          );

          ps.animController!.addListener(() {
            if (!mounted) return;
            final t = ps.anim!.value;
            final prev = ps.previous!;
            // Linearly interpolate latitude and longitude
            ps.current = LatLng(
              _lerp(prev.latitude, newPos.latitude, t),
              _lerp(prev.longitude, newPos.longitude, t),
            );
            _rebuildMarkers(locations, currentUserId);
          });

          ps.animController!.addStatusListener((status) {
            if (status == AnimationStatus.completed) {
              ps.current = newPos;
              ps.previous = null;
            }
          });

          ps.animController!.forward();
        }
      }
    }

    // Remove stale pins for users no longer in the list
    final liveIds = locations.map((l) => l.userId).toSet();
    _pinStates.removeWhere((id, _) => !liveIds.contains(id));

    _rebuildMarkers(locations, currentUserId);
  }

  double _lerp(double a, double b, double t) => a + (b - a) * t;

  double _latLngDistance(LatLng a, LatLng b) => Geolocator.distanceBetween(
      a.latitude, a.longitude, b.latitude, b.longitude);

  void _rebuildMarkers(
      List<MemberLocationModel> locations, String? currentUserId) {
    if (!mounted) return;
    final futures = locations.map((loc) async {
      final ps = _pinStates[loc.userId];
      if (ps == null) return null;
      final pos = ps.current;
      final isMe = loc.userId == currentUserId;
      // SOS-active members always show as red, regardless of their palette color
      final hasSos = _activeSosUserIds.contains(loc.userId);
      final color = hasSos ? _accentRed : _colorForUser(loc.userId, isMe: isMe);
      final initial = loc.profile?.fullName.trim().isNotEmpty == true
          ? loc.profile!.fullName.trim()[0].toUpperCase()
          : '?';

      final cacheKey = '${loc.userId}_${hasSos ? 'sos' : color.toARGB32()}_$initial';
      final icon = _markerIconCache[cacheKey] ??
          await _buildAvatarPin(initial, color, hasSos: hasSos);
      _markerIconCache[cacheKey] = icon;

      return Marker(
        markerId: MarkerId(loc.userId),
        position: pos,
        icon: icon,
        zIndexInt: hasSos ? 2 : (isMe ? 1 : 0),
        infoWindow: InfoWindow(
          title: loc.profile?.fullName ?? 'Unknown',
          snippet:
              '🔋 ${loc.batteryLevel}%  ·  ${hasSos ? '🆘 SOS Active' : _statusLabel(_classifySpeed(loc.speed))}  ·  ${_timeAgo(loc.updatedAt)}',
        ),
      );
    });

    Future.wait(futures).then((markers) {
      if (!mounted) return;
      setState(() {
        _markers = markers.whereType<Marker>().toSet();
      });
    });
  }

  /// Draws a teardrop avatar pin using Flutter's Canvas API.
  /// - 2.5× scale for crisp rendering on retina displays
  /// - Layered shadow for legibility against any map terrain color
  /// - White ring border around the avatar circle
  /// - [hasSos] = true draws an extra pulsing red outer ring to signal active SOS
  Future<BitmapDescriptor> _buildAvatarPin(String initial, Color color,
      {bool hasSos = false}) async {
    // Shrunk by ~65% to reduce map obscuration
    const double w = 34;
    const double h = 44;
    const double r = 14;
    const double scale = 2.5;
    // Extra canvas margin for SOS ring
    final double margin = hasSos ? 8 : 6;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder,
        Rect.fromLTWH(0, 0, (w + margin * 2) * scale, (h + margin * 2) * scale));
    canvas.scale(scale);
    canvas.translate(margin, margin / 2);

    // SOS outer pulse ring — drawn behind everything
    if (hasSos) {
      canvas.drawCircle(
        Offset(w / 2, r),
        r + 4,
        Paint()
          ..color = _accentRed.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
      canvas.drawCircle(
        Offset(w / 2, r),
        r + 8,
        Paint()
          ..color = _accentRed.withValues(alpha: 0.15)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    // Outer drop shadow
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.45)
      ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 5);
    canvas.drawPath(
        _buildPinPath(w / 2, r, h, offset: const Offset(0, 3)), shadowPaint);

    // Pin body fill
    canvas.drawPath(_buildPinPath(w / 2, r, h), Paint()..color = color);

    // Thin white outline around the whole pin
    canvas.drawPath(
      _buildPinPath(w / 2, r, h),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // White avatar circle
    canvas.drawCircle(
        Offset(w / 2, r), r * 0.70, Paint()..color = Colors.white);

    // Thin color ring around avatar circle
    canvas.drawCircle(
      Offset(w / 2, r),
      r * 0.70,
      Paint()
        ..color = color.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // Initial letter
    final textPainter = TextPainter(
      text: TextSpan(
        text: initial,
        style: TextStyle(
            color: color, fontSize: 10, fontWeight: FontWeight.w900),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    textPainter.paint(
      canvas,
      Offset(w / 2 - textPainter.width / 2, r - textPainter.height / 2),
    );

    final picture = recorder.endRecording();
    final image = await picture.toImage(
        ((w + margin * 2) * scale).toInt(), ((h + margin * 2) * scale).toInt());
    final byteData =
        await image.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.bytes(byteData!.buffer.asUint8List());
  }

  Path _buildPinPath(double cx, double r, double h,
      {Offset offset = Offset.zero}) {
    final path = Path();
    final top = offset.dy;
    final left = cx - r + offset.dx;
    final right = cx + r + offset.dx;
    final tipY = h + offset.dy;
    final ccy = r + offset.dy;
    path.addArc(Rect.fromLTRB(left, top, right, top + r * 2), 0, -math.pi);
    path.lineTo(cx + offset.dx, tipY);
    path.lineTo(left, ccy);
    path.close();
    return path;
  }

  void _updateSafeZoneCircles(List zones) {
    final newCircles = zones
        .map((zone) => Circle(
              circleId: CircleId(zone.id as String),
              center:
                  LatLng(zone.latitude as double, zone.longitude as double),
              radius: zone.radiusMeters as double,
              fillColor: _accent.withValues(alpha: 0.12),
              strokeColor: _accent.withValues(alpha: 0.6),
              strokeWidth: 2,
            ))
        .toSet();
    if (mounted) setState(() => _safeZoneCircles = newCircles);
  }

  Set<Circle> _generateSafetyHeatmapCircles() {
    final Set<Circle> heatCircles = {};

    // 1. High Safety Zones (Green) around Regional Safe Havens (Police & Hospitals)
    final havens = [
      {'id': 'dmch', 'lat': 30.9038, 'lng': 75.8344, 'name': 'DMCH Hospital'},
      {'id': 'cmch', 'lat': 30.9130, 'lng': 75.8624, 'name': 'CMCH Hospital'},
      {'id': 'civil', 'lat': 30.9080, 'lng': 75.8560, 'name': 'Civil Hospital Ludhiana'},
      {'id': 'apollo', 'lat': 30.8870, 'lng': 75.8640, 'name': 'SPS Apollo Hospital'},
      {'id': 'fortis', 'lat': 30.8650, 'lng': 75.8920, 'name': 'Fortis Hospital'},
      {'id': 'pol_comm', 'lat': 30.9010, 'lng': 75.8450, 'name': 'Police Commissionerate'},
      {'id': 'pol_div1', 'lat': 30.9160, 'lng': 75.8510, 'name': 'Police Station Div 1'},
      {'id': 'pol_div5', 'lat': 30.9050, 'lng': 75.8280, 'name': 'Police Station Div 5'},
      {'id': 'pol_modeltown', 'lat': 30.8890, 'lng': 75.8390, 'name': 'Model Town Police'},
      {'id': 'pol_sarabha', 'lat': 30.8820, 'lng': 75.8150, 'name': 'Sarabha Nagar Police'},
      // Rajpura & Campus
      {'id': 'raj_civil', 'lat': 30.4842, 'lng': 76.5941, 'name': 'Civil Hospital Rajpura'},
      {'id': 'raj_police', 'lat': 30.4880, 'lng': 76.5980, 'name': 'City Police Station Rajpura'},
      {'id': 'raj_gagan', 'lat': 30.4790, 'lng': 76.5890, 'name': 'Gagan Chowk Emergency Post'},
    ];

    for (final h in havens) {
      heatCircles.add(
        Circle(
          circleId: CircleId('heat_green_${h['id']}'),
          center: LatLng(h['lat'] as double, h['lng'] as double),
          radius: 950,
          fillColor: const Color(0xFF22C55E).withValues(alpha: 0.18),
          strokeColor: const Color(0xFF22C55E).withValues(alpha: 0.45),
          strokeWidth: 1,
        ),
      );
    }

    // 2. Caution / Risk Buffer Zones (Amber/Red) on outer periphery
    final riskBuffers = [
      {'id': 'risk_east', 'lat': 30.9250, 'lng': 75.8950, 'name': 'Industrial Peripheral Bypass'},
      {'id': 'risk_south', 'lat': 30.8520, 'lng': 75.8410, 'name': 'Southern Isolated Canal Corridor'},
      {'id': 'risk_west', 'lat': 30.8750, 'lng': 75.7650, 'name': 'Rural Outer Belt'},
    ];

    for (final r in riskBuffers) {
      heatCircles.add(
        Circle(
          circleId: CircleId('heat_red_${r['id']}'),
          center: LatLng(r['lat'] as double, r['lng'] as double),
          radius: 1300,
          fillColor: const Color(0xFFEF4444).withValues(alpha: 0.12),
          strokeColor: const Color(0xFFEF4444).withValues(alpha: 0.35),
          strokeWidth: 1,
        ),
      );
    }

    return heatCircles;
  }

  Widget _buildHeatmapLegend() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.90),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF22C55E).withValues(alpha: 0.6)),
        boxShadow: const [
          BoxShadow(color: Colors.black45, blurRadius: 8, offset: Offset(0, 2))
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(color: Color(0xFF22C55E), shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          const Text('High Safety (Hospitals/Police)', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
          const SizedBox(width: 10),
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(color: Color(0xFF3B82F6), shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          const Text('Safe Zones', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
          const SizedBox(width: 10),
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(color: Color(0xFFEF4444), shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          const Text('Risk Buffer', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  // ── Build ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final currentUserId = SupabaseService.client.auth.currentUser?.id;
    final mq = MediaQuery.of(context);

    ref.listen<AsyncValue<List<MemberLocationModel>>>(
        familyLocationsProvider, (_, next) {
      next.whenData(
          (locs) => _updateMapMarkersAnimated(locs, currentUserId));
    });
    ref.listen<AsyncValue<List>>(safeZonesProvider, (_, next) {
      next.whenData((zones) => _updateSafeZoneCircles(zones));
    });
    // Keep _activeSosUserIds in sync with the SOS stream so pins go red instantly
    ref.listen<AsyncValue<List<SosEventModel>>>(activeSosEventsProvider, (_, next) {
      next.whenData((events) {
        final ids = events
            .where((e) => e.resolvedAt == null)
            .map((e) => e.userId)
            .toSet();
        if (mounted && ids != _activeSosUserIds) {
          setState(() => _activeSosUserIds = ids);
          // Bust the marker icon cache for affected users so they redraw
          for (final id in {...ids, ..._activeSosUserIds}) {
            _markerIconCache.removeWhere((k, _) => k.startsWith(id));
          }
          final locs = ref.read(familyLocationsProvider).value ?? [];
          _rebuildMarkers(locs, currentUserId);
        }
      });
    });

    final locationsAsync = ref.watch(familyLocationsProvider);
    final activeJourneyAsync = ref.watch(activeJourneyProvider);

    final activeJourney = activeJourneyAsync.value;
    if (activeJourney != null && (activeJourney.isActive || activeJourney.isOverdue)) {
      if (_currentJourneyRouteId != activeJourney.id) {
        _currentJourneyRouteId = activeJourney.id;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _loadAndDisplayJourneyRoute(activeJourney);
        });
      }
    } else if (activeJourney == null && _currentJourneyRouteId != null) {
      _currentJourneyRouteId = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(activeSafeRouteProvider.notifier).clear();
      });
    }

    const dockHeight = 72.0;

    return Scaffold(
      backgroundColor: _bgPage,
      extendBodyBehindAppBar: false,
      appBar: AppBar(
        backgroundColor: AppTheme.primaryDark,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          'Family Map',
          style: TextStyle(
            color: _textPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 18,
            letterSpacing: -0.2,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Tooltip(
              message: 'Refresh locations',
              child: AppBounce(
                scaleFactor: 0.90,
                onTap: _manualRefresh,
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: AppTheme.cardBorder, width: 1.2),
                    color: AppTheme.surfaceDark,
                  ),
                  child: _isRefreshing
                      ? const Padding(
                          padding: EdgeInsets.all(8),
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: _accent),
                        )
                      : const Icon(Icons.refresh_rounded,
                          color: _textSecondary, size: 18),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Tooltip(
              message: 'Journey History',
              child: AppBounce(
                scaleFactor: 0.90,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const JourneyHistoryScreen()),
                ),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: AppTheme.cardBorder, width: 1.2),
                    color: AppTheme.surfaceDark,
                  ),
                  child: const Icon(Icons.history_rounded,
                      color: _textSecondary, size: 18),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Tooltip(
              message: 'Nearest Safe Haven',
              child: AppBounce(
                scaleFactor: 0.90,
                onTap: _findAndNavigateToNearestHaven,
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: AppTheme.safeGreen.withValues(alpha: 0.5), width: 1.2),
                    color: AppTheme.safeGreen.withValues(alpha: 0.15),
                  ),
                  child: const Icon(Icons.shield_outlined,
                      color: AppTheme.safeGreen, size: 18),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Tooltip(
              message: _showSafetyHeatmap ? 'Hide Safety Heatmap' : 'Show Safety Heatmap',
              child: AppBounce(
                scaleFactor: 0.90,
                onTap: () => setState(() => _showSafetyHeatmap = !_showSafetyHeatmap),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _showSafetyHeatmap ? AppTheme.safeGreen : AppTheme.cardBorder,
                      width: 1.2,
                    ),
                    color: _showSafetyHeatmap
                        ? AppTheme.safeGreen.withValues(alpha: 0.25)
                        : AppTheme.surfaceDark,
                  ),
                  child: Icon(
                    Icons.local_fire_department_rounded,
                    color: _showSafetyHeatmap ? AppTheme.safeGreen : _textSecondary,
                    size: 18,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Tooltip(
              message: 'Add Safe Zone',
              child: AppBounce(
                scaleFactor: 0.90,
                onTap: () => _showAddSafeZoneDialog(context),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: AppTheme.cardBorder, width: 1.2),
                    color: AppTheme.surfaceDark,
                  ),
                  child: const Icon(Icons.add_location_alt_outlined,
                      color: _textSecondary, size: 18),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          _buildMap(currentUserId),
          Positioned(
            top: 10,
            left: 0,
            right: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_showSafetyHeatmap)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Center(child: _buildHeatmapLegend()),
                  ),
                _buildSosBanner(mq),
                if (ref.watch(activeSafeRouteProvider) != null &&
                    ref.watch(activeSafeRouteProvider)!.destination.type != 'custom_journey')
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                    child: _buildSafeHavenBanner(ref.watch(activeSafeRouteProvider)!),
                  ),
                const ActiveJourneyCard(),
              ],
            ),
          ),
          // Recenter FAB — sits above the status strip with gap
          Positioned(
            right: 14,
            bottom: (locationsAsync.value?.isNotEmpty ?? false)
                ? (dockHeight + 104 + 16)
                : (dockHeight + 16),
            child: _buildRecenterButton(locationsAsync),
          ),
          // Horizontal status strip — above the bottom dock
          Positioned(
            left: 0,
            right: 0,
            bottom: dockHeight + 8,
            child: _buildStatusStrip(locationsAsync, currentUserId),
          ),
          // Bottom dock — pinned at bottom of map screen
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _buildBottomDock(activeJourneyAsync, context),
          ),
        ],
      ),
    );
  }

  // ── Map ──────────────────────────────────────────────────────────────────

  Widget _buildMap(String? currentUserId) {
    const initialCenter = LatLng(20.5937, 78.9629); // center of India
    final activeSafeRoute = ref.watch(activeSafeRouteProvider);

    Set<Polyline> polylines = {};
    Set<Marker> allMarkers = Set<Marker>.from(_markers);

    if (activeSafeRoute != null) {
      final isCustomJourney = activeSafeRoute.destination.type == 'custom_journey';
      polylines.add(
        Polyline(
          polylineId: const PolylineId('dynamic_safe_route'),
          points: activeSafeRoute.polylinePoints,
          color: isCustomJourney ? const Color(0xFF3B82F6) : const Color(0xFF22C58E),
          width: 6,
          jointType: JointType.round,
          startCap: Cap.roundCap,
          endCap: Cap.roundCap,
        ),
      );

      final haven = activeSafeRoute.destination;
      allMarkers.add(
        Marker(
          markerId: MarkerId('dest_${haven.id}'),
          position: LatLng(haven.lat, haven.lng),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            isCustomJourney
                ? BitmapDescriptor.hueRose
                : (haven.isPolice ? BitmapDescriptor.hueAzure : BitmapDescriptor.hueRed),
          ),
          infoWindow: InfoWindow(
            title: haven.name,
            snippet:
                '${(activeSafeRoute.distanceMeters / 1000.0).toStringAsFixed(1)} km • Best & Safest Path',
          ),
        ),
      );
    }

      final Set<Circle> allCircles = Set<Circle>.from(_safeZoneCircles);
      if (_showSafetyHeatmap) {
        allCircles.addAll(_generateSafetyHeatmapCircles());
      }

      return GoogleMap(
        initialCameraPosition:
            const CameraPosition(target: initialCenter, zoom: 5.0),
        onMapCreated: (controller) {
          _googleMapController = controller;
          _mapCreated = true;
          final locs = ref.read(familyLocationsProvider).value ?? [];
          if (locs.isNotEmpty && !_hasFittedBounds) {
            _hasFittedBounds = true;
            _fitAllMembers(locs);
            _updateMapMarkersAnimated(locs, currentUserId);
          }
        },
        onCameraMove: (pos) => _currentCameraCenter = pos.target,
        myLocationEnabled: false,
        myLocationButtonEnabled: false,
        zoomControlsEnabled: false,
        markers: allMarkers,
        circles: allCircles,
        polylines: polylines,
      );
  }

  Widget _buildSafeHavenBanner(SafeRouteResult route) {
    final dest = route.destination;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF22C58E), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF22C58E).withValues(alpha: 0.15),
            ),
            child: Icon(
              dest.isPolice ? Icons.local_police : Icons.local_hospital,
              color: const Color(0xFF22C58E),
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  dest.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  '${route.distanceMeters.toStringAsFixed(0)}m • ~${route.durationMinutes.toStringAsFixed(0)} mins walk',
                  style: const TextStyle(
                    color: Color(0xFF22C58E),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, color: Colors.white70, size: 20),
            onPressed: () =>
                ref.read(activeSafeRouteProvider.notifier).clear(),
          ),
        ],
      ),
    );
  }

  Future<void> _findAndNavigateToNearestHaven() async {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Scanning for nearest real-time Safe Haven...'),
        duration: Duration(seconds: 2),
        backgroundColor: Color(0xFF1E1E1E),
      ),
    );

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please enable GPS / Location on your device.'),
            backgroundColor: Colors.redAccent,
          ),
        );
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Location permission denied.'),
              backgroundColor: Colors.redAccent,
            ),
          );
          return;
        }
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
      final service = ref.read(safeHavenServiceProvider);
      final havens = await service.getNearestHavens(position, k: 1);

      if (havens.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No emergency facilities found nearby.'),
            backgroundColor: Colors.redAccent,
          ),
        );
        return;
      }

      final nearest = havens.first;
      final route = await service.getSafeRoute(position, nearest);

      if (route != null && mounted) {
        ref.read(activeSafeRouteProvider.notifier).setRoute(route);

        if (_googleMapController != null) {
          final southWest = LatLng(
            math.min(position.latitude, nearest.lat),
            math.min(position.longitude, nearest.lng),
          );
          final northEast = LatLng(
            math.max(position.latitude, nearest.lat),
            math.max(position.longitude, nearest.lng),
          );
          _googleMapController!.animateCamera(
            CameraUpdate.newLatLngBounds(
              LatLngBounds(southwest: southWest, northeast: northEast),
              80.0,
            ),
          );
        }
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Safe Haven search failed: $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  // ── Recenter FAB ─────────────────────────────────────────────────────────
  // Styled to match the circular appbar icon buttons used elsewhere.

  Widget _buildRecenterButton(
      AsyncValue<List<MemberLocationModel>> locationsAsync) {
    return Tooltip(
      message: 'Fit all members',
      child: AppBounce(
        scaleFactor: 0.90,
        onTap: () {
          final locs = locationsAsync.value ?? [];
          if (locs.isNotEmpty) _fitAllMembers(locs);
        },
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppTheme.surfaceDark,
            border: Border.all(color: AppTheme.cardBorder, width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: const Icon(
            Icons.center_focus_strong_rounded,
            color: _textPrimary,
            size: 20,
          ),
        ),
      ),
    );
  }

  // ── Horizontal status strip ───────────────────────────────────────────────
  // Cards are responsive-width so ~3 fit on any phone with a hint of a 4th.

  Widget _buildStatusStrip(
    AsyncValue<List<MemberLocationModel>> locationsAsync,
    String? currentUserId,
  ) {
    return locationsAsync.when(
      data: (locations) {
        if (locations.isEmpty) return const SizedBox.shrink();
        return SizedBox(
          // Tall enough for avatar + name + status + battery without overflow
          height: 104,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            itemCount: locations.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) =>
                _buildStatusCard(locations[i], currentUserId),
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
    );
  }

  Widget _buildStatusCard(MemberLocationModel loc, String? currentUserId) {
    final isMe = loc.userId == currentUserId;
    final hasSos = _activeSosUserIds.contains(loc.userId);
    final color = hasSos ? _accentRed : _colorForUser(loc.userId, isMe: isMe);
    final status = _classifySpeed(loc.speed);
    final initials = loc.profile?.fullName.trim().isNotEmpty == true
        ? loc.profile!.fullName.trim()[0].toUpperCase()
        : '?';
    final name = isMe ? 'You' : (loc.profile?.fullName ?? 'Unknown');
    final statusDotColor = hasSos ? _accentRed : _statusColor(status);
    final statusText = hasSos ? '\u26a0\ufe0f SOS Active' : _statusLabel(status);
    final batteryText = '${loc.batteryLevel}%';
    final batteryColor = loc.batteryLevel > 30
        ? _accentGreen
        : loc.batteryLevel > 15
            ? const Color(0xFFF59E0B)
            : _accentRed;

    return AppBounce(
      scaleFactor: 0.95,
      onTap: () {
        _googleMapController?.animateCamera(
          CameraUpdate.newLatLngZoom(
            LatLng(loc.latitude, loc.longitude),
            16.0,
          ),
        );
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Responsive: ~3 fully visible + hint of 4th on any phone width
          final screenW = MediaQuery.of(context).size.width;
          final cardW = ((screenW - 28) / 3.4).clamp(90.0, 130.0);
          return Container(
            width: cardW,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: hasSos ? const Color(0xFF38141C) : AppTheme.surfaceDark,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: hasSos ? _accentRed : AppTheme.cardBorder,
                width: hasSos ? 1.5 : 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.18),
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Text(
                          initials,
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: statusDotColor,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: statusDotColor.withValues(alpha: 0.6),
                            blurRadius: 4,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  statusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: statusDotColor,
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 1),
                Row(
                  children: [
                    Icon(
                      loc.isCharging
                          ? Icons.bolt_rounded
                          : (loc.batteryLevel <= 15
                              ? Icons.battery_alert_rounded
                              : Icons.battery_full_rounded),
                      size: 10,
                      color: loc.batteryLevel <= 15 && !loc.isCharging
                          ? const Color(0xFFEF4444)
                          : batteryColor,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      loc.batteryLevel <= 15 && !loc.isCharging
                          ? '$batteryText ⚠️'
                          : batteryText,
                      style: TextStyle(
                        color: loc.batteryLevel <= 15 && !loc.isCharging
                            ? const Color(0xFFEF4444)
                            : batteryColor,
                        fontSize: 9,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ── SOS banner ────────────────────────────────────────────────────────────

  Widget _buildSosBanner(MediaQueryData mq) {
    return Consumer(
      builder: (ctx, r, _) {
        final sosAsync = r.watch(activeSosEventsProvider);
        final locsAsync = r.watch(familyLocationsProvider);
        return sosAsync.when(
          data: (events) {
            // BUG FIX (2b): Only show the banner for events that are NOT yet
            // resolved. The stream filters by 24h window but NOT by resolved_at,
            // so leftover test rows with resolved_at = null kept the banner up.
            final activeEvents =
                events.where((e) => e.resolvedAt == null).toList();
            if (activeEvents.isEmpty) return const SizedBox.shrink();
            final event = activeEvents.first;

            // Resolve the triggering member's display name from loaded locations
            final locs = locsAsync.value ?? [];
            final triggeringLoc = locs
                .where((l) => l.userId == event.userId)
                .firstOrNull;
            final triggerName = triggeringLoc?.profile?.fullName ??
                (event.userId ==
                        SupabaseService.client.auth.currentUser?.id
                    ? 'You'
                    : 'A member');

            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: _accentRed,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                        color: _accentRed.withValues(alpha: 0.5),
                        blurRadius: 16)
                  ],
                ),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded,
                        color: Colors.white, size: 28),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$triggerName\'s SOS was triggered',
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 14),
                          ),
                          Text(event.formattedActivationSource,
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 12)),
                        ],
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        backgroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: () async {
                        await SosRepository().resolveSos(event.id);
                      },
                      child: Text(
                        event.userId == SupabaseService.client.auth.currentUser?.id ? 'I am Safe' : 'Resolve',
                        style: const TextStyle(color: _accentRed, fontWeight: FontWeight.bold, fontSize: 11),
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
      },
    );
  }

  // ── Bottom dock ───────────────────────────────────────────────────────────

  Widget _buildBottomDock(
      AsyncValue<ActiveJourneyModel?> activeJourneyAsync,
      BuildContext context) {
    return Container(
      height: 72,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark,
        border: const Border(
          top: BorderSide(color: AppTheme.cardBorder, width: 1.2),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 16,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: activeJourneyAsync.when(
        data: (journey) {
          if (journey != null &&
              (journey.isActive || journey.isOverdue)) {
            return _endJourneyButton(journey);
          }
          return _startJourneyButton(context);
        },
        loading: () => _startJourneyButton(context),
        error: (_, e) => _startJourneyButton(context),
      ),
    );
  }

  Widget _startJourneyButton(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: AppBounce(
        scaleFactor: 0.97,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.safeGreen,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            elevation: 0,
          ),
          onPressed: () {
            showModalBottomSheet(
              context: context,
              backgroundColor: Colors.transparent,
              isScrollControlled: true,
              useSafeArea: true,
              builder: (_) => const StartJourneyDialog(),
            );
          },
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.directions_walk_rounded, size: 20, color: Colors.white),
              SizedBox(width: 8),
              Text(
                'Start Safe Journey',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  letterSpacing: 0.3,
                ),
              ),
              SizedBox(width: 6),
              Icon(Icons.arrow_forward_rounded, size: 16, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }

  Widget _endJourneyButton(ActiveJourneyModel journey) {
    return SizedBox(
      width: double.infinity,
      child: AppBounce(
        scaleFactor: 0.97,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.safeGreen,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            elevation: 0,
          ),
          onPressed: () async {
            final duration = DateTime.now().difference(journey.createdAt);
            double plannedDistKm = 5.0;
            final safeRoute = ref.read(activeSafeRouteProvider);
            if (safeRoute != null && safeRoute.distanceMeters > 0) {
              plannedDistKm = safeRoute.distanceMeters / 1000.0;
            } else {
              final cur = locationService.currentPosition;
              if (cur != null) {
                plannedDistKm = math.max(
                  1.0,
                  Geolocator.distanceBetween(
                        cur.latitude,
                        cur.longitude,
                        journey.destinationLat,
                        journey.destinationLng,
                      ) /
                      1000.0,
                );
              }
            }

            final scorecard = SafeTransitAiService().generateTripScorecard(
              plannedDistanceKm: plannedDistKm,
              actualDistanceKm: plannedDistKm,
              tripDuration: duration.inMinutes > 0
                  ? duration
                  : const Duration(minutes: 5),
              idleMinutes: 0,
              anomalyCount: 0,
              destinationName: journey.destinationName,
            );

            ref.read(activeSafeRouteProvider.notifier).clear();
            await ref
                .read(journeyRepositoryProvider)
                .completeJourney(journey.id);

            if (mounted) {
              _showArrivalScorecardDialog(context, scorecard);
            }
          },
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.check_circle_rounded, size: 20, color: Colors.white),
              SizedBox(width: 8),
              Text(
                'I Arrived Safely',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  letterSpacing: 0.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showArrivalScorecardDialog(BuildContext context, TripSafetyScorecard card) {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surfaceDark,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: AppTheme.cardBorder, width: 1.2),
        ),
        contentPadding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: AppTheme.safeGreen.withValues(alpha: 0.15),
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppTheme.safeGreen.withValues(alpha: 0.4),
                  width: 2,
                ),
              ),
              child: const Icon(
                Icons.verified_rounded,
                color: AppTheme.safeGreen,
                size: 34,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              card.title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              card.subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppTheme.textMuted,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
              decoration: BoxDecoration(
                color: AppTheme.surfaceElevated,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.cardBorder),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _scorecardMetric(
                    label: 'Safety Score',
                    value: '${card.safetyScore}/100',
                    color: AppTheme.safeGreen,
                  ),
                  Container(width: 1, height: 32, color: AppTheme.cardBorder),
                  _scorecardMetric(
                    label: 'Adherence',
                    value: '${card.routeAdherencePercent.toStringAsFixed(0)}%',
                    color: AppTheme.accentBlue,
                  ),
                  Container(width: 1, height: 32, color: AppTheme.cardBorder),
                  _scorecardMetric(
                    label: 'Distance',
                    value: '${card.distanceKm.toStringAsFixed(1)} km',
                    color: AppTheme.accentLime,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.safeGreen.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppTheme.safeGreen.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.mark_email_read_rounded,
                      color: AppTheme.safeGreen, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Family Circle notified: "Arrived safely!"',
                      style: TextStyle(
                        color: AppTheme.safeGreen.withValues(alpha: 0.95),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: AppBounce(
                scaleFactor: 0.97,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.safeGreen,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 0,
                  ),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text(
                    'Done',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _scorecardMetric({
    required String label,
    required String value,
    required Color color,
  }) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(
            color: AppTheme.textMuted,
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  // ── Safe zone dialog ──────────────────────────────────────────────────────

  void _showAddSafeZoneDialog(BuildContext context) {
    if (_currentCameraCenter == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Pan the map first to choose a location')),
      );
      return;
    }
    final center = _currentCameraCenter!;
    final nameController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) {
        double radius = 200.0;
        return StatefulBuilder(
          builder: (context, setS) => AlertDialog(
            backgroundColor: _bgCard,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20)),
            title: const Text('Add a Safe Zone',
                style: TextStyle(
                    color: _textPrimary, fontWeight: FontWeight.w700)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'A safe zone is a place your family checks into automatically when they arrive nearby.',
                  style: TextStyle(color: _textSecondary, fontSize: 13),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: nameController,
                  style: const TextStyle(color: _textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Place name (e.g. Home, School)',
                    labelStyle: const TextStyle(color: _textMuted),
                    filled: true,
                    fillColor: _bgCardDk,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: _accent),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Alert distance:',
                        style: TextStyle(
                            color: _textSecondary, fontSize: 13)),
                    Text('${radius.toInt()} metres',
                        style: const TextStyle(
                            color: _accent,
                            fontWeight: FontWeight.w600,
                            fontSize: 13)),
                  ],
                ),
                Slider(
                  value: radius,
                  min: 100,
                  max: 500,
                  divisions: 8,
                  activeColor: _accent,
                  onChanged: (val) => setS(() => radius = val),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel',
                    style: TextStyle(color: _textMuted)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accent,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () async {
                  if (nameController.text.isNotEmpty) {
                    final familyState =
                        ref.read(familyCircleControllerProvider).value;
                    if (familyState is FamilyCircleInCircle) {
                      try {
                        await ref
                            .read(safeZoneRepositoryProvider)
                            .addSafeZone(
                              circleId: familyState.circle.id,
                              name: nameController.text,
                              latitude: center.latitude,
                              longitude: center.longitude,
                              radiusMeters: radius,
                            );
                        ref.invalidate(safeZonesProvider);
                        if (context.mounted) Navigator.pop(context);
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Error: $e')));
                        }
                      }
                    }
                  }
                },
                child: const Text('Save Zone',
                    style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        );
      },
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  String _timeAgo(DateTime dt) {
    final m = DateTime.now().difference(dt).inMinutes;
    if (m == 0) return 'just now';
    if (m < 60) return '$m min ago';
    final h = m ~/ 60;
    return '$h hr ago';
  }


}
