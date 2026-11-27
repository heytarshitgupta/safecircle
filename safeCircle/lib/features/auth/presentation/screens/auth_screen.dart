import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../shared/widgets/home_shell.dart';
import '../../../../core/theme/app_theme.dart';
import 'safety_setup_wizard_screen.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isSignUp = false;
  bool _isLoading = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _authenticate() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fill in both email and password.')),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      AuthResponse response;
      if (_isSignUp) {
        try {
          response = await Supabase.instance.client.auth.signUp(
            email: email,
            password: password,
          );
        } on AuthException catch (signUpErr) {
          final isRateLimit = signUpErr.message.toLowerCase().contains('rate limit') ||
              signUpErr.statusCode == '429' ||
              signUpErr.code == 'over_email_send_rate_limit';

          // If rate limited or account already registered, attempt direct sign-in with the same credentials
          if (isRateLimit || signUpErr.message.toLowerCase().contains('already registered')) {
            try {
              response = await Supabase.instance.client.auth.signInWithPassword(
                email: email,
                password: password,
              );
            } catch (_) {
              rethrow;
            }
          } else {
            rethrow;
          }
        }
      } else {
        response = await Supabase.instance.client.auth.signInWithPassword(
          email: email,
          password: password,
        );
      }

      if (mounted) {
        if (response.session == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                  'Account created! If verification is required, check your email or disable "Confirm email" in Supabase.'),
              backgroundColor: AppTheme.accentBlue,
            ),
          );
          setState(() {
            _isSignUp = false;
          });
          return;
        }

        final userId = response.session!.user.id;
        final userEmail = response.session!.user.email ?? email;

        try {
          final existingProfile = await Supabase.instance.client
              .from('profiles')
              .select('id')
              .eq('id', userId)
              .maybeSingle();

          if (existingProfile == null) {
            await Supabase.instance.client.from('profiles').insert({
              'id': userId,
              'email': userEmail,
              'full_name': userEmail.split('@')[0],
            });
          }
        } catch (_) {}

        if (!mounted) return;
        final prefs = await SharedPreferences.getInstance();
        final hasCompleted =
            prefs.getBool('has_completed_safety_setup') ?? false;
        final hasPhone =
            (prefs.getString('user_phone_number') ?? '').isNotEmpty;

        if (!mounted) return;
        if (!hasCompleted || !hasPhone) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const SafetySetupWizardScreen()),
          );
        } else {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const HomeShell()),
          );
        }
      }
    } on AuthException catch (e) {
      if (mounted) {
        final isRateLimit = e.message.toLowerCase().contains('rate limit') ||
            e.statusCode == '429' ||
            e.code == 'over_email_send_rate_limit';

        if (isRateLimit) {
          _showRateLimitDialog(email);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text(e.message),
                backgroundColor: AppTheme.emergencyRed),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('An unexpected error occurred: $e'),
              backgroundColor: AppTheme.emergencyRed),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _showRateLimitDialog(String email) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Row(
          children: [
            Icon(Icons.hourglass_top_rounded, color: Colors.orange, size: 24),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Supabase Rate Limit',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Supabase free-tier limits confirmation emails to 3 per hour when "Confirm email" is turned on.',
              style: TextStyle(fontSize: 13, height: 1.4, color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.accentBlueLight,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.accentBlue.withValues(alpha: 0.2)),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '⚡ Permanent 10-Second Fix:',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                      color: AppTheme.accentBlue,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    '1. In Supabase Dashboard ➔ Authentication ➔ Providers ➔ Email\n2. Turn OFF "Confirm email"\n3. Click Save',
                    style: TextStyle(fontSize: 12, height: 1.4, color: AppTheme.textPrimary),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Once "Confirm email" is disabled, sign-ups are instant with zero rate limits!',
              style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                _isSignUp = false;
              });
            },
            child: const Text('Try Sign In'),
          ),
          ElevatedButton(
            onPressed: () {
              Clipboard.setData(const ClipboardData(
                text: 'https://supabase.com/dashboard/project/vcnbbewflgulfiwlgtag/auth/providers',
              ));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Supabase Auth URL copied to clipboard!'),
                  backgroundColor: AppTheme.safeGreen,
                ),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.accentBlue,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Copy URL'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.canvasLight,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 30),
              decoration: BoxDecoration(
                color: AppTheme.surfaceWhite,
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: AppTheme.borderLight, width: 1.0),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 20,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: const BoxDecoration(
                        color: AppTheme.emergencyRedLight,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.shield_rounded,
                        size: 48,
                        color: AppTheme.emergencyRed,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'SafeCircle',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.textPrimary,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Family Safety, Always',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: AppTheme.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 32),
                  TextField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    style: const TextStyle(color: AppTheme.textPrimary),
                    decoration: InputDecoration(
                      labelText: 'Email Address',
                      labelStyle:
                          const TextStyle(color: AppTheme.textSecondary),
                      prefixIcon: const Icon(Icons.email_outlined,
                          color: AppTheme.accentBlue, size: 20),
                      filled: true,
                      fillColor: AppTheme.surfaceSubtle,
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide:
                            const BorderSide(color: AppTheme.borderLight),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                            color: AppTheme.accentBlue, width: 1.5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _passwordController,
                    obscureText: true,
                    style: const TextStyle(color: AppTheme.textPrimary),
                    decoration: InputDecoration(
                      labelText: 'Password',
                      labelStyle:
                          const TextStyle(color: AppTheme.textSecondary),
                      prefixIcon: const Icon(Icons.lock_outline,
                          color: AppTheme.accentBlue, size: 20),
                      filled: true,
                      fillColor: AppTheme.surfaceSubtle,
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide:
                            const BorderSide(color: AppTheme.borderLight),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                            color: AppTheme.accentBlue, width: 1.5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: _isLoading ? null : _authenticate,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.emergencyRed,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(30),
                      ),
                      elevation: 0,
                    ),
                    child: _isLoading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                                color: Colors.white, strokeWidth: 2))
                        : Text(_isSignUp ? 'Create Account' : 'Sign In',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(height: 14),
                  TextButton(
                    onPressed: _isLoading
                        ? null
                        : () {
                            setState(() {
                              _isSignUp = !_isSignUp;
                            });
                          },
                    child: Text(
                      _isSignUp
                          ? 'Already have an account? Sign In'
                          : "Don't have an account? Sign Up",
                      style: const TextStyle(
                        color: AppTheme.accentBlue,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (_isSignUp) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppTheme.accentBlueLight,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.info_outline_rounded, size: 14, color: AppTheme.accentBlue),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Tip: Disable "Confirm email" in Supabase for unlimited instant sign-ups.',
                              style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
