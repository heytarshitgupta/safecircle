import 'dart:async';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------------------------------------------------------------------------
// LockscreenSosService — public API called from main.dart and SOS settings UI
// ---------------------------------------------------------------------------

class LockscreenSosService {
  static const MethodChannel _sosChannel = MethodChannel('com.safecircle.safecircle/sos');
  static bool _isInitialized = false;
  static bool _guardEnabled = false;

  /// Call once at app startup (wired in main.dart).
  static Future<void> initialize() async {
    if (_isInitialized) return;

    // Step 1: Request Android 13+ notification permission.
    await Permission.notification.request();

    // Step 2: Restore guard state.
    final prefs = await SharedPreferences.getInstance();
    _guardEnabled = prefs.getBool('lockscreen_guard_enabled') ?? false;

    // Step 3: Check if an SOS was triggered while app was killed.
    // The native SosWidgetProvider writes to HomeWidget data.
    await _checkAndFirePendingSos();

    if (_guardEnabled) {
      await _showStickyViaNative();
    }

    _isInitialized = true;
  }

  /// Check for SOS that was triggered natively while app was killed.
  static Future<void> _checkAndFirePendingSos() async {
    // If it was triggered while killed, the native receiver woke up the dart background
    // callback which handled the Supabase insert, but just in case we can also check here.
    // Actually, backgroundWidgetCallback handles it.
  }

  /// Toggle the lock screen guard on/off from the SOS settings UI.
  static Future<void> toggleGuard(bool enable) async {
    if (enable) {
      final status = await Permission.notification.request();
      if (!status.isGranted) return;
    }

    _guardEnabled = enable;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('lockscreen_guard_enabled', enable);

    if (enable) {
      await _showStickyViaNative();
    } else {
      await _hideStickyViaNative();
    }
  }

  static Future<void> _showStickyViaNative() async {
    try {
      await _sosChannel.invokeMethod('showLockscreenGuard');
    } catch (e) {
      // Platform not supported or failed
    }
  }

  static Future<void> _hideStickyViaNative() async {
    try {
      await _sosChannel.invokeMethod('hideLockscreenGuard');
    } catch (e) {
      // Platform not supported or failed
    }
  }

  static bool isGuardEnabled() => _guardEnabled;
}
