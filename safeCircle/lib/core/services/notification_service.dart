import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/material.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import '../../main.dart';
import '../../features/location/presentation/screens/area_safety_details_screen.dart';

class LocalNotificationService {
  static final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  static final StreamController<String> selectNotificationStream =
      StreamController<String>.broadcast();
      
  static String? pendingPayload;

  static Future<void> initialize() async {
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const DarwinInitializationSettings initializationSettingsDarwin =
        DarwinInitializationSettings();

    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsDarwin,
      macOS: initializationSettingsDarwin,
    );

    await _notificationsPlugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        if (response.payload != null && response.payload!.isNotEmpty && response.payload != 'risk_alert' && response.payload != 'simulation') {
          pendingPayload = response.payload;
          selectNotificationStream.add(response.payload!);
        }
        debugPrint('Notification tapped: ${response.payload}');
      },
    );
  }

  /// Displays an ultra-urgent, high-priority emergency heads-up notification with siren & vibration
  /// whenever another circle member triggers SOS!
  static Future<void> showSosEmergencyNotification({
    required String memberName,
    required double latitude,
    required double longitude,
    String? distanceText,
    int? batteryLevel,
    required String sosEventId,
  }) async {
    final Int64List vibrationPattern = Int64List.fromList([0, 800, 400, 800, 400, 800]);

    final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      'safecircle_sos_critical',
      '🚨 Critical Emergency SOS Alerts',
      channelDescription: 'Immediate full-priority alerts when a circle member triggers SOS',
      importance: Importance.max,
      priority: Priority.high,
      ticker: '🚨 SOS Emergency Alert!',
      color: const Color(0xFFFF2222),
      enableLights: true,
      ledColor: const Color(0xFFFF0000),
      ledOnMs: 1000,
      ledOffMs: 500,
      enableVibration: true,
      vibrationPattern: vibrationPattern,
      category: AndroidNotificationCategory.alarm,
      fullScreenIntent: true,
      audioAttributesUsage: AudioAttributesUsage.alarm,
    );

    final NotificationDetails platformDetails = NotificationDetails(
      android: androidDetails,
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: InterruptionLevel.critical,
      ),
    );

    final title = '🚨 EMERGENCY SOS: $memberName Needs Help!';
    final body = distanceText != null && distanceText.isNotEmpty
        ? '📍 $distanceText away • ${batteryLevel != null ? 'Battery $batteryLevel% • ' : ''}Tap to track live GPS pin immediately!'
        : 'Live GPS location available. Tap to track and navigate to them immediately!';

    await _notificationsPlugin.show(
      id: 999, // Distinct ID for SOS
      title: title,
      body: body,
      notificationDetails: platformDetails,
      payload: 'sos_navigate:$sosEventId:$latitude:$longitude:$memberName',
    );
  }

  static Future<void> showLocationNotification({
    required String areaName,
    required String status,
    required String payload,
    required bool isHighRisk,
  }) async {
    // Basic channel details for Android
    AndroidNotificationDetails androidPlatformChannelSpecifics =
        AndroidNotificationDetails(
      'safecircle_alerts',
      'Safety Alerts',
      channelDescription: 'Notifications for location tracking and risk areas',
      importance: Importance.max,
      priority: Priority.high,
      ticker: 'ticker',
      color: isHighRisk ? const Color(0xFFEF4444) : const Color(0xFF3B82F6),
    );

    NotificationDetails platformChannelSpecifics = NotificationDetails(
      android: androidPlatformChannelSpecifics,
      iOS: const DarwinNotificationDetails(),
    );

    final title = isHighRisk ? '⚠️ High Risk Area Detected' : '✅ Safe Area Detected';
    final body = isHighRisk
        ? 'You entered $areaName. Status: High Risk ($status). Tap for details & share location.'
        : 'You entered $areaName. Status: Safe. Tap for details.';

    await _notificationsPlugin.show(
      id: 0, // Using same ID will overwrite previous notification (good for live tracking)
      title: title,
      body: body,
      notificationDetails: platformChannelSpecifics,
      payload: payload,
    );
  }
}
