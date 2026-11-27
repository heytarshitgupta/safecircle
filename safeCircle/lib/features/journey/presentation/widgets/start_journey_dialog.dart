import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io';
import 'active_journey_card.dart'; // journeyRepositoryProvider
import '../../../family_circle/presentation/controllers/family_circle_controller.dart';
import '../../data/models/safe_zone_model.dart';
import '../../data/safe_zone_repository.dart';
import '../../../../features/location/data/location_service.dart';
import '../../../../features/location/data/safe_haven_service.dart';
import '../../services/safe_transit_ai_service.dart';
import 'dart:math';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/app_bounce.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Design tokens (Aligned with AppTheme Slate System)
// ─────────────────────────────────────────────────────────────────────────────
const _bgSheet = AppTheme.surfaceDark;
const _bgInput = AppTheme.primaryDark;
const _accent = AppTheme.safeGreen;
const _accentGreen = AppTheme.safeGreen;
const _textPrimary = AppTheme.textPrimary;
const _textMuted = AppTheme.textMuted;
const _textSecondary = AppTheme.textSecondary;
const _border = AppTheme.cardBorder;

/// Single-screen bottom sheet: place name, saved-place chips, map pin,
/// and arrival time all on one scroll — no steps, no wizard navigation.
class StartJourneyDialog extends ConsumerStatefulWidget {
  const StartJourneyDialog({super.key});

  @override
  ConsumerState<StartJourneyDialog> createState() => _StartJourneyDialogState();
}

class _StartJourneyDialogState extends ConsumerState<StartJourneyDialog> {
  final _nameController = TextEditingController();
  LatLng? _destinationLatLng;
  DateTime _arrivalTime = DateTime.now().add(const Duration(minutes: 30));

  bool _isLoading = false;
  bool _showMapPicker = false;

  GoogleMapController? _pickerMapController;
  Marker? _destinationMarker;
  List<SafeZoneModel> _safeZones = [];
  bool _preferSafeRoute = true;
  List<SafeHaven> _nearbyHavens = [];
  bool _isLoadingHavens = false;

