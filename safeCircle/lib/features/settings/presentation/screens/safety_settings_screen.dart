import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/services/lockscreen_sos_service.dart';
import '../../../../shared/widgets/app_bounce.dart';
import '../../../sos/services/emergency_escalation_service.dart';
import '../../../auth/presentation/screens/safety_setup_wizard_screen.dart';
import '../../../auth/presentation/screens/auth_screen.dart';
import '../../../sos/presentation/evidence_vault_screen.dart';
import '../../../../services/evidence_recorder_service.dart';
import '../../../../core/services/supabase_service.dart';

class SafetySettingsScreen extends ConsumerStatefulWidget {
  const SafetySettingsScreen({super.key});

  @override
  ConsumerState<SafetySettingsScreen> createState() =>
      _SafetySettingsScreenState();
}

class _SafetySettingsScreenState extends ConsumerState<SafetySettingsScreen>
    with WidgetsBindingObserver {
  bool _shakeSos = true;
  bool _fallDetection = true;
  bool _lockScreenGuard = false;
  bool _autoDispatch = false;
  String _recordingMode = 'both';
  String? _userPhone;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadSettings();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkLiveServices();
    }
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final shake = prefs.getBool('shake_sos_enabled') ?? true;
    final fall = prefs.getBool('fall_detection_enabled') ?? true;
    final lock = prefs.getBool('lockscreen_guard_enabled') ?? false;
    final phone = prefs.getString('user_phone_number');
    final recMode = prefs.getString('recording_mode') ?? 'both';
    final autoDispatchActive =
        await EmergencyEscalationService().isAccessibilityEnabled();

    if (mounted) {
      setState(() {
        _shakeSos = shake;
        _fallDetection = fall;
        _lockScreenGuard = lock;
        _autoDispatch = autoDispatchActive;
        _userPhone = phone;
        _recordingMode = recMode;
      });
    }
  }

  Future<void> _changeRecordingMode(String mode) async {
    setState(() => _recordingMode = mode);
    await EvidenceRecorderService().setRecordingMode(mode);
    final label = mode == 'camera_only'
        ? 'Video Only'
        : (mode == 'mic_only' ? 'Audio Only' : 'Video & Audio');
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle_rounded,
                  color: Colors.white, size: 18),
              const SizedBox(width: 8),
              Text('3-Tap SOS Recording set to $label'),
            ],
          ),
          duration: const Duration(seconds: 2),
          backgroundColor: AppTheme.safeGreen,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _checkLiveServices() async {
    final autoDispatchActive =
        await EmergencyEscalationService().isAccessibilityEnabled();
    final prefs = await SharedPreferences.getInstance();
    final lock = prefs.getBool('lockscreen_guard_enabled') ?? false;

    if (mounted) {
      setState(() {
        _autoDispatch = autoDispatchActive;
        _lockScreenGuard = lock;
      });
    }
  }

  Future<void> _toggleShake(bool value) async {
    setState(() => _shakeSos = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('shake_sos_enabled', value);
  }

  Future<void> _toggleFall(bool value) async {
    setState(() => _fallDetection = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('fall_detection_enabled', value);
  }

  Future<void> _toggleLockScreenGuard(bool value) async {
    setState(() => _lockScreenGuard = value);
    await LockscreenSosService.toggleGuard(value);
  }

  Future<void> _toggleAutoDispatch(bool value) async {
    if (value) {
      final isAlreadyEnabled =
          await EmergencyEscalationService().isAccessibilityEnabled();
      if (!isAlreadyEnabled) {
        _showAutoDispatchSetupDialog();
      } else {
        setState(() => _autoDispatch = true);
      }
    } else {
      await EmergencyEscalationService().openAccessibilitySettings();
      setState(() => _autoDispatch = false);
    }
  }

  void _showAutoDispatchSetupDialog() {
    final surfaceColor = AppTheme.getSurfaceColor(context);
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);
    final isDark = AppTheme.isDark(context);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E3A8A).withValues(alpha: 0.3) : AppTheme.accentBlueLight,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.send_rounded,
                  color: AppTheme.accentBlue, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Enable Auto-Dispatch',
                style: TextStyle(
                  color: textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Auto-Dispatch sends WhatsApp emergency messages hands-free during an active SOS.\n',
                style: TextStyle(color: textSecondary, fontSize: 13, height: 1.4),
              ),
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF450A0A).withValues(alpha: 0.3) : const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFCA5A5)),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626), size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Important UPI Payment Notice:\nAndroid blocks Google Pay, PhonePe & Paytm payments while ANY Accessibility service is active on your phone. If you use UPI payments regularly, keep this OFF. SafeCircle already sends automatic background SMS & Cloud alerts without needing this permission.',
                        style: TextStyle(color: Color(0xFF991B1B), fontSize: 11.5, height: 1.35, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.getBorderColor(context)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '📱 2 Simple Steps for Xiaomi/Redmi:',
                      style: TextStyle(
                          color: textPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '1️⃣ Tap "Accessibility" below -> Tap "Downloaded apps" -> SafeCircle Auto-Dispatcher -> Turn ON.\n\n'
                      '2️⃣ If Xiaomi shows "Restricted setting" (greyed out):\n'
                      'Tap "App Info (⋮)" below -> Tap the 3 dots (⋮) in the top-right corner -> Tap "Allow restricted settings".',
                      style: TextStyle(
                          color: textSecondary, fontSize: 12.5, height: 1.35),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    EmergencyEscalationService().openAppDetailsSettings();
                  },
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('App Info (⋮)',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    EmergencyEscalationService().openAccessibilitySettings();
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.accentBlue,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Accessibility',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showAboutDialog(BuildContext context) {
    final surfaceColor = AppTheme.getSurfaceColor(context);
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);
    final subtleBg = AppTheme.getSubtleSurfaceColor(context);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                color: AppTheme.emergencyRedLight,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.shield_rounded,
                  color: AppTheme.emergencyRed, size: 24),
            ),
            const SizedBox(width: 12),
            Text(
              'About SafeCircle',
              style: TextStyle(
                color: textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'SafeCircle - Family Safety, Always',
              style: TextStyle(
                color: textPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'SafeCircle provides one-tap SOS alerts, automated WhatsApp dispatch, continuous family geofencing, and fall/crash telemetry to keep your loved ones safe 24/7.',
              style: TextStyle(
                color: textSecondary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: subtleBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Application Version',
                      style: TextStyle(color: textSecondary, fontSize: 13)),
                  Text('v1.0.0 (Production)',
                      style: TextStyle(
                          color: textPrimary,
                          fontWeight: FontWeight.bold,
                          fontSize: 13)),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close',
                style: TextStyle(
                    color: AppTheme.accentBlue, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _confirmSignOut(BuildContext context) {
    final surfaceColor = AppTheme.getSurfaceColor(context);
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Sign Out',
            style: TextStyle(
                color: textPrimary, fontWeight: FontWeight.bold)),
        content: Text(
            'Are you sure you want to sign out from SafeCircle on this device?',
            style: TextStyle(color: textSecondary, fontSize: 14)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel',
                style: TextStyle(color: textSecondary)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await SupabaseService.client.auth.signOut();
              if (mounted) {
                Navigator.of(context, rootNavigator: true).pushReplacement(
                  MaterialPageRoute(builder: (_) => const AuthScreen()),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.emergencyRed,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Sign Out',
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    final isDark = themeMode == ThemeMode.dark;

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
        centerTitle: true,
        title: Text(
          'Safety Settings',
          style: TextStyle(
            color: textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        children: [
          // ─────────────────────────────────────────────────────────────────
          // 1. Appearance / Theme Mode Card (Working Toggle)
          // ─────────────────────────────────────────────────────────────────
          Container(
            decoration: BoxDecoration(
              color: surfaceColor,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: borderColor, width: 1.0),
              boxShadow: [
                BoxShadow(
                  color: shadowColor,
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: _buildSettingTile(
              context: context,
              icon: isDark
                  ? Icons.dark_mode_rounded
                  : Icons.light_mode_rounded,
              iconColor: isDark
                  ? const Color(0xFFA855F7)
                  : const Color(0xFFF59E0B),
              iconBg: isDark
                  ? const Color(0xFF2E1065)
                  : const Color(0xFFFEF3C7),
              title: 'Dark Mode',
              subtitle: isDark
                  ? 'Dark midnight theme enabled'
                  : 'Clean light theme enabled',
              trailing: Switch.adaptive(
                value: isDark,
                onChanged: (val) =>
                    ref.read(themeModeProvider.notifier).toggleTheme(val),
                activeColor: const Color(0xFFA855F7),
                activeTrackColor: const Color(0xFF4C1D95),
              ),
            ),
          ),

          const SizedBox(height: 16),

          // ─────────────────────────────────────────────────────────────────
          // 2. Emergency Sensors & Guards Card
          // ─────────────────────────────────────────────────────────────────
          Container(
            decoration: BoxDecoration(
              color: surfaceColor,
              borderRadius: BorderRadius.circular(22),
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
              children: [
                _buildSettingTile(
                  context: context,
                  icon: Icons.vibration_rounded,
                  iconColor: AppTheme.emergencyRed,
                  iconBg: isDark
                      ? const Color(0xFF450A0A)
                      : AppTheme.emergencyRedLight,
                  title: 'Shake-to-SOS',
                  subtitle: 'Shake your phone 3 times',
                  trailing: Switch.adaptive(
                    value: _shakeSos,
                    onChanged: _toggleShake,
                    activeColor: AppTheme.safeGreen,
                    activeTrackColor: isDark
                        ? const Color(0xFF064E3B)
                        : AppTheme.safeGreenLight,
                  ),
                ),
                _buildDivider(context),
                _buildSettingTile(
                  context: context,
                  icon: Icons.directions_run_rounded,
                  iconColor: AppTheme.emergencyRed,
                  iconBg: isDark
                      ? const Color(0xFF450A0A)
                      : AppTheme.emergencyRedLight,
                  title: 'Fall Detection',
                  subtitle: 'Auto alert on severe fall',
                  trailing: Switch.adaptive(
                    value: _fallDetection,
                    onChanged: _toggleFall,
                    activeColor: AppTheme.safeGreen,
                    activeTrackColor: isDark
                        ? const Color(0xFF064E3B)
                        : AppTheme.safeGreenLight,
                  ),
                ),
                _buildDivider(context),
                _buildSettingTile(
                  context: context,
                  icon: Icons.lock_outline_rounded,
                  iconColor: AppTheme.emergencyRed,
                  iconBg: isDark
                      ? const Color(0xFF450A0A)
                      : AppTheme.emergencyRedLight,
                  title: 'Lock Screen Guard',
                  subtitle: 'Show SOS widget on lock screen',
                  trailing: Switch.adaptive(
                    value: _lockScreenGuard,
                    onChanged: _toggleLockScreenGuard,
                    activeColor: AppTheme.safeGreen,
                    activeTrackColor: isDark
                        ? const Color(0xFF064E3B)
                        : AppTheme.safeGreenLight,
                  ),
                ),
                _buildDivider(context),
                _buildSettingTile(
                  context: context,
                  icon: Icons.send_rounded,
                  iconColor: AppTheme.emergencyRed,
                  iconBg: isDark
                      ? const Color(0xFF450A0A)
                      : AppTheme.emergencyRedLight,
                  title: 'Auto Dispatch (WhatsApp)',
                  subtitle: _autoDispatch
                      ? 'Accessibility ON (Blocks Google Pay & UPI)'
                      : 'Hands-free WhatsApp send (Optional)',
                  trailing: Switch.adaptive(
                    value: _autoDispatch,
                    onChanged: _toggleAutoDispatch,
                    activeColor: AppTheme.safeGreen,
                    activeTrackColor: isDark
                        ? const Color(0xFF064E3B)
                        : AppTheme.safeGreenLight,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.info_outline_rounded, size: 14, color: AppTheme.textMuted),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Note: Google Pay and UPI apps block payments when Accessibility is ON. Keep OFF if you use UPI. Background SMS & Cloud alerts work automatically without it.',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? Colors.white60 : Colors.black54,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          // ─────────────────────────────────────────────────────────────────
          // 3. Evidence Recording & Vault Card (3-Tap SOS Mode & Files)
          // ─────────────────────────────────────────────────────────────────
          Container(
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: surfaceColor,
              borderRadius: BorderRadius.circular(22),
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
                // 1. Evidence Vault Tile
                _buildSettingTile(
                  context: context,
                  icon: Icons.videocam_rounded,
                  iconColor: AppTheme.emergencyRed,
                  iconBg: isDark
                      ? const Color(0xFF450A0A)
                      : AppTheme.emergencyRedLight,
                  title: 'Evidence Vault',
                  subtitle: 'View saved video & audio recordings',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1E3A8A).withValues(alpha: 0.4)
                              : AppTheme.accentBlueLight,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF3B82F6).withValues(alpha: 0.3)
                                : AppTheme.accentBlueBorder,
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Open Vault',
                              style: TextStyle(
                                color: AppTheme.accentBlue,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                            SizedBox(width: 4),
                            Icon(Icons.arrow_forward_rounded,
                                color: AppTheme.accentBlue, size: 14),
                          ],
                        ),
                      ),
                    ],
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const EvidenceVaultScreen()),
                  ),
                ),

                _buildDivider(context),

                // 2. 3-Tap Recording Mode Selector
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.fiber_smart_record_rounded,
                              size: 18,
                              color: isDark
                                  ? const Color(0xFFF87171)
                                  : AppTheme.emergencyRed),
                          const SizedBox(width: 8),
                          Text(
                            '3-Tap SOS Recording Mode',
                            style: TextStyle(
                              color: textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Triggered on 3rd SOS click (1st click sends location)',
                        style: TextStyle(
                          color: textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 12),

                      // 3 Option Pills: Video & Audio, Video Only, Audio Only
                      Row(
                        children: [
                          _buildRecordingModePill(
                            context: context,
                            mode: 'both',
                            label: 'Video & Mic',
                            icon: Icons.videocam_rounded,
                            isSelected: _recordingMode == 'both',
                          ),
                          const SizedBox(width: 8),
                          _buildRecordingModePill(
                            context: context,
                            mode: 'camera_only',
                            label: 'Video Only',
                            icon: Icons.camera_alt_rounded,
                            isSelected: _recordingMode == 'camera_only',
                          ),
                          const SizedBox(width: 8),
                          _buildRecordingModePill(
                            context: context,
                            mode: 'mic_only',
                            label: 'Audio Only',
                            icon: Icons.mic_rounded,
                            isSelected: _recordingMode == 'mic_only',
                          ),
                        ],
                      ),

                      const SizedBox(height: 12),

                      // Storage location indicator note
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1E293B)
                              : AppTheme.surfaceSubtleLight,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: borderColor),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.folder_outlined,
                                size: 16, color: AppTheme.textMuted),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Stored in: App Documents/evidence (Local encrypted storage • synced to cloud)',
                                style: TextStyle(
                                  color: textSecondary,
                                  fontSize: 11.5,
                                  height: 1.3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          // ─────────────────────────────────────────────────────────────────
          // 3. Xiaomi / MIUI Background Optimization Card
          // ─────────────────────────────────────────────────────────────────
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: surfaceColor,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: borderColor, width: 1.0),
              boxShadow: [
                BoxShadow(
                  color: shadowColor,
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1E3A8A)
                            : AppTheme.accentBlueLight,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.battery_charging_full_rounded,
                          color: AppTheme.accentBlue, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Background Reliability Fix',
                            style: TextStyle(
                              color: textPrimary,
                              fontWeight: FontWeight.bold,
                              fontSize: 14.5,
                            ),
                          ),
                          Text(
                            'Prevent Xiaomi/MIUI from sleeping SafeCircle',
                            style: TextStyle(
                              color: textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: AppBounce(
                        scaleFactor: 0.95,
                        onTap: () => EmergencyEscalationService()
                            .requestIgnoreBatteryOptimizations(),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF1E3A8A)
                                : AppTheme.accentBlueLight,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: isDark
                                    ? const Color(0xFF3B82F6)
                                    : AppTheme.accentBlueBorder),
                          ),
                          alignment: Alignment.center,
                          child: const Text(
                            'No Restrictions',
                            style: TextStyle(
                              color: AppTheme.accentBlue,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AppBounce(
                        scaleFactor: 0.95,
                        onTap: () => EmergencyEscalationService()
                            .openAppDetailsSettings(),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF334155)
                                : AppTheme.surfaceSubtleLight,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: borderColor),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'Autostart Settings',
                            style: TextStyle(
                              color: textPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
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

          const SizedBox(height: 18),

          // ─────────────────────────────────────────────────────────────────
          // 4. About & Account Card
          // ─────────────────────────────────────────────────────────────────
          Container(
            decoration: BoxDecoration(
              color: surfaceColor,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: borderColor, width: 1.0),
              boxShadow: [
                BoxShadow(
                  color: shadowColor,
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              children: [
                _buildSettingTile(
                  context: context,
                  icon: Icons.info_outline_rounded,
                  iconColor: AppTheme.accentBlue,
                  iconBg: isDark
                      ? const Color(0xFF1E3A8A)
                      : AppTheme.accentBlueLight,
                  title: 'About SafeCircle',
                  subtitle: 'Production build v1.0.0',
                  trailing: Icon(Icons.chevron_right_rounded,
                      color: AppTheme.getTextMuted(context)),
                  onTap: () => _showAboutDialog(context),
                ),
                _buildDivider(context),
                _buildSettingTile(
                  context: context,
                  icon: Icons.security_rounded,
                  iconColor: AppTheme.safeGreen,
                  iconBg: isDark
                      ? const Color(0xFF064E3B)
                      : AppTheme.safeGreenLight,
                  title: 'Safety Setup Wizard',
                  subtitle: 'Re-run full device protection checks',
                  trailing: Icon(Icons.chevron_right_rounded,
                      color: AppTheme.getTextMuted(context)),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          const SafetySetupWizardScreen(isRevisiting: true),
                    ),
                  ),
                ),
                _buildDivider(context),
                _buildSettingTile(
                  context: context,
                  icon: Icons.logout_rounded,
                  iconColor: AppTheme.emergencyRed,
                  iconBg: isDark
                      ? const Color(0xFF450A0A)
                      : AppTheme.emergencyRedLight,
                  title: 'Sign Out',
                  subtitle: _userPhone != null
                      ? 'Signed in as $_userPhone'
                      : 'Sign out of this device',
                  trailing: Icon(Icons.chevron_right_rounded,
                      color: AppTheme.getTextMuted(context)),
                  onTap: () => _confirmSignOut(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildSettingTile({
    required BuildContext context,
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required String title,
    required String subtitle,
    required Widget trailing,
    VoidCallback? onTap,
  }) {
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: iconColor, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            trailing,
          ],
        ),
      ),
    );
  }

  Widget _buildDivider(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Divider(
      height: 1,
      thickness: 1,
      indent: 68,
      endIndent: 16,
      color: isDark ? const Color(0xFF334155) : AppTheme.borderSubtleLight,
    );
  }

  Widget _buildRecordingModePill({
    required BuildContext context,
    required String mode,
    required String label,
    required IconData icon,
    required bool isSelected,
  }) {
    final isDark = AppTheme.isDark(context);
    final borderColor = AppTheme.getBorderColor(context);

    return Expanded(
      child: AppBounce(
        scaleFactor: 0.95,
        onTap: () => _changeRecordingMode(mode),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark
                    ? const Color(0xFF450A0A)
                    : AppTheme.emergencyRedLight)
                : (isDark
                    ? const Color(0xFF1E293B)
                    : AppTheme.surfaceSubtleLight),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected
                  ? AppTheme.emergencyRed
                  : borderColor,
              width: isSelected ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 20,
                color: isSelected
                    ? AppTheme.emergencyRed
                    : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
              ),
              const SizedBox(height: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  color: isSelected
                      ? AppTheme.emergencyRed
                      : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
