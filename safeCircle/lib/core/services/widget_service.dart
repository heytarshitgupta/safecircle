import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import '../../services/weather_decoy_service.dart';
import '../services/supabase_service.dart';
import '../../features/sos/data/sos_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Called in a background isolate when the SOS widget is tapped.
/// The app does NOT open — this runs silently.
@pragma('vm:entry-point')
Future<void> backgroundWidgetCallback(Uri? uri) async {
  if (uri?.scheme == 'safecircle' && uri?.host == 'sos_trigger') {
    // Haptic only works if device supports it in background — best effort
    try { await HapticFeedback.heavyImpact(); } catch (_) {}

    final currentCount =
        await HomeWidget.getWidgetData<int>('sos_tap_count', defaultValue: 0) ?? 0;
    final now = DateTime.now().toIso8601String();

    // Persist state so app reads it on next open
    await HomeWidget.saveWidgetData<bool>('is_sos_triggered', true);
    await HomeWidget.saveWidgetData<int>('sos_tap_count', currentCount + 1);
    await HomeWidget.saveWidgetData<String>('last_trigger_time', now);

    try {
      // Background isolate requires initialization
      await SupabaseService.initialize();
      final prefs = await SharedPreferences.getInstance();
      final activeCircleId = prefs.getString('active_circle_id');
      if (activeCircleId != null) {
        final event = await SosRepository().triggerSos(activeCircleId, 'home_widget');
        if (event != null) {
          await HomeWidget.saveWidgetData<String>('last_sos_event_id', event.id);
        }
      }
    } catch (_) {}
  }
}

class WidgetService {
  static void Function()? _onSosTapped;

  static Future<void> initialize() async {
    // Initialize day/night sun and moon decoy icon transitions
    await WeatherDecoyService().initialize();

    if (kIsWeb) return; // home_widget not supported on Web

    try {
      // Register the silent background callback
      await HomeWidget.registerInteractivityCallback(backgroundWidgetCallback);

      // Force-update all active widgets (refreshes PendingIntents)
      await HomeWidget.updateWidget(
        name: 'SosWidgetProvider',
        androidName: 'SosWidgetProvider',
      );

      // Listen for widget taps while the app is already in foreground
      // (rare case — widget tapped while app is open)
      HomeWidget.widgetClicked.listen((uri) {
        if (uri?.scheme == 'safecircle' && uri?.host == 'sos_trigger') {
          _onSosTapped?.call();
        }
      });
    } catch (_) {}
  }

  static void onSosTapped(void Function() callback) {
    _onSosTapped = callback;
  }

  /// Read the last saved SOS state from widget shared storage.
  static Future<Map<String, dynamic>> getWidgetStatus() async {
    if (kIsWeb) {
      return {'isTriggered': false, 'count': 0, 'lastTime': ''};
    }

    try {
      final isTriggered =
          await HomeWidget.getWidgetData<bool>('is_sos_triggered', defaultValue: false) ?? false;
      final count =
          await HomeWidget.getWidgetData<int>('sos_tap_count', defaultValue: 0) ?? 0;
      final lastTimeRaw =
          await HomeWidget.getWidgetData<String>('last_trigger_time', defaultValue: '') ?? '';

      String lastTime = '';
      if (lastTimeRaw.isNotEmpty) {
        try {
          lastTime = DateTime.parse(lastTimeRaw)
              .toLocal()
              .toString()
              .substring(0, 19);
        } catch (_) {
          lastTime = lastTimeRaw;
        }
      }

      return {
        'isTriggered': isTriggered,
        'count': count,
        'lastTime': lastTime,
      };
    } catch (e) {
      return {'isTriggered': false, 'count': 0, 'lastTime': ''};
    }
  }

  static Future<void> saveSosTrigger() async {
    if (kIsWeb) return;
    try {
      final currentCount =
          await HomeWidget.getWidgetData<int>('sos_tap_count', defaultValue: 0) ?? 0;
      await HomeWidget.saveWidgetData<bool>('is_sos_triggered', true);
      await HomeWidget.saveWidgetData<int>('sos_tap_count', currentCount + 1);
      await HomeWidget.saveWidgetData<String>(
          'last_trigger_time', DateTime.now().toIso8601String());
      await HomeWidget.updateWidget(
        name: 'SosWidgetProvider',
        androidName: 'SosWidgetProvider',
      );
    } catch (_) {}
  }

  static Future<void> resetWidgetState() async {
    if (kIsWeb) return;
    try {
      await HomeWidget.saveWidgetData<bool>('is_sos_triggered', false);
      await HomeWidget.saveWidgetData<int>('sos_tap_count', 0);
      await HomeWidget.saveWidgetData<String>('last_trigger_time', '');
      await HomeWidget.updateWidget(
        name: 'SosWidgetProvider',
        androidName: 'SosWidgetProvider',
      );
    } catch (_) {}
  }
}
