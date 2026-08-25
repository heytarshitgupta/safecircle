import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

class WeatherDecoyService extends ChangeNotifier {
  static final WeatherDecoyService _instance = WeatherDecoyService._internal();
  factory WeatherDecoyService() => _instance;
  WeatherDecoyService._internal();

  String currentDecoyType = 'clock'; // 'clock' | 'weather'
  String currentIcon = 'sun'; // 'sun' | 'moon'
  Timer? _hourlyUpdateTimer;

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    currentDecoyType = prefs.getString('decoy_widget_type') ?? 'clock';
    await _updateTimeOfDayIcon();
    _startPeriodicRefresh();
  }

  Future<void> setDecoyType(String type) async {
    currentDecoyType = type;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('decoy_widget_type', type);
    await HomeWidget.saveWidgetData<String>('decoy_widget_type', type);
    await refreshWidget();
    notifyListeners();
  }

  Future<void> _updateTimeOfDayIcon() async {
    final hour = DateTime.now().hour;
    // Day between 6:00 AM and 5:59 PM (hours 6..17), Night otherwise
    final icon = (hour >= 6 && hour < 18) ? 'sun' : 'moon';
    if (icon != currentIcon) {
      currentIcon = icon;
      notifyListeners();
    }
    await HomeWidget.saveWidgetData<String>('decoy_weather_icon', icon);
    await HomeWidget.saveWidgetData<String>('decoy_widget_type', currentDecoyType);
    await refreshWidget();
  }

  void _startPeriodicRefresh() {
    _hourlyUpdateTimer?.cancel();
    // Re-check every 15 minutes to transition between day and night icon naturally
    _hourlyUpdateTimer = Timer.periodic(const Duration(minutes: 15), (_) => _updateTimeOfDayIcon());
  }

  Future<void> refreshWidget() async {
    try {
      await HomeWidget.updateWidget(
        name: 'SosWidgetProvider',
        androidName: 'SosWidgetProvider',
      );
    } catch (e) {
      debugPrint('Error updating decoy widget: $e');
    }
  }

  @override
  void dispose() {
    _hourlyUpdateTimer?.cancel();
    super.dispose();
  }
}