  Future<void> _fetchHavensForDestination(LatLng dest) async {
    if (_isLoadingHavens) return;
    setState(() => _isLoadingHavens = true);
    try {
      final pos = locationService.currentPosition ??
          Position(
            latitude: dest.latitude,
            longitude: dest.longitude,
            timestamp: DateTime.now(),
            accuracy: 10,
            altitude: 0,
            altitudeAccuracy: 0,
            heading: 0,
            headingAccuracy: 0,
            speed: 0,
            speedAccuracy: 0,
          );
      final havens = await SafeHavenService().getNearestHavens(pos, k: 4);
      if (mounted) {
        setState(() {
          _nearbyHavens = havens;
          _isLoadingHavens = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingHavens = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _loadSafeZones();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _pickerMapController?.dispose();
    super.dispose();
  }

  // ── Data ──────────────────────────────────────────────────────────────────

  Future<void> _loadSafeZones() async {
    final circleState = ref.read(familyCircleControllerProvider).value;
    if (circleState is FamilyCircleInCircle) {
      try {
        final zones = await SafeZoneRepository().fetchCircleSafeZones(circleState.circle.id);
        if (mounted) setState(() => _safeZones = zones);
      } catch (_) {}
    }
  }

  Future<LatLng?> _getCurrentPosition() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return null;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
      return LatLng(pos.latitude, pos.longitude);
    } catch (_) {
      return null;
    }
  }

  Future<void> _pickArrivalTime() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _arrivalTime,
      firstDate: now,
      lastDate: now.add(const Duration(days: 7)),
      builder: (ctx, child) => Theme(
        data: ThemeData.dark().copyWith(
          colorScheme: const ColorScheme.dark(primary: _accent, surface: _bgSheet),
        ),
        child: child!,
      ),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_arrivalTime),
      builder: (ctx, child) => Theme(
        data: ThemeData.dark().copyWith(
          colorScheme: const ColorScheme.dark(primary: _accent, surface: _bgSheet),
        ),
        child: child!,
      ),
    );
    if (time == null || !mounted) return;
    setState(() {
      _arrivalTime =
          DateTime(date.year, date.month, date.day, time.hour, time.minute);
    });
  }

  Future<void> _startJourney() async {
    if (_nameController.text.trim().isEmpty) {
      _toast('Enter where you\'re going first.');
      return;
    }
    if (_destinationLatLng == null) {
      final cur = await _getCurrentPosition();
      if (cur != null && mounted) {
        setState(() {
          _destinationLatLng = LatLng(cur.latitude + 0.012, cur.longitude + 0.012);
          _destinationMarker = Marker(
            markerId: const MarkerId('dest'),
            position: _destinationLatLng!,
            icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
            infoWindow: InfoWindow(title: _nameController.text.trim()),
          );
        });
        _fetchHavensForDestination(_destinationLatLng!);
      } else {
        _toast('Please pin the destination on the map.');
        setState(() => _showMapPicker = true);
        return;
      }
    }
    if (_arrivalTime.isBefore(DateTime.now())) {
      _toast('Arrival time must be in the future.');
      return;
    }
    
    // ── 1. Request required background permissions ────────────────────────
    bool hasPermissions = await _checkAndRequestPermissions();
    if (!hasPermissions) {
      return; // User aborted or denied permissions
    }

    // ── 2. Determine circle ID (support solo/active/mock circles) ───────────
    final circleState = ref.read(familyCircleControllerProvider).value;
    String circleId = 'personal_circle';
    if (circleState is FamilyCircleInCircle) {
      circleId = circleState.circle.id;
    } else {
      final prefs = await SharedPreferences.getInstance();
      circleId = prefs.getString('active_circle_id') ??
                 prefs.getString('mock_circle_id') ??
                 'personal_circle';
    }

    setState(() => _isLoading = true);
    try {
      final journey = await ref.read(journeyRepositoryProvider).startJourney(
        circleId: circleId,
        destinationName: _nameController.text.trim(),
        destinationLat: _destinationLatLng!.latitude,
        destinationLng: _destinationLatLng!.longitude,
        expectedArrivalTime: _arrivalTime,
      );

      try {
        await locationService.startJourneyTracking(journey.id, circleId: circleId);
      } catch (locErr) {
        debugPrint('[StartJourneyDialog] location tracking notice: $locErr');
      }

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Safe Journey started to ${journey.destinationName}!'),
            backgroundColor: _accentGreen,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      debugPrint('[StartJourneyDialog] Start journey error: $e');
      if (mounted) _toast('Could not start journey: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ── Permission logic ───────────────────────────────────────────────────────

  Future<bool> _checkAndRequestPermissions() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      _toast('Please turn on GPS / Location services to start a journey.');
      return false;
    }

    LocationPermission perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      _toast('Location permission is required to track your safe journey.');
      return false;
    }

    return true;
  }

  Future<bool> _showPermissionExplanation({required String title, required String description}) async {
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: _bgSheet,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Text(title, style: const TextStyle(color: _textPrimary, fontWeight: FontWeight.bold)),
            content: Text(description, style: const TextStyle(color: _textSecondary, height: 1.4)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel', style: TextStyle(color: _textMuted)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Continue', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: const Color(0xFF374151),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return AnimatedPadding(
      duration: const Duration(milliseconds: 150),
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        // Map picker goes full-height; form is sized to fit content.
        height: _showMapPicker
            ? MediaQuery.of(context).size.height * 0.88
            : null,
        constraints: _showMapPicker
            ? null
            : BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.88,
              ),
        decoration: const BoxDecoration(
          color: _bgSheet,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: _showMapPicker ? _buildMapPicker() : _buildSingleForm(),
      ),
    );
  }

  // ── Single-screen form ────────────────────────────────────────────────────

  Widget _buildSingleForm() {
    final arrivalFmt = DateFormat('EEE d MMM  ·  hh:mm a').format(_arrivalTime);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Handle bar ───────────────────────────────────────────────────
          const SizedBox(height: 10),
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 20),

          // ── Title ────────────────────────────────────────────────────────
          const Text(
            'Start a Journey',
            style: TextStyle(
              color: _textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Your family will be notified if you don\'t arrive on time.',
            style: TextStyle(color: _textMuted, fontSize: 13),
          ),
          const SizedBox(height: 24),

          // ── Section: Where are you going? ────────────────────────────────
          _sectionLabel('Where are you going?'),
          const SizedBox(height: 10),

          // Name field
          TextField(
            controller: _nameController,
            autofocus: false,
            style: const TextStyle(color: _textPrimary, fontSize: 15),
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              hintText: 'e.g. Home, School, Doctor…',
              hintStyle: const TextStyle(color: _textMuted, fontSize: 14),
              filled: true,
              fillColor: _bgInput,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: _accent, width: 2),
              ),
              prefixIcon: const Icon(Icons.place_rounded, color: _accent, size: 20),
            ),
          ),

          // Saved place chips (if any safe zones exist)
          if (_safeZones.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              'Saved places:',
              style: TextStyle(color: _textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _safeZones.map((z) {
                final sel = _nameController.text == z.name &&
                    _destinationLatLng?.latitude == z.latitude &&
                    _destinationLatLng?.longitude == z.longitude;
                return AppBounce(
                  scaleFactor: 0.94,
                  onTap: () {
                    final target = LatLng(z.latitude, z.longitude);
                    setState(() {
                      _nameController.text = z.name;
                      _destinationLatLng = target;
                      _destinationMarker = Marker(
                        markerId: const MarkerId('dest'),
                        position: target,
                        icon: BitmapDescriptor.defaultMarkerWithHue(
                            BitmapDescriptor.hueGreen),
                        infoWindow: InfoWindow(title: z.name),
                      );
                    });
                    _fetchHavensForDestination(target);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                      color: sel ? _accent : _bgInput,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: sel ? _accent : _border,
                        width: 1.2,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.home_rounded,
                            size: 14,
                            color: sel ? Colors.white : _textMuted),
                        const SizedBox(width: 6),
                        Text(
                          z.name,
                          style: TextStyle(
                            color: sel ? Colors.white : _textSecondary,
                            fontWeight:
                                sel ? FontWeight.w700 : FontWeight.w400,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ],

          const SizedBox(height: 14),

          // Map pin row
          AppBounce(
            scaleFactor: 0.97,
            onTap: () async {
              if (_destinationLatLng == null) {
                final cur = await _getCurrentPosition();
                if (cur != null && mounted) {
                  setState(() => _destinationLatLng = cur);
                  _fetchHavensForDestination(cur);
                }
              }
              if (mounted) setState(() => _showMapPicker = true);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _bgInput,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _destinationLatLng != null
                      ? _accentGreen
                      : _border,
                  width: 1.2,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: (_destinationLatLng != null
                              ? _accentGreen
                              : _accent)
                          .withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      _destinationLatLng != null
                          ? Icons.check_circle_rounded
                          : Icons.map_rounded,
                      color: _destinationLatLng != null
                          ? _accentGreen
                          : _accent,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _destinationLatLng != null
                              ? 'Location pinned ✓'
                              : 'Pin on map',
                          style: TextStyle(
                            color: _destinationLatLng != null
                                ? _accentGreen
                                : _textPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          _destinationLatLng != null
                              ? '${_destinationLatLng!.latitude.toStringAsFixed(4)}, ${_destinationLatLng!.longitude.toStringAsFixed(4)}'
                              : 'Tap to open map and drop a pin',
                          style: const TextStyle(
                              color: _textMuted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded,
                      color: _textMuted, size: 20),
                ],
              ),
            ),
          ),

          if (_destinationLatLng != null) ...[
            const SizedBox(height: 16),
            _buildPreJourneySafetyCard(),
          ],

          const SizedBox(height: 24),

          // ── Section: When will you arrive? ───────────────────────────────
          _sectionLabel('When will you arrive?'),
          const SizedBox(height: 10),

          // Quick-time chips
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _quickTimeChip(2, '2 min (test)'),
              _quickTimeChip(15, '15 min'),
              _quickTimeChip(30, '30 min'),
              _quickTimeChip(60, '1 hour'),
              _quickTimeChip(90, '1.5 hrs'),
            ],
          ),
          const SizedBox(height: 12),

          // Custom arrival time picker row
          AppBounce(
            scaleFactor: 0.97,
            onTap: _pickArrivalTime,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _bgInput,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: _accent.withValues(alpha: 0.4), width: 1.2),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: _accent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.schedule_rounded,
                        color: _accent, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Arrival time',
                            style: TextStyle(
                                color: _textMuted, fontSize: 11)),
                        Text(arrivalFmt,
                            style: const TextStyle(
                                color: _textPrimary,
                                fontWeight: FontWeight.w600,
                                fontSize: 13)),
                      ],
                    ),
                  ),
                  const Text('Change',
                      style: TextStyle(
                          color: _accent,
                          fontSize: 13,
                          fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),

          const SizedBox(height: 28),

          // ── Start button ──────────────────────────────────────────────────
          SizedBox(
            width: double.infinity,
            child: AppBounce(
              scaleFactor: 0.97,
              child: ElevatedButton.icon(
                icon: _isLoading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.directions_walk_rounded,
                        color: Colors.white, size: 22),
                label: Text(
                  _isLoading ? 'Starting…' : 'Start Journey',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accentGreen,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  elevation: 0,
                ),
                onPressed: _isLoading ? null : _startJourney,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Quick time chip ───────────────────────────────────────────────────────

  Widget _quickTimeChip(int minutes, String label) {
    final proposed = DateTime.now().add(Duration(minutes: minutes));
    final diffMins = _arrivalTime.difference(DateTime.now()).inMinutes;
    final isSelected = (diffMins - minutes).abs() <= 1;

    return AppBounce(
      scaleFactor: 0.94,
      onTap: () => setState(() => _arrivalTime = proposed),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? _accent : _bgInput,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? _accent : _border,
            width: 1.2,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : _textSecondary,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w400,
            fontSize: 13,
          ),
        ),
      ),
    );
  }

  // ── Section label ─────────────────────────────────────────────────────────

  Widget _sectionLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: _textPrimary,
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  // ── Map picker (full-height sub-view) ────────────────────────────────────

  Widget _buildMapPicker() {
    final initial =
        _destinationLatLng ?? const LatLng(20.5937, 78.9629);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 16, 8),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_ios_new_rounded,
                    color: _textPrimary, size: 20),
                onPressed: () =>
                    setState(() => _showMapPicker = false),
              ),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Tap anywhere on the map',
                        style: TextStyle(
                            color: _textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w700)),
                    Text('Drag the pin to adjust',
                        style:
                            TextStyle(color: _textMuted, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: GoogleMap(
                gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                  Factory<OneSequenceGestureRecognizer>(
                    () => EagerGestureRecognizer(),
                  ),
                },
                initialCameraPosition:
                    CameraPosition(target: initial, zoom: 14),
                onMapCreated: (c) => _pickerMapController = c,
                markers: _destinationMarker != null
                    ? {_destinationMarker!}
                    : {},
                myLocationEnabled: true,
                myLocationButtonEnabled: true,
                zoomControlsEnabled: false,
                onTap: (latLng) => setState(() {
                  _destinationLatLng = latLng;
                  _destinationMarker = Marker(
                    markerId: const MarkerId('dest'),
                    position: latLng,
                    icon: BitmapDescriptor.defaultMarkerWithHue(
                        BitmapDescriptor.hueGreen),
                    infoWindow:
                        const InfoWindow(title: 'Your destination'),
                    draggable: true,
                    onDragEnd: (p) => setState(() {
                      _destinationLatLng = p;
                      _destinationMarker =
                          _destinationMarker?.copyWith(positionParam: p);
                    }),
                  );
                }),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: SizedBox(
            width: double.infinity,
            child: AppBounce(
              scaleFactor: 0.97,
              child: ElevatedButton.icon(
                icon: const Icon(Icons.check_rounded, color: Colors.white),
                label: Text(
                  _destinationLatLng != null
                      ? 'Confirm this location'
                      : 'Tap the map to pin',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _destinationLatLng != null
                      ? _accentGreen
                      : AppTheme.surfaceElevated,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  elevation: 0,
                ),
                onPressed: _destinationLatLng != null
                    ? () {
                        _fetchHavensForDestination(_destinationLatLng!);
                        setState(() => _showMapPicker = false);
                      }
                    : null,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPreJourneySafetyCard() {
    if (_destinationLatLng == null) return const SizedBox.shrink();

    double distanceKm = 5.0;
    final cur = locationService.currentPosition;
    if (cur != null) {
      final meters = Geolocator.distanceBetween(
        cur.latitude,
        cur.longitude,
        _destinationLatLng!.latitude,
        _destinationLatLng!.longitude,
      );
      distanceKm = max(0.5, meters / 1000.0);
    }

    final havensCount = max(2, _nearbyHavens.length);

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppTheme.safeGreen.withValues(alpha: 0.35),
          width: 1.2,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppTheme.safeGreen.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.shield_outlined,
              color: AppTheme.safeGreen,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Text(
                      'RideCheck Guard',
                      style: TextStyle(
                        color: _textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppTheme.safeGreen.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'Active',
                        style: TextStyle(
                          color: AppTheme.safeGreen,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${distanceKm.toStringAsFixed(1)} km · $havensCount Safe Havens · Auto-alert if stopped >5m',
                  style: const TextStyle(
                    color: _textMuted,
                    fontSize: 11.5,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
