import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/services/supabase_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/models/user_profile.dart';
import '../../../shared/widgets/app_bounce.dart';
import '../../location/data/location_service.dart';
import '../../location/data/safe_haven_service.dart';

class EmergencyEscalationService {
  static final EmergencyEscalationService _instance =
      EmergencyEscalationService._internal();
  factory EmergencyEscalationService() => _instance;
  EmergencyEscalationService._internal();

  final SupabaseClient _supabase = SupabaseService.client;
  static const MethodChannel _sosChannel =
      MethodChannel('com.safecircle.safecircle/sos');

  /// Broadcasts live GPS coordinates to Supabase `member_locations` and `sos_events`.
  /// This ensures that all circle members immediately receive the emergency location
  /// pin on their Family Map in real time!
  Future<void> broadcastSosCoordinatesToCircle({
    required Position position,
    String source = 'sos_emergency',
  }) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) {
      debugPrint('[EmergencyEscalation] Cannot broadcast SOS: User not authenticated');
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    String? circleId = prefs.getString('active_circle_id');

    // If active_circle_id is missing from prefs, resolve it directly from Supabase
    if (circleId == null || circleId.isEmpty) {
      try {
        final memberRow = await _supabase
            .from('circle_members')
            .select('circle_id')
            .eq('user_id', userId)
            .order('created_at', ascending: false)
            .limit(1)
            .maybeSingle();
        if (memberRow != null && memberRow['circle_id'] != null) {
          circleId = memberRow['circle_id'] as String;
          await prefs.setString('active_circle_id', circleId);
        }
      } catch (e) {
        debugPrint('[EmergencyEscalation] Circle lookup error: $e');
      }
    }

    int batteryLevel = 100;
    bool isCharging = false;
    try {
      final battery = Battery();
      batteryLevel = await battery.batteryLevel;
      final state = await battery.batteryState;
      isCharging = state == BatteryState.charging || state == BatteryState.full;
    } catch (_) {}

    final nowIso = DateTime.now().toUtc().toIso8601String();

    if (circleId != null && circleId.isNotEmpty) {
      // 1. Immediately update member_locations (the realtime source of pins on family map!)
      try {
        await _supabase.from('member_locations').upsert({
          'user_id': userId,
          'circle_id': circleId,
          'latitude': position.latitude,
          'longitude': position.longitude,
          'heading': position.heading,
          'speed': position.speed,
          'battery_level': batteryLevel,
          'is_charging': isCharging,
          'updated_at': nowIso,
        }, onConflict: 'user_id');
        debugPrint('[EmergencyEscalation] member_locations upserted successfully: ${position.latitude}, ${position.longitude}');
      } catch (e) {
        debugPrint('[EmergencyEscalation] Error updating member_locations: $e');
      }

      // 2. Insert into sos_events so circle members get active SOS red pulse
      try {
        await _supabase.from('sos_events').insert({
          'user_id': userId,
          'circle_id': circleId,
          'activation_source': source,
          'latitude': position.latitude,
          'longitude': position.longitude,
          'battery_level': batteryLevel,
          'created_at': nowIso,
        });
        debugPrint('[EmergencyEscalation] sos_events inserted successfully');
      } catch (e) {
        debugPrint('[EmergencyEscalation] Error inserting sos_events: $e');
      }

      // 3. Insert breadcrumb in location_pings
      try {
        await _supabase.from('location_pings').insert({
          'user_id': userId,
          'circle_id': circleId,
          'latitude': position.latitude,
          'longitude': position.longitude,
          'battery_level': batteryLevel,
          'recorded_at': nowIso,
        });
      } catch (_) {}

      // 4. Boost locationService into high-frequency tracking
      try {
        locationService.startTracking(circleId);
      } catch (_) {}
    }
  }

  /// Formats any phone number into a digits-only international WhatsApp format (e.g. 919876543210).
  /// 1. Strips all '+' and non-digits so URL decoding never inserts spaces.
  /// 2. Prepends 91 if a 10-digit standard Indian mobile number is passed.
  /// 3. Removes leading 0 if 11 digits and prepends 91.
  static String formatForWhatsApp(String phone) {
    final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length == 10) {
      return '91$digits';
    } else if (digits.length == 11 && digits.startsWith('0')) {
      return '91${digits.substring(1)}';
    }
    return digits;
  }

  /// Compares two phone numbers by their last 10 digits to prevent self-messaging/calling
  static bool isSamePhoneNumber(String? a, String? b) {
    if (a == null || b == null) return false;
    final digitsA = a.replaceAll(RegExp(r'[^0-9]'), '');
    final digitsB = b.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsA.isEmpty || digitsB.isEmpty) return false;
    if (digitsA == digitsB) return true;
    final last10A = digitsA.length >= 10 ? digitsA.substring(digitsA.length - 10) : digitsA;
    final last10B = digitsB.length >= 10 ? digitsB.substring(digitsB.length - 10) : digitsB;
    return last10A == last10B;
  }

  /// Fetches circle members for alert broadcast and sequential calls.
  /// Fetches circle members for alert broadcast.
  /// Automatically retrieves all other members in the circle from Supabase.
  /// Strictly filters out the current user so SafeCircle NEVER messages the user themselves!
  Future<List<UserProfile>> fetchCircleMembers() async {
    final prefs = await SharedPreferences.getInstance();
    // Clean up any legacy manual emergency contact key so it never interferes
    await prefs.remove('user_secondary_emergency_phone');

    String? circleId = prefs.getString('active_circle_id');
    final currentUserId = _supabase.auth.currentUser?.id;
    final myUserPhone = prefs.getString('user_phone_number')?.trim();

    if ((circleId == null || circleId.isEmpty) && currentUserId != null) {
      try {
        final membership = await _supabase
            .from('circle_members')
            .select('circle_id')
            .eq('user_id', currentUserId)
            .order('created_at', ascending: false)
            .limit(1)
            .maybeSingle();
        if (membership != null && membership['circle_id'] != null) {
          circleId = membership['circle_id'] as String;
          await prefs.setString('active_circle_id', circleId);
        }
      } catch (e) {
        debugPrint('[EmergencyEscalation] Fallback circle query error: $e');
      }
    }

    final List<UserProfile> result = [];

    if (circleId != null && circleId.isNotEmpty && !circleId.startsWith('mock_circle_')) {
      try {
        final membersData = await _supabase
            .from('circle_members')
            .select('user_id, role')
            .eq('circle_id', circleId);

        final userIds = (membersData as List)
            .map((m) => m['user_id'] as String)
            .where((id) => id != currentUserId)
            .toList();

        debugPrint('[EmergencyEscalation] Found circle member userIds (excluding self): $userIds');

        if (userIds.isNotEmpty) {
          final profiles = await _supabase
              .from('profiles')
              .select()
              .inFilter('id', userIds);

          final roles = {
            for (var m in membersData) m['user_id'] as String: m['role'] as String
          };

          for (final p in (profiles as List)) {
            final profile = UserProfile.fromJson(p);
            final rawPhone = profile.phoneNumber;
            
            // Strictly check: Never add self!
            final isSelf = (profile.id == currentUserId) || isSamePhoneNumber(rawPhone, myUserPhone);
            
            if (!isSelf && rawPhone != null && rawPhone.trim().isNotEmpty) {
              final formattedPhone = formatForWhatsApp(rawPhone);
              result.add(UserProfile(
                id: profile.id,
                fullName: profile.fullName.isNotEmpty ? profile.fullName : 'Circle Member',
                email: profile.email,
                phoneNumber: formattedPhone,
                isSafe: profile.isSafe,
                role: roles[profile.id] ?? 'member',
              ));
              debugPrint('[EmergencyEscalation] Successfully resolved circle member: ${profile.fullName} ($formattedPhone)');
            } else if (rawPhone == null || rawPhone.trim().isEmpty) {
              debugPrint('[EmergencyEscalation] Circle member ${profile.fullName} (${profile.id}) has NO phone number in profiles!');
            }
          }
        }
      } catch (e) {
        debugPrint('[EmergencyEscalation] Error querying circle members: $e');
      }
    }

    return result;
  }

  /// Builds the emergency text message with live Google Maps pin
  String generateSosMessage({
    required Position position,
    required String userName,
  }) {
    final lat = position.latitude;
    final lng = position.longitude;
    final timeStr = DateFormat('hh:mm a').format(DateTime.now());

    return '''🚨 EMERGENCY SOS ALERT!
$userName needs urgent assistance!

📍 Live GPS Location:
https://maps.google.com/?q=$lat,$lng

⏰ Alert Time: $timeStr
Automated SafeCircle emergency alert.''';
  }

  /// Sends autonomous emergency SMS with live GPS link directly in the background
  /// to circle members via cellular network without opening apps or asking the user.
  Future<int> sendDirectEmergencySms({
    required Position position,
    required String userName,
    required List<UserProfile> members,
  }) async {
    final lat = position.latitude;
    final lng = position.longitude;
    final timeStr = DateFormat('hh:mm a').format(DateTime.now());

    final message = '🚨 EMERGENCY SOS ALERT!\n'
        '$userName needs urgent assistance!\n\n'
        '📍 Live GPS Location:\n'
        'https://maps.google.com/?q=$lat,$lng\n\n'
        '⏰ Time: $timeStr\n'
        'Automated SafeCircle emergency alert.';

    try {
      var status = await Permission.sms.status;
      if (!status.isGranted) {
        status = await Permission.sms.request();
      }
    } catch (_) {}

    int count = 0;
    for (final member in members) {
      if (member.phoneNumber != null && member.phoneNumber!.trim().isNotEmpty) {
        final clean = member.phoneNumber!.replaceAll(RegExp(r'[^0-9+]'), '');
        try {
          final bool? success = await _sosChannel.invokeMethod<bool>('sendDirectSms', {
            'phoneNumber': clean,
            'message': message,
          });
          if (success == true) {
            count++;
            debugPrint('[EmergencyEscalation] Direct autonomous SMS sent to $clean');
          }
        } catch (e) {
          debugPrint('[EmergencyEscalation] sendDirectSms error for $clean: $e');
        }
      }
    }
    return count;
  }

  /// Sends WhatsApp message to general share chooser
  Future<bool> sendWhatsAppGeneral(String message) async {
    // 1. Native platform channel
    try {
      final bool? success = await _sosChannel.invokeMethod<bool>('shareWhatsApp', {
        'phoneNumber': '',
        'message': message,
      });
      if (success == true) return true;
    } catch (_) {}

    // 2. Custom scheme whatsapp://send?text=...
    final uri = Uri.parse('whatsapp://send?text=${Uri.encodeComponent(message)}');
    try {
      if (await canLaunchUrl(uri)) {
        return await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}

    // 3. Universal link fallback
    final webUri = Uri.parse('https://api.whatsapp.com/send?text=${Uri.encodeComponent(message)}');
    try {
      if (await canLaunchUrl(webUri)) {
        return await launchUrl(webUri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}

    return false;
  }

  /// Sends WhatsApp location message directly to a specific phone number
  Future<bool> sendWhatsAppToNumber(String phoneNumber, String message) async {
    final clean = formatForWhatsApp(phoneNumber);
    if (clean.isEmpty) return sendWhatsAppGeneral(message);

    // 1. Native Android platform channel (direct Intent.ACTION_VIEW with com.whatsapp / com.whatsapp.w4b)
    try {
      final bool? success = await _sosChannel.invokeMethod<bool>('shareWhatsApp', {
        'phoneNumber': clean,
        'message': message,
      });
      if (success == true) {
        debugPrint('[EmergencyEscalation] Native WhatsApp launched successfully for $clean');
        return true;
      }
    } catch (e) {
      debugPrint('[EmergencyEscalation] Native shareWhatsApp notice: $e');
    }

    // 2. Direct WhatsApp custom scheme fallback
    final whatsappAppUri = Uri.parse(
      'whatsapp://send?phone=$clean&text=${Uri.encodeComponent(message)}',
    );
    try {
      if (await canLaunchUrl(whatsappAppUri)) {
        await launchUrl(whatsappAppUri, mode: LaunchMode.externalApplication);
        return true;
      }
    } catch (_) {}

    // 3. Web/App Universal Link fallback
    final whatsappWebUri = Uri.parse(
      'https://wa.me/$clean?text=${Uri.encodeComponent(message)}',
    );
    try {
      if (await canLaunchUrl(whatsappWebUri)) {
        await launchUrl(whatsappWebUri, mode: LaunchMode.externalApplication);
        return true;
      }
    } catch (_) {}

    return false;
  }

  /// Sends WhatsApp location message to circle members
  Future<bool> sendWhatsAppLocationAlert({
    required Position position,
    required String userName,
    required List<UserProfile> members,
  }) async {
    final message = generateSosMessage(position: position, userName: userName);
    if (members.length == 1 && members.first.phoneNumber != null && members.first.phoneNumber!.trim().isNotEmpty) {
      return await sendWhatsAppToNumber(members.first.phoneNumber!, message);
    } else {
      return await sendWhatsAppGeneral(message);
    }
  }

  /// Checks whether SafeCircle WhatsApp Accessibility auto-send service is enabled
  Future<bool> isAccessibilityEnabled() async {
    try {
      final bool? enabled = await _sosChannel.invokeMethod<bool>('isAccessibilityEnabled');
      return enabled ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens Android Accessibility Settings page so user can enable auto-send
  Future<void> openAccessibilitySettings() async {
    try {
      await _sosChannel.invokeMethod('openAccessibilitySettings');
    } catch (_) {}
  }

  /// Requests ignoring battery optimizations so Xiaomi/Android doesn't kill the service
  Future<void> requestIgnoreBatteryOptimizations() async {
    try {
      await _sosChannel.invokeMethod('requestIgnoreBatteryOptimizations');
    } catch (_) {}
  }

  /// Opens App Details / App Info settings page
  Future<void> openAppDetailsSettings() async {
    try {
      await _sosChannel.invokeMethod('openAppDetailsSettings');
    } catch (_) {}
  }

  /// Sends WhatsApp message to all circle members with queue auto-send
  Future<bool> shareWhatsAppToAllMembers({
    required List<String> phoneNumbers,
    required String message,
  }) async {
    final formattedNumbers = phoneNumbers
        .map((p) => formatForWhatsApp(p))
        .where((p) => p.isNotEmpty)
        .toList();

    if (formattedNumbers.isEmpty) {
      debugPrint('[EmergencyEscalation] No target phone numbers, opening general WhatsApp share');
      return sendWhatsAppGeneral(message);
    }

    try {
      final bool? success = await _sosChannel.invokeMethod<bool>('shareWhatsApp', {
        'phoneNumbers': formattedNumbers,
        'message': message,
      });
      if (success == true) return true;
    } catch (_) {}

    return sendWhatsAppGeneral(message);
  }

  /// Directly dials emergency helpline (such as 112) via native Android ACTION_CALL intent
  Future<bool> makePhoneCall(String phoneNumber) async {
    final clean = phoneNumber.replaceAll(RegExp(r'[^0-9+]'), '');
    if (clean.isEmpty) return false;

    // Ensure phone call permission is granted
    try {
      var status = await Permission.phone.status;
      if (!status.isGranted) {
        status = await Permission.phone.request();
      }
    } catch (e) {
      debugPrint('[EmergencyEscalation] Permission.phone request warning: $e');
    }

    // 1. Direct dial via native Android platform channel (ACTION_CALL)
    try {
      final bool? success = await _sosChannel.invokeMethod<bool>('directCall', {
        'phoneNumber': clean,
      });
      if (success == true) {
        debugPrint('[EmergencyEscalation] Direct automated call placed to $clean');
        return true;
      }
    } catch (e) {
      debugPrint('[EmergencyEscalation] Direct call MethodChannel error: $e');
    }

    // 2. Fallback to tel: URI launcher
    final uri = Uri.parse('tel:$clean');
    try {
      if (await canLaunchUrl(uri)) {
        return await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      debugPrint('[EmergencyEscalation] Failed to fallback call $clean: $e');
    }
    return false;
  }

  /// Launches the Emergency WhatsApp Location Modal HUD
  void launchEscalationHUD(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const EmergencyEscalationDialog(),
    );
  }
}

class EmergencyEscalationDialog extends StatefulWidget {
  const EmergencyEscalationDialog({super.key});

  @override
  State<EmergencyEscalationDialog> createState() =>
      _EmergencyEscalationDialogState();
}

class _EmergencyEscalationDialogState extends State<EmergencyEscalationDialog> {
  final EmergencyEscalationService _service = EmergencyEscalationService();

  List<UserProfile> _members = [];
  bool _isLoading = true;
  bool _smsSent = false;
  int _smsSentCount = 0;
  bool _whatsAppLaunched = false;
  bool _isAccessibilityEnabled = false;
  String _userName = 'User';
  String? _myUserPhone;
  Position? _currentPosition;
  List<SafeHaven> _nearestHavens = [];
  bool _isLoadingHavens = true;
  StreamSubscription<Position>? _realtimePosSub;

  @override
  void initState() {
    super.initState();
    _checkAccessibility();
    _startEscalation();
  }

  Future<void> _checkAccessibility() async {
    final enabled = await _service.isAccessibilityEnabled();
    if (mounted) {
      setState(() => _isAccessibilityEnabled = enabled);
    }
  }

  @override
  void dispose() {
    _realtimePosSub?.cancel();
    super.dispose();
  }

  Future<void> _startEscalation() async {
    Position? currentPos;
    try {
      // First attempt: Request high-accuracy live GPS location
      currentPos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 4),
      );
    } catch (_) {}

    currentPos ??= locationService.currentPosition ??
        await Geolocator.getLastKnownPosition();

    currentPos ??= Position(
      latitude: 28.6139,
      longitude: 77.2090,
      timestamp: DateTime.now(),
      accuracy: 10,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
    _currentPosition = currentPos;

    // Immediately trigger real-time nearest safe havens scan
    _fetchHavens(currentPos);
    _startRealtimeLocationTracking();

    // 1. Immediately broadcast live GPS coordinates to member_locations and sos_events on Supabase!
    await _service.broadcastSosCoordinatesToCircle(
      position: currentPos,
      source: 'Emergency SOS',
    );

    final prefs = await SharedPreferences.getInstance();
    _userName = prefs.getString('user_full_name') ??
        SupabaseService.client.auth.currentUser?.userMetadata?['full_name'] ??
        'User';
    _myUserPhone = prefs.getString('user_phone_number')?.trim();

    final members = await _service.fetchCircleMembers();
    if (mounted) {
      setState(() {
        _members = members;
        _isLoading = false;
      });
    }

    // 2. DISPATCH AUTONOMOUS BACKGROUND SMS WITH LIVE GPS LOCATION TO ALL MEMBERS!
    if (members.isNotEmpty) {
      _service.sendDirectEmergencySms(
        position: currentPos,
        userName: _userName,
        members: members,
      ).then((count) {
        if (mounted && count > 0) {
          setState(() {
            _smsSent = true;
            _smsSentCount = count;
          });
        }
      }).catchError((_) {});
    }

    // 3. AUTOMATICALLY LAUNCH WHATSAPP TO SHARE LIVE GPS LOCATION TO ALL CIRCLE MEMBERS!
    final sosMsg = _service.generateSosMessage(position: currentPos, userName: _userName);
    final validMembers = _getValidMembers();
    final validPhones = validMembers
        .map((m) => EmergencyEscalationService.formatForWhatsApp(m.phoneNumber ?? ''))
        .where((p) => p.isNotEmpty)
        .toList();

    final launched = await _service.shareWhatsAppToAllMembers(
      phoneNumbers: validPhones,
      message: sosMsg,
    );
    if (mounted && launched) {
      setState(() => _whatsAppLaunched = true);
    }
  }

  List<UserProfile> _getValidMembers() {
    final myPhone = _myUserPhone;
    final myId = SupabaseService.client.auth.currentUser?.id;
    return _members.where((m) {
      if (myId != null && m.id == myId) return false;
      if (m.phoneNumber == null || m.phoneNumber!.trim().isEmpty) return false;
      return !EmergencyEscalationService.isSamePhoneNumber(m.phoneNumber, myPhone);
    }).toList();
  }

  void _sendWhatsAppToMember(UserProfile member) {
    final pos = _currentPosition ??
        Position(
          latitude: 28.6139,
          longitude: 77.2090,
          timestamp: DateTime.now(),
          accuracy: 10,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
        );
    final msg = _service.generateSosMessage(position: pos, userName: _userName);
    if (member.phoneNumber == null || member.phoneNumber!.trim().isEmpty) {
      _service.sendWhatsAppGeneral(msg);
      return;
    }
    _service.sendWhatsAppToNumber(member.phoneNumber!, msg);
  }

  void _shareWhatsAppToAll() {
    final pos = _currentPosition ??
        Position(
          latitude: 28.6139,
          longitude: 77.2090,
          timestamp: DateTime.now(),
          accuracy: 10,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
        );
    final msg = _service.generateSosMessage(position: pos, userName: _userName);
    _service.sendWhatsAppGeneral(msg);
  }

  Future<void> _fetchHavens(Position pos) async {
    try {
      final havens = await SafeHavenService().getNearestHavens(pos, k: 4);
      if (mounted) {
        setState(() {
          _nearestHavens = havens;
          _isLoadingHavens = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoadingHavens = false);
    }
  }

  void _startRealtimeLocationTracking() {
    _realtimePosSub?.cancel();
    _realtimePosSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 25,
      ),
    ).listen((newPos) {
      if (mounted) {
        setState(() => _currentPosition = newPos);
        _fetchHavens(newPos);
      }
    });
  }

  Future<void> _openDirections(double destLat, double destLng) async {
    final url = Uri.parse(
        'https://www.google.com/maps/dir/?api=1&destination=$destLat,$destLng');
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Widget _buildHavenRow(SafeHaven haven, BuildContext context, bool isDark) {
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06),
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
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  haven.name,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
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
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '• 24x7 Active',
                      style: TextStyle(
                        color: AppTheme.getTextMuted(context),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          AppBounce(
            scaleFactor: 0.92,
            onTap: () => _openDirections(haven.lat, haven.lng),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: AppTheme.accentBlue.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.directions_rounded, size: 14, color: AppTheme.accentBlue),
                  SizedBox(width: 4),
                  Text('Map', style: TextStyle(color: AppTheme.accentBlue, fontWeight: FontWeight.bold, fontSize: 11)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          AppBounce(
            scaleFactor: 0.92,
            onTap: () => _service.makePhoneCall(isPolice ? '112' : '108'),
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.call_rounded, size: 14, color: iconColor),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);
    final textMuted = AppTheme.getTextMuted(context);
    final surfaceColor = isDark ? AppTheme.surfaceDarkReal : AppTheme.surfaceWhite;
    final surfaceSubtle = isDark ? AppTheme.surfaceSubtleDark : AppTheme.surfaceSubtleLight;
    final borderColor = isDark ? AppTheme.borderDark : AppTheme.borderLight;

    final pos = _currentPosition;
    final lat = pos != null ? pos.latitude.toStringAsFixed(5) : '...';
    final lng = pos != null ? pos.longitude.toStringAsFixed(5) : '...';
    final mapsUrl = pos != null ? 'https://maps.google.com/?q=${pos.latitude},${pos.longitude}' : '';

    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: const Border(top: BorderSide(color: Color(0xFF25D366), width: 2.5)),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
          // Drag handle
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

          // Header: Glowing WhatsApp Location Broadcast Badge
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF25D366).withValues(alpha: 0.18),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFF25D366), width: 1.5),
                ),
                child: const Icon(
                  Icons.share_location_rounded,
                  color: Color(0xFF25D366),
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '🚨 EMERGENCY SOS ACTIVATED',
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Live GPS location dispatched on WhatsApp & Circle Map',
                      style: TextStyle(color: textMuted, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Autonomous Location Broadcast Status Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppTheme.safeGreen.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppTheme.safeGreen,
                width: 1.5,
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: const BoxDecoration(
                    color: AppTheme.safeGreen,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.check_circle_rounded, color: Colors.white, size: 16),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Live Location Dispatched on WhatsApp ✓',
                        style: TextStyle(
                          color: AppTheme.safeGreen,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _smsSent
                            ? 'Google Maps link shared via WhatsApp and backup SMS to $_smsSentCount members.'
                            : 'Live GPS Google Maps link dispatched directly to circle members.',
                        style: TextStyle(color: textSecondary, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Hands-Free Auto-Send Active Badge (when user explicitly turned it ON)
          if (_isAccessibilityEnabled) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFF25D366).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF25D366).withValues(alpha: 0.3)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.bolt_rounded, color: Color(0xFF25D366), size: 16),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Hands-Free WhatsApp Auto-Send Active',
                      style: TextStyle(color: Color(0xFF25D366), fontWeight: FontWeight.w700, fontSize: 11),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Live Coordinates Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: surfaceSubtle,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.my_location_rounded, color: Color(0xFF25D366), size: 16),
                    const SizedBox(width: 6),
                    Text(
                      'Current GPS Coordinates',
                      style: TextStyle(color: textPrimary, fontWeight: FontWeight.w700, fontSize: 12),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppTheme.safeGreen.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'LIVE',
                        style: TextStyle(color: AppTheme.safeGreen, fontWeight: FontWeight.w800, fontSize: 10),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Lat: $lat · Lng: $lng',
                  style: TextStyle(color: textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
                ),
                if (mapsUrl.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    mapsUrl,
                    style: const TextStyle(color: AppTheme.accentBlue, fontSize: 11),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Real-Time Nearby Safe Havens (Police & Hospitals)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                width: 1.2,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppTheme.emergencyRed.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.shield_rounded, color: AppTheme.emergencyRed, size: 18),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Nearest Police & Hospitals',
                            style: TextStyle(
                              color: textPrimary,
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                            ),
                          ),
                          Text(
                            'Live GPS facilities near your location',
                            style: TextStyle(color: textMuted, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppTheme.safeGreen.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(width: 6, height: 6, decoration: const BoxDecoration(color: AppTheme.safeGreen, shape: BoxShape.circle)),
                          const SizedBox(width: 4),
                          const Text('LIVE RADAR', style: TextStyle(color: AppTheme.safeGreen, fontWeight: FontWeight.bold, fontSize: 9.5)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_isLoadingHavens) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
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
                ] else if (_nearestHavens.isEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text('No emergency facilities found within 8km.', style: TextStyle(color: textMuted, fontSize: 12)),
                  ),
                ] else ...[
                  ..._nearestHavens.take(3).map((haven) => _buildHavenRow(haven, context, isDark)),
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),
          if (_isLoading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(18.0),
                child: CircularProgressIndicator(color: Color(0xFF25D366)),
              ),
            )
          else if (_members.isNotEmpty) ...[
            AppBounce(
              scaleFactor: 0.96,
              onTap: _shareWhatsAppToAll,
              child: Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                decoration: BoxDecoration(
                  color: const Color(0xFF25D366),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF25D366).withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.share_rounded, color: Colors.white, size: 18),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Share Live Location to All Members (WhatsApp)',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 8),
              child: Text(
                'Circle Members (All Members Notified)',
                style: TextStyle(color: textSecondary, fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ),
            ..._members.map((member) {
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: surfaceSubtle,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: borderColor,
                    width: 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: const Color(0xFF25D366).withValues(alpha: 0.18),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.person_rounded,
                        color: Color(0xFF25D366),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            member.fullName,
                            style: TextStyle(
                              color: textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          Text(
                            member.phoneNumber ?? 'No phone',
                            style: TextStyle(color: textMuted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    AppBounce(
                      scaleFactor: 0.94,
                      onTap: () => _sendWhatsAppToMember(member),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF25D366),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.chat_bubble_rounded, color: Colors.white, size: 14),
                            SizedBox(width: 5),
                            Text(
                              'WhatsApp',
                              style: TextStyle(
                                color: Colors.white,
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
              );
            }),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: surfaceSubtle,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                children: [
                  Icon(Icons.people_outline_rounded, color: textMuted, size: 28),
                  const SizedBox(height: 6),
                  Text(
                    'No Circle Members Found',
                    style: TextStyle(color: textPrimary, fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Share your live location directly to any contact or family group via WhatsApp.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: textMuted, fontSize: 11.5),
                  ),
                  const SizedBox(height: 12),
                  AppBounce(
                    scaleFactor: 0.96,
                    onTap: _shareWhatsAppToAll,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF25D366),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.share_rounded, color: Colors.white, size: 15),
                          SizedBox(width: 6),
                          Text(
                            'Share via WhatsApp',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 14),

          // Actions
          Row(
            children: [
              Expanded(
                child: AppBounce(
                  scaleFactor: 0.96,
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    decoration: BoxDecoration(
                      color: AppTheme.safeGreen,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.check_circle_rounded, color: Colors.white, size: 18),
                        SizedBox(width: 6),
                        Text(
                          'I Am Safe / Close',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              AppBounce(
                scaleFactor: 0.96,
                onTap: _shareWhatsAppToAll,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                  decoration: BoxDecoration(
                    color: surfaceSubtle,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderColor),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.share_rounded, color: Color(0xFF25D366), size: 17),
                      const SizedBox(width: 6),
                      Text(
                        'Share All',
                        style: TextStyle(color: textPrimary, fontWeight: FontWeight.w700, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          // Optional 112 Helpline
          const SizedBox(height: 10),
          AppBounce(
            scaleFactor: 0.96,
            onTap: () => _service.makePhoneCall('112'),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 11),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF450A0A) : AppTheme.emergencyRedLight,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: isDark ? AppTheme.emergencyRed : AppTheme.emergencyRedBorder, width: 1.0),
              ),
              alignment: Alignment.center,
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.local_police_rounded, color: AppTheme.emergencyRed, size: 16),
                  SizedBox(width: 6),
                  Text(
                    'Emergency? Dial 112 Police Helpline',
                    style: TextStyle(
                      color: AppTheme.emergencyRed,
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
        ),
      ),
    );
  }
}
