import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../auth/presentation/screens/auth_screen.dart';
import '../../data/models/circle_model.dart';
import '../controllers/family_circle_controller.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/app_bounce.dart';

class FamilyCircleScreen extends ConsumerStatefulWidget {
  const FamilyCircleScreen({super.key});

  @override
  ConsumerState<FamilyCircleScreen> createState() => _FamilyCircleScreenState();
}

class _FamilyCircleScreenState extends ConsumerState<FamilyCircleScreen> {
  final _nameController = TextEditingController();
  final _codeController = TextEditingController();
  final _phoneController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadSavedPhone();
  }

  Future<void> _loadSavedPhone() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('user_secondary_emergency_phone');
    final saved = prefs.getString('user_phone_number');
    if (mounted) {
      setState(() {
        if (saved != null && saved.isNotEmpty) {
          _phoneController.text = saved;
        }
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _codeController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  void _showCreateDialog() {
    final surfaceColor = AppTheme.getSurfaceColor(context);
    final borderColor = AppTheme.getBorderColor(context);
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);
    final subtleSurface = AppTheme.getSubtleSurfaceColor(context);
    final isDark = AppTheme.isDark(context);

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: borderColor, width: 1.0),
        ),
        title: Row(
          children: [
            const Icon(Icons.add_circle_outline_rounded,
                color: AppTheme.accentBlue, size: 22),
            const SizedBox(width: 8),
            Text(
              'Create Family Circle',
              style: TextStyle(
                  color: textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 18),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _nameController,
                style: TextStyle(color: textPrimary),
                decoration: InputDecoration(
                  labelText: 'Circle Name (e.g. Gupta Family)',
                  labelStyle: TextStyle(color: textSecondary),
                  prefixIcon: const Icon(Icons.family_restroom_rounded,
                      color: AppTheme.accentBlue, size: 20),
                  filled: true,
                  fillColor: subtleSurface,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(
                        color: AppTheme.accentBlue, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                style: TextStyle(color: textPrimary),
                decoration: InputDecoration(
                  labelText: 'Your Phone Number',
                  hintText: 'e.g. +91 9876543210',
                  hintStyle:
                      const TextStyle(color: AppTheme.textMuted, fontSize: 13),
                  labelStyle: TextStyle(color: textSecondary),
                  prefixIcon: const Icon(Icons.phone_rounded,
                      color: AppTheme.safeGreen, size: 20),
                  filled: true,
                  fillColor: subtleSurface,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(
                        color: AppTheme.safeGreen, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E3A8A).withValues(alpha: 0.3) : AppTheme.accentBlueLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.info_outline_rounded,
                        size: 15, color: AppTheme.accentBlue),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Your phone number is used for WhatsApp live location dispatch during emergency SOS.',
                        style: TextStyle(
                            color: textSecondary,
                            fontSize: 11.5,
                            height: 1.3),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel',
                style: TextStyle(color: textSecondary)),
          ),
          ElevatedButton(
            onPressed: () {
              final name = _nameController.text.trim();
              final phone = _phoneController.text.trim();
              if (name.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Please enter circle name.')),
                );
                return;
              }
              final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
              if (digits.length < 10) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                      content: Text(
                          'Please enter your 10-digit phone number for WhatsApp alerts.')),
                );
                return;
              }
              ref.read(familyCircleControllerProvider.notifier).createCircle(
                    name,
                    phoneNumber: phone,
                  );
              Navigator.pop(context);
              _nameController.clear();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.accentBlue,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Create Circle',
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showJoinDialog() {
    final surfaceColor = AppTheme.getSurfaceColor(context);
    final borderColor = AppTheme.getBorderColor(context);
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);
    final subtleSurface = AppTheme.getSubtleSurfaceColor(context);

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: borderColor, width: 1.0),
        ),
        title: Row(
          children: [
            const Icon(Icons.group_add_rounded, color: AppTheme.accentBlue, size: 22),
            const SizedBox(width: 8),
            Text(
              'Join Family Circle',
              style: TextStyle(
                  color: textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 18),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _codeController,
                style: TextStyle(
                    color: textPrimary,
                    letterSpacing: 2.0,
                    fontWeight: FontWeight.bold),
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [
                  LengthLimitingTextInputFormatter(6),
                  FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9]')),
                ],
                decoration: InputDecoration(
                  labelText: '6-digit Invite Code',
                  labelStyle: TextStyle(color: textSecondary),
                  prefixIcon: const Icon(Icons.vpn_key_rounded,
                      color: AppTheme.accentBlue, size: 20),
                  filled: true,
                  fillColor: subtleSurface,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(
                        color: AppTheme.accentBlue, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                style: TextStyle(color: textPrimary),
                decoration: InputDecoration(
                  labelText: 'Your Phone Number',
                  hintText: 'e.g. +91 9876543210',
                  hintStyle:
                      const TextStyle(color: AppTheme.textMuted, fontSize: 13),
                  labelStyle: TextStyle(color: textSecondary),
                  prefixIcon: const Icon(Icons.phone_rounded,
                      color: AppTheme.safeGreen, size: 20),
                  filled: true,
                  fillColor: subtleSurface,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(
                        color: AppTheme.safeGreen, width: 1.5),
                  ),
                ),
              ),
            ],
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancel',
                style: TextStyle(color: textSecondary)),
          ),
          ElevatedButton(
            onPressed: () {
              final code = _codeController.text.trim().toUpperCase().replaceAll(' ', '');
              final phone = _phoneController.text.trim();
              if (code.isEmpty || code.length != 6) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Please enter a valid 6-character invite code.')),
                );
                return;
              }
              final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
              if (digits.length < 10) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                      content: Text('Please enter your 10-digit phone number.')),
                );
                return;
              }
              ref.read(familyCircleControllerProvider.notifier).joinCircle(
                    code,
                    phoneNumber: phone,
                  );
              Navigator.pop(context);
              _codeController.clear();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.accentBlue,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Join Circle',
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteCircle(CircleModel circle) {
    final surfaceColor = AppTheme.getSurfaceColor(context);
    final borderColor = AppTheme.getBorderColor(context);
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: borderColor, width: 1.0),
        ),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded,
                color: AppTheme.emergencyRed, size: 24),
            SizedBox(width: 8),
            Text(
              'Disband Circle?',
              style: TextStyle(
                color: AppTheme.emergencyRed,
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
              'Are you sure you want to disband "${circle.name}"?',
              style: TextStyle(
                color: textPrimary,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'This will disband the circle and clear active location sharing for all members.',
              style: TextStyle(
                  color: textSecondary, fontSize: 13, height: 1.35),
            ),
          ],
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel',
                style: TextStyle(color: textSecondary)),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              await ref
                  .read(familyCircleControllerProvider.notifier)
                  .deleteCircle(circle.id);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Circle disbanded.'),
                    backgroundColor: AppTheme.safeGreen,
                  ),
                );
              }
            },
            icon: const Icon(Icons.delete_forever_rounded,
                color: Colors.white, size: 18),
            label: const Text(
              'Disband',
              style:
                  TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.emergencyRed,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(familyCircleControllerProvider);
    final canvasColor = AppTheme.getCanvasColor(context);
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);

    return Scaffold(
      backgroundColor: canvasColor,
      appBar: AppBar(
        backgroundColor: canvasColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: Text(
          'My Family Circle',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 18,
            color: textPrimary,
            letterSpacing: -0.2,
          ),
        ),
        actions: [
          if (state.value is FamilyCircleInCircle) ...[
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert_rounded,
                  color: textSecondary),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              onSelected: (val) {
                if (val == 'create') _showCreateDialog();
                if (val == 'delete') {
                  _confirmDeleteCircle(
                      (state.value as FamilyCircleInCircle).circle);
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'create',
                  child: Row(
                    children: [
                      Icon(Icons.add_rounded,
                          color: AppTheme.accentBlue, size: 18),
                      SizedBox(width: 8),
                      Text('Create Another Circle'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline_rounded,
                          color: AppTheme.emergencyRed, size: 18),
                      SizedBox(width: 8),
                      Text('Disband Circle',
                          style: TextStyle(color: AppTheme.emergencyRed)),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      body: state.when(
        data: (circleState) {
          if (circleState is FamilyCircleUnauthenticated) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('Please sign in to view Family Circle',
                      style: TextStyle(
                          color: textPrimary,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () {
                      Navigator.of(context, rootNavigator: true).pushReplacement(
                        MaterialPageRoute(builder: (_) => const AuthScreen()),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.accentBlue,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Go to Sign In',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            );
          } else if (circleState is FamilyCircleNoCircle) {
            return _buildNoCircleView();
          } else if (circleState is FamilyCircleInCircle) {
            return _buildActiveCircleView(circleState);
          }
          return const SizedBox.shrink();
        },
        loading: () => const Center(
            child: CircularProgressIndicator(color: AppTheme.accentBlue)),
        error: (err, _) => _buildErrorView(err.toString()),
      ),
    );
  }

  Widget _buildErrorView(String errorText) {
    final displayMsg = errorText.replaceAll('Exception: ', '');
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);
    final isDark = AppTheme.isDark(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF450A0A) : AppTheme.emergencyRedLight,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.error_outline_rounded,
                color: AppTheme.emergencyRed,
                size: 40,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Could Not Join Circle',
              style: TextStyle(
                color: textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              displayMsg,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: textSecondary,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () {
                ref
                    .read(familyCircleControllerProvider.notifier)
                    .resetToNoCircle();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.accentBlue,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text('Back to Family Circle',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoCircleView() {
    final surfaceColor = AppTheme.getSurfaceColor(context);
    final borderColor = AppTheme.getBorderColor(context);
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);
    final isDark = AppTheme.isDark(context);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E3A8A).withValues(alpha: 0.3) : AppTheme.accentBlueLight,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.family_restroom_rounded,
                  size: 58, color: AppTheme.accentBlue),
            ),
            const SizedBox(height: 22),
            Text(
              'No Active Circle Yet',
              style: TextStyle(
                  color: textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              'Create a family circle or enter an invite code to start real-time safety monitoring together.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: textSecondary, fontSize: 13.5, height: 1.4),
            ),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: AppBounce(
                scaleFactor: 0.97,
                onTap: _showCreateDialog,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(
                    color: AppTheme.accentBlue,
                    borderRadius: BorderRadius.circular(30),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.accentBlue.withValues(alpha: 0.3),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_rounded, color: Colors.white, size: 20),
                      SizedBox(width: 8),
                      Text(
                        'Create Family Circle',
                        style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 15),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: AppBounce(
                scaleFactor: 0.97,
                onTap: _showJoinDialog,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  decoration: BoxDecoration(
                    color: surfaceColor,
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: borderColor, width: 1.2),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.group_add_rounded,
                          color: textPrimary, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        'Join with Code',
                        style: TextStyle(
                            color: textPrimary,
                            fontWeight: FontWeight.bold,
                            fontSize: 15),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────────
  // Screen 2: My Family Circle (Joined State — Mockup Pixel Match)
  // ─────────────────────────────────────────────────────────────────────────────
  Widget _buildActiveCircleView(FamilyCircleInCircle state) {
    final canvasColor = AppTheme.getCanvasColor(context);
    final surfaceColor = AppTheme.getSurfaceColor(context);
    final borderColor = AppTheme.getBorderColor(context);
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);
    final shadowColor = AppTheme.getCardShadowColor(context);
    final isDark = AppTheme.isDark(context);
    final subtleBorder = isDark ? AppTheme.borderDark : AppTheme.borderSubtle;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            children: [
              // Top Hero Circle Hub Card matching Mockup Screen 2
              Container(
                padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
                decoration: BoxDecoration(
                  color: surfaceColor,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: borderColor, width: 1.0),
                  boxShadow: [
                    BoxShadow(
                      color: shadowColor,
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    // Blue House/Family Circle Avatar
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E3A8A).withValues(alpha: 0.3) : AppTheme.accentBlueLight,
                        shape: BoxShape.circle,
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.roofing_rounded,
                          color: AppTheme.accentBlue,
                          size: 42,
                        ),
                      ),
                    ),

                    const SizedBox(height: 14),

                    // Circle Name
                    Text(
                      state.circle.name,
                      style: TextStyle(
                        color: textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                      textAlign: TextAlign.center,
                    ),

                    const SizedBox(height: 6),

                    // Invite Code Row
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Invite Code: ${state.circle.inviteCode}',
                          style: TextStyle(
                            color: textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 4),
                        AppBounce(
                          scaleFactor: 0.90,
                          onTap: () {
                            Clipboard.setData(
                                ClipboardData(text: state.circle.inviteCode));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Invite code copied!'),
                                backgroundColor: AppTheme.safeGreen,
                                duration: Duration(seconds: 1),
                              ),
                            );
                          },
                          child: const Icon(
                            Icons.copy_rounded,
                            size: 14,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 18),

                    // Two Pastel Blue Pill Buttons: [Copy] and [Share]
                    Row(
                      children: [
                        Expanded(
                          child: AppBounce(
                            scaleFactor: 0.95,
                            onTap: () {
                              Clipboard.setData(
                                  ClipboardData(text: state.circle.inviteCode));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Invite code copied to clipboard!'),
                                  backgroundColor: AppTheme.safeGreen,
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF1E3A8A).withValues(alpha: 0.25) : AppTheme.accentBlueLight,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                    color: isDark ? const Color(0xFF3B82F6).withValues(alpha: 0.4) : AppTheme.accentBlueBorder,
                                    width: 1.0),
                              ),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.copy_rounded,
                                      color: AppTheme.accentBlue, size: 16),
                                  SizedBox(width: 6),
                                  Text(
                                    'Copy',
                                    style: TextStyle(
                                      color: AppTheme.accentBlue,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: AppBounce(
                            scaleFactor: 0.95,
                            onTap: () {
                              // ignore: deprecated_member_use
                              Share.share(
                                'Join my SafeCircle Family! Download the app and use my invite code: ${state.circle.inviteCode}',
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF1E3A8A).withValues(alpha: 0.25) : AppTheme.accentBlueLight,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                    color: isDark ? const Color(0xFF3B82F6).withValues(alpha: 0.4) : AppTheme.accentBlueBorder,
                                    width: 1.0),
                              ),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.share_rounded,
                                      color: AppTheme.accentBlue, size: 16),
                                  SizedBox(width: 6),
                                  Text(
                                    'Share',
                                    style: TextStyle(
                                      color: AppTheme.accentBlue,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              // Section Heading: Members (count)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4.0),
                child: Text(
                  'Members (${state.members.length})',
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
                ),
              ),

              const SizedBox(height: 12),

              // Members List Container matching Mockup Screen 2
              Container(
                decoration: BoxDecoration(
                  color: surfaceColor,
                  borderRadius: BorderRadius.circular(22),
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
                  children: List.generate(state.members.length, (index) {
                    final member = state.members[index];
                    final isOwner = member.role == 'owner';
                    final initial = member.fullName.isNotEmpty
                        ? member.fullName[0].toUpperCase()
                        : '?';
                    final isLast = index == state.members.length - 1;

                    return Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 14),
                          child: Row(
                            children: [
                              // Avatar circle with letter initial
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: isDark ? const Color(0xFF1E3A8A).withValues(alpha: 0.3) : AppTheme.accentBlueLight,
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: Text(
                                    initial,
                                    style: const TextStyle(
                                      color: AppTheme.accentBlue,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 17,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),

                              // Name & Phone
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      member.fullName,
                                      style: TextStyle(
                                        color: textPrimary,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      member.phoneNumber ?? member.email,
                                      style: TextStyle(
                                        color: textSecondary,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              // Status Pill: ● Owner or ● Active
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: isDark ? const Color(0xFF064E3B).withValues(alpha: 0.4) : AppTheme.safeGreenLight,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.circle,
                                        color: AppTheme.safeGreen, size: 7),
                                    const SizedBox(width: 5),
                                    Text(
                                      isOwner ? 'Owner' : 'Active',
                                      style: const TextStyle(
                                        color: AppTheme.safeGreen,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!isLast)
                          Divider(
                            height: 1,
                            thickness: 1,
                            indent: 72,
                            endIndent: 16,
                            color: subtleBorder,
                          ),
                      ],
                    );
                  }),
                ),
              ),

              const SizedBox(height: 24),
            ],
          ),
        ),

        // Bottom Pinned Red "+ Invite Member" Pill Button
        Container(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          color: canvasColor,
          child: AppBounce(
            scaleFactor: 0.96,
            onTap: () {
              // ignore: deprecated_member_use
              Share.share(
                'Join my SafeCircle Family! Download the app and use my invite code: ${state.circle.inviteCode}',
              );
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                color: AppTheme.emergencyRed,
                borderRadius: BorderRadius.circular(30),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.emergencyRed.withValues(alpha: 0.35),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_rounded, color: Colors.white, size: 20),
                  SizedBox(width: 6),
                  Text(
                    'Invite Member',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 15.5,
                      letterSpacing: 0.2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
