import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'dart:io';
import 'active_journey_card.dart'; // journeyRepositoryProvider
import '../../../family_circle/presentation/controllers/family_circle_controller.dart';
import '../../data/models/safe_zone_model.dart';
import '../../data/safe_zone_repository.dart';
import '../../../../features/location/data/location_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Design tokens
// ─────────────────────────────────────────────────────────────────────────────
const _bgSheet = Color(0xFF1A2640);
const _bgInput = Color(0xFF0F1E32);
const _accent = Color(0xFF3B82F6);
const _accentGreen = Color(0xFF22C55E);
const _textPrimary = Colors.white;
const _textMuted = Color(0xFF64748B);
const _textSecondary = Color(0xFFCBD5E1);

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
      _toast('Pin the destination on the map.');
      return;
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

    final circleState = ref.read(familyCircleControllerProvider).value;
    if (circleState is! FamilyCircleInCircle) return;

    setState(() => _isLoading = true);
    try {
      final journey = await ref.read(journeyRepositoryProvider).startJourney(
        circleId: circleState.circle.id,
        destinationName: _nameController.text.trim(),
        destinationLat: _destinationLatLng!.latitude,
        destinationLng: _destinationLatLng!.longitude,
        expectedArrivalTime: _arrivalTime,
      );
      await locationService.startJourneyTracking(journey.id);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) _toast('Could not start journey. Please try again.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ── Permission logic ───────────────────────────────────────────────────────

  Future<bool> _checkAndRequestPermissions() async {
    // 1. Ensure basic location is granted
    var locStatus = await Permission.locationWhenInUse.status;
    if (!locStatus.isGranted) {
      locStatus = await Permission.locationWhenInUse.request();
      if (!locStatus.isGranted) {
        _toast('Location permission is required to start a journey.');
        return false;
      }
    }

    // 2. Request Always Location for background tracking
    var alwaysStatus = await Permission.locationAlways.status;
    if (!alwaysStatus.isGranted) {
      final wantToGrant = await _showPermissionExplanation(
        title: 'Background Location Needed',
        description:
            'SafeCircle needs "Always" location access to continue tracking your journey securely even when you lock your screen or use other apps.\n\nYour location is strictly shared only with your circle, and tracking stops automatically when you arrive.',
      );
      if (!wantToGrant) return false;
      
      alwaysStatus = await Permission.locationAlways.request();
      if (!alwaysStatus.isGranted) {
        _toast('Background location is strongly recommended for safety.');
        // We can technically proceed, but background tracking won't work perfectly.
        // Let's enforce it for safety.
        return false;
      }
    }

    // 3. Android specific: Battery Optimizations & OEM Whitelist
    if (Platform.isAndroid) {
      var batteryStatus = await Permission.ignoreBatteryOptimizations.status;
      if (!batteryStatus.isGranted) {
        final wantToGrant = await _showPermissionExplanation(
          title: 'Battery Optimization',
          description:
              'Android may aggressively kill the tracker to save battery. Please allow SafeCircle to ignore battery optimizations during active journeys.',
        );
        if (wantToGrant) {
          await Permission.ignoreBatteryOptimizations.request();
        }
      }

      // Check OEM
      try {
        final deviceInfo = DeviceInfoPlugin();
        final androidInfo = await deviceInfo.androidInfo;
        final manufacturer = androidInfo.manufacturer.toLowerCase();
        
        final aggressiveOems = ['xiaomi', 'oppo', 'vivo', 'huawei', 'samsung', 'oneplus'];
        if (aggressiveOems.contains(manufacturer)) {
          final showGuidance = await _showPermissionExplanation(
            title: 'Device Setting Required',
            description:
                'Your $manufacturer device is known to kill tracking apps unexpectedly. For your safety during this journey, please ensure SafeCircle is allowed to run in the background in your device settings.\n\nJourney tracking works best when the app stays open in the background — force-closing it may reduce update frequency.',
          );
          if (showGuidance) {
            await openAppSettings();
          }
        }
      } catch (e) {
        // ignore
      }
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
                return GestureDetector(
                  onTap: () => setState(() {
                    _nameController.text = z.name;
                    _destinationLatLng = LatLng(z.latitude, z.longitude);
                    _destinationMarker = Marker(
                      markerId: const MarkerId('dest'),
                      position: LatLng(z.latitude, z.longitude),
                      icon: BitmapDescriptor.defaultMarkerWithHue(
                          BitmapDescriptor.hueGreen),
                      infoWindow: InfoWindow(title: z.name),
                    );
                  }),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                      color: sel ? _accent : _bgInput,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: sel ? _accent : Colors.white12,
                        width: 1.5,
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
          GestureDetector(
            onTap: () async {
              if (_destinationLatLng == null) {
                final cur = await _getCurrentPosition();
                if (cur != null && mounted) {
                  setState(() => _destinationLatLng = cur);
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
                      : Colors.white12,
                  width: 1.5,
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
          GestureDetector(
            onTap: _pickArrivalTime,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _bgInput,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: _accent.withValues(alpha: 0.4), width: 1.5),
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
        ],
      ),
    );
  }

  // ── Quick time chip ───────────────────────────────────────────────────────

  Widget _quickTimeChip(int minutes, String label) {
    final proposed = DateTime.now().add(Duration(minutes: minutes));
    final diffMins = _arrivalTime.difference(DateTime.now()).inMinutes;
    final isSelected = (diffMins - minutes).abs() <= 1;

    return GestureDetector(
      onTap: () => setState(() => _arrivalTime = proposed),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? _accent : _bgInput,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? _accent : Colors.white12,
            width: 1.5,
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
                    : const Color(0xFF374151),
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                elevation: 0,
              ),
              onPressed: _destinationLatLng != null
                  ? () => setState(() => _showMapPicker = false)
                  : null,
            ),
          ),
        ),
      ],
    );
  }
}
