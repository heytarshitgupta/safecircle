import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/services/supabase_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/app_bounce.dart';
import '../../../../shared/widgets/home_shell.dart';
import '../../../sos/services/emergency_escalation_service.dart';

class SafetySetupWizardScreen extends StatefulWidget {
  final bool isRevisiting;

  const SafetySetupWizardScreen({
    super.key,
    this.isRevisiting = false,
  });

  @override
  State<SafetySetupWizardScreen> createState() => _SafetySetupWizardScreenState();
}

class _SafetySetupWizardScreenState extends State<SafetySetupWizardScreen> with WidgetsBindingObserver {
  final _phoneController = TextEditingController();
  final _nameController = TextEditingController();

  bool _isAccessibilityActive = false;
  bool _isLocationGranted = false;
  bool _isSmsGranted = false;
  bool _isNotificationGranted = false;
  bool _isLoading = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadInitialState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _phoneController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkStatuses();
    }
  }

  Future<void> _loadInitialState() async {
    final prefs = await SharedPreferences.getInstance();
    final savedPhone = prefs.getString('user_phone_number') ?? '';
    final savedName = prefs.getString('user_display_name') ?? '';

    // If empty locally, attempt fetch from Supabase profile
    String phone = savedPhone;
    String name = savedName;
    try {
      final userId = SupabaseService.client.auth.currentUser?.id;
      if (userId != null) {
        final profile = await SupabaseService.client
            .from('profiles')
            .select('phone_number, full_name')
            .eq('id', userId)
            .maybeSingle();
        if (profile != null) {
          if (phone.isEmpty && profile['phone_number'] != null) {
            phone = profile['phone_number'].toString();
          }
          if (name.isEmpty && profile['full_name'] != null) {
            name = profile['full_name'].toString();
          }
        }
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _phoneController.text = phone;
        _nameController.text = name;
      });
    }

    await _checkStatuses();
    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _checkStatuses() async {
    final access = await EmergencyEscalationService().isAccessibilityEnabled();
    final loc = await Permission.location.isGranted;
    final sms = await Permission.sms.isGranted;
    final notif = await Permission.notification.isGranted;

    if (mounted) {
      setState(() {
        _isAccessibilityActive = access;
        _isLocationGranted = loc;
        _isSmsGranted = sms;
        _isNotificationGranted = notif;
      });
    }
  }

  Future<void> _requestPermissions() async {
    await [
      Permission.location,
      Permission.sms,
      Permission.notification,
    ].request();
    await _checkStatuses();
  }

  Future<void> _handleSaveAndContinue() async {
    final phone = _phoneController.text.trim();
    final name = _nameController.text.trim();
    final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');

    if (digits.length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid 10-digit WhatsApp phone number.'),
          backgroundColor: AppTheme.emergencyRed,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    HapticFeedback.mediumImpact();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('user_phone_number', phone);
      if (name.isNotEmpty) {
        await prefs.setString('user_display_name', name);
      }
      await prefs.setBool('has_completed_safety_setup', true);

      // Upsert profile directly to Supabase
      final userId = SupabaseService.client.auth.currentUser?.id;
      if (userId != null) {
        final Map<String, dynamic> updateData = {
          'id': userId,
          'phone_number': phone,
        };
        if (name.isNotEmpty) {
          updateData['full_name'] = name;
        }
        await SupabaseService.client.from('profiles').upsert(updateData, onConflict: 'id');
      }

      if (!mounted) return;

      if (widget.isRevisiting) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Safety settings saved successfully!'),
            backgroundColor: AppTheme.safeGreen,
          ),
        );
      } else {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeShell()),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save profile: $e'),
            backgroundColor: AppTheme.emergencyRed,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        backgroundColor: AppTheme.primaryDark,
        body: Center(child: CircularProgressIndicator(color: AppTheme.accentBlue)),
      );
    }

    return Scaffold(
      backgroundColor: AppTheme.primaryDark,
      appBar: AppBar(
        backgroundColor: AppTheme.primaryDark,
        elevation: 0,
        title: Text(
          widget.isRevisiting ? 'Safety Configuration' : 'Initial Safety Setup',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: AppTheme.textPrimary),
        ),
        leading: widget.isRevisiting
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded, color: AppTheme.textPrimary),
                onPressed: () => Navigator.pop(context),
              )
            : null,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Hero Banner
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppTheme.accentBlue.withValues(alpha: 0.18),
                      AppTheme.surfaceDark,
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppTheme.accentBlue.withValues(alpha: 0.35), width: 1.2),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppTheme.accentBlue.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.shield_rounded, color: AppTheme.accentBlue, size: 28),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'One-Time Setup',
                            style: TextStyle(
                              color: AppTheme.textPrimary,
                              fontWeight: FontWeight.w800,
                              fontSize: 17,
                            ),
                          ),
                          SizedBox(height: 3),
                          Text(
                            'Set your emergency profile & enable auto-send once so your circle is protected.',
                            style: TextStyle(color: AppTheme.textSecondary, fontSize: 12, height: 1.3),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Card 1: User Profile & WhatsApp Phone
              _buildSectionCard(
                title: 'YOUR EMERGENCY PROFILE',
                icon: Icons.person_rounded,
                child: Column(
                  children: [
                    TextField(
                      controller: _nameController,
                      style: const TextStyle(color: AppTheme.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Your Full Name',
                        hintText: 'e.g. Rahul Sharma',
                        hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
                        labelStyle: const TextStyle(color: AppTheme.textSecondary),
                        prefixIcon: const Icon(Icons.badge_outlined, color: AppTheme.accentBlue, size: 20),
                        filled: true,
                        fillColor: AppTheme.surfaceDark,
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: AppTheme.cardBorder),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: AppTheme.accentBlue, width: 1.5),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _phoneController,
                      keyboardType: TextInputType.phone,
                      style: const TextStyle(color: AppTheme.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Your WhatsApp Number',
                        hintText: 'e.g. 9876543210',
                        hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
                        labelStyle: const TextStyle(color: AppTheme.textSecondary),
                        prefixIcon: const Icon(Icons.phone_rounded, color: AppTheme.safeGreen, size: 20),
                        filled: true,
                        fillColor: AppTheme.surfaceDark,
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: AppTheme.cardBorder),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: AppTheme.safeGreen, width: 1.5),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'This number will receive emergency alerts from your circle, and your SOS location broadcasts will link from here.',
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 11, height: 1.3),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Card 2: Zero-Touch Auto-Dispatcher (Accessibility)
              _buildSectionCard(
                title: 'ZERO-TOUCH WHATSAPP DISPATCH',
                icon: Icons.flash_on_rounded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: _isAccessibilityActive
                            ? AppTheme.safeGreen.withValues(alpha: 0.12)
                            : AppTheme.warningAmber.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _isAccessibilityActive
                              ? AppTheme.safeGreen.withValues(alpha: 0.4)
                              : AppTheme.warningAmber.withValues(alpha: 0.4),
                          width: 1.2,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _isAccessibilityActive ? Icons.check_circle_rounded : Icons.info_outline_rounded,
                            color: _isAccessibilityActive ? AppTheme.safeGreen : AppTheme.warningAmber,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _isAccessibilityActive
                                      ? 'Direct Auto-Send Enabled'
                                      : 'Auto-Send Not Enabled Yet',
                                  style: TextStyle(
                                    color: _isAccessibilityActive ? AppTheme.safeGreen : AppTheme.warningAmber,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _isAccessibilityActive
                                      ? 'Direct Auto-Send Enabled (Note: Android blocks Google Pay/UPI payments while active).'
                                      : 'Optional: Sends live location without touching WhatsApp. Keep OFF if you use Google Pay, PhonePe, or UPI.',
                                  style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11, height: 1.3),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    AppBounce(
                      scaleFactor: 0.96,
                      onTap: () async {
                        HapticFeedback.lightImpact();
                        await EmergencyEscalationService().openAccessibilitySettings();
                      },
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: _isAccessibilityActive ? AppTheme.surfaceElevated : AppTheme.accentBlue,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _isAccessibilityActive ? AppTheme.cardBorder : AppTheme.accentBlue,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              _isAccessibilityActive ? Icons.settings_rounded : Icons.touch_app_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _isAccessibilityActive ? 'Accessibility Settings Configured' : 'Open Settings & Enable Auto-Dispatcher',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Tip: In Android Settings, tap "Installed Apps" or "Accessibility", find "SafeCircle Auto-Dispatcher", and toggle it ON.',
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 10.5, fontStyle: FontStyle.italic),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceElevated,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.cardBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.battery_saver_rounded, size: 16, color: AppTheme.safeGreen),
                              SizedBox(width: 6),
                              Text(
                                'Xiaomi / Redmi / Vivo Fix (Prevent Stops)',
                                style: TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 12),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'If Android keeps showing "Not working. Tap for info.", disable battery restrictions so the phone doesn\'t kill the service in background.',
                            style: TextStyle(color: AppTheme.textSecondary, fontSize: 10.5, height: 1.3),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: AppBounce(
                                  scaleFactor: 0.94,
                                  onTap: () async {
                                    await EmergencyEscalationService().requestIgnoreBatteryOptimizations();
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(vertical: 9),
                                    decoration: BoxDecoration(
                                      color: AppTheme.safeGreen.withValues(alpha: 0.18),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: AppTheme.safeGreen.withValues(alpha: 0.4)),
                                    ),
                                    alignment: Alignment.center,
                                    child: const Text(
                                      'Disable Battery Saver',
                                      style: TextStyle(color: AppTheme.safeGreen, fontWeight: FontWeight.bold, fontSize: 11),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: AppBounce(
                                  scaleFactor: 0.94,
                                  onTap: () async {
                                    await EmergencyEscalationService().openAppDetailsSettings();
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(vertical: 9),
                                    decoration: BoxDecoration(
                                      color: AppTheme.surfaceDark,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: AppTheme.cardBorder),
                                    ),
                                    alignment: Alignment.center,
                                    child: const Text(
                                      'App Info (Autostart)',
                                      style: TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 11),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Card 3: Permissions
              _buildSectionCard(
                title: 'EMERGENCY CAPABILITIES',
                icon: Icons.security_rounded,
                child: Column(
                  children: [
                    _buildPermissionRow(
                      icon: Icons.location_on_rounded,
                      title: 'Live Location Tracking',
                      description: 'Allows continuous background GPS pin during active alerts.',
                      isGranted: _isLocationGranted,
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Divider(color: AppTheme.cardBorder, height: 1),
                    ),
                    _buildPermissionRow(
                      icon: Icons.sms_rounded,
                      title: 'Cellular SMS Dispatch',
                      description: 'Direct SMS fallback if mobile data or WiFi is disconnected.',
                      isGranted: _isSmsGranted,
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Divider(color: AppTheme.cardBorder, height: 1),
                    ),
                    _buildPermissionRow(
                      icon: Icons.notifications_active_rounded,
                      title: 'Emergency Siren Notifications',
                      description: 'Heads-up alert & urgent vibration when circle member clicks SOS.',
                      isGranted: _isNotificationGranted,
                    ),
                    const SizedBox(height: 12),
                    if (!_isLocationGranted || !_isSmsGranted || !_isNotificationGranted)
                      AppBounce(
                        scaleFactor: 0.96,
                        onTap: _requestPermissions,
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceElevated,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppTheme.cardBorder),
                          ),
                          alignment: Alignment.center,
                          child: const Text(
                            'Grant Missing Permissions',
                            style: TextStyle(color: AppTheme.accentBlue, fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Bottom Finish Button
              AppBounce(
                scaleFactor: 0.97,
                onTap: _isSaving ? null : _handleSaveAndContinue,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(
                    color: AppTheme.safeGreen,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.safeGreen.withValues(alpha: 0.35),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: _isSaving
                      ? const SizedBox(
                          height: 22,
                          width: 22,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.2),
                        )
                      : Text(
                          widget.isRevisiting ? 'Save Configuration' : 'Complete Setup & Continue',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            letterSpacing: 0.3,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionCard({
    required String title,
    required IconData icon,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.cardBorder, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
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
              Icon(icon, color: AppTheme.accentBlue, size: 17),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  Widget _buildPermissionRow({
    required IconData icon,
    required String title,
    required String description,
    required bool isGranted,
  }) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: (isGranted ? AppTheme.safeGreen : AppTheme.textMuted).withValues(alpha: 0.15),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: isGranted ? AppTheme.safeGreen : AppTheme.textSecondary, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w700, fontSize: 13),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11, height: 1.2),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Icon(
          isGranted ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
          color: isGranted ? AppTheme.safeGreen : AppTheme.textMuted,
          size: 20,
        ),
      ],
    );
  }
}
