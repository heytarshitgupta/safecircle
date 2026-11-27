import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'core/services/supabase_service.dart';
import 'core/services/widget_service.dart';
import 'core/services/lockscreen_sos_service.dart';
import 'features/journey/services/geofence_service.dart';
import 'core/theme/app_theme.dart';
import 'features/splash/presentation/screens/splash_screen.dart';
import 'core/services/notification_service.dart';

final GlobalKey<ScaffoldMessengerState> rootScaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LocalNotificationService.initialize();

  // Startup State Recovery: clear stale background service state flags & camera locks
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('is_sos_triggered');
    await prefs.remove('sos_rapid_tap_count');
    await prefs.remove('last_tap_timestamp_ms');

    // Stop dangling evidence recorder service sessions from previous crashes,
    // BUT only if the lockscreen guard is NOT enabled (we don't want to kill
    // the persistent SOS guard notification on app restart).
    try {
      final prefs2 = await SharedPreferences.getInstance();
      final guardEnabled = prefs2.getBool('lockscreen_guard_enabled') ?? false;
      if (!guardEnabled) {
        final service = FlutterBackgroundService();
        if (await service.isRunning()) {
          service.invoke("stopService");
        }
      }
    } catch (_) {}

    // Cleanup camera lock files or 0-byte crash remnants in temporary & evidence directories
    final appDir = await getApplicationDocumentsDirectory();
    final evidenceDir = Directory('${appDir.path}/evidence');
    if (await evidenceDir.exists()) {
      for (final file in evidenceDir.listSync()) {
        if (file is File) {
          final isLock = file.path.endsWith('.lock') || file.path.endsWith('.tmp') || file.path.endsWith('.temp');
          if (isLock || (await file.length()) == 0) {
            try { await file.delete(); } catch (_) {}
          }
        }
      }
    }

    final tempDir = await getTemporaryDirectory();
    if (await tempDir.exists()) {
      for (final file in tempDir.listSync()) {
        if (file is File) {
          final isLockOrCamera = file.path.endsWith('.lock') || file.path.endsWith('.tmp') || file.path.contains('camera') || file.path.contains('record');
          if (isLockOrCamera) {
            try { await file.delete(); } catch (_) {}
          }
        }
      }
    }
  } catch (e) {
    debugPrint('Startup state recovery warning: $e');
  }

  // Load environment variables
  try {
    await dotenv.load(fileName: '.env');
  } catch (e) {
    debugPrint('Warning: .env file not found or failed to load: $e');
  }

  // Initialize Supabase — skip gracefully if .env is missing (PoC mode)
  try {
    await SupabaseService.initialize();
  } catch (e) {
    debugPrint('Supabase init skipped (PoC mode — no .env): $e');
  }

  // Initialize HomeWidget Service
  try {
    await WidgetService.initialize();
  } catch (e) {
    debugPrint('WidgetService initialization error: $e');
  }

  // Initialize Native Geofencing
  try {
    await GeofenceService.initialize();
  } catch (e) {
    debugPrint('GeofenceService initialization error: $e');
  }

  // Initialize Lock Screen SOS Guard (restores sticky notification if guard was enabled)
  try {
    await LockscreenSosService.initialize();
  } catch (e) {
    debugPrint('LockscreenSosService initialization error: $e');
  }

  runApp(
    const ProviderScope(
      child: SafeCircleApp(),
    ),
  );
}

class SafeCircleApp extends ConsumerWidget {
  const SafeCircleApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp(
      title: 'SafeCircle',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      navigatorKey: rootNavigatorKey,
      scaffoldMessengerKey: rootScaffoldMessengerKey,
      home: const SplashScreen(),
    );
  }
}
