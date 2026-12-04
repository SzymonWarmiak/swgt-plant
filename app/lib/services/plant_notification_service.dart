import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/device_config.dart';
import '../models/weather_reading.dart';

class PlantNotificationService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static const _channelId = 'swgt_plant_alerts';
  static const _channelName = 'Alerty SWGT Plant';
  static const _channelDesc = 'Powiadomienia o warunkach i statusie stacji';

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> init({bool requestPermission = false}) async {
    if (!isSupported) return;
    if (!_initialized) {
      const androidSettings = AndroidInitializationSettings(
        '@mipmap/ic_launcher',
      );
      const settings = InitializationSettings(android: androidSettings);
      await _plugin.initialize(settings);
      _initialized = true;
    }
    if (requestPermission) {
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    }
  }

  static Future<void> showNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    if (!isSupported) return;
    await init();
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
        importance: Importance.high,
        priority: Priority.high,
      ),
    );
    await _plugin.show(id, title, body, details);
  }

  static Future<void> sendTestNotification({
    required String deviceName,
    required String deviceId,
  }) async {
    await init(requestPermission: true);
    await showNotification(
      id: 1000,
      title: '$deviceName ($deviceId)',
      body: 'Powiadomienia SWGT Plant działają poprawnie.',
    );
  }

  static Future<void> evaluateAndNotify({
    required SharedPreferences prefs,
    required String deviceName,
    required String deviceId,
    required WeatherReading? latest,
    DeviceConfig? config,
  }) async {
    if (!isSupported || latest == null) return;
    final alertsEnabled = prefs.getBool('notifications') ?? true;
    final offlineEnabled = prefs.getBool('offline_alerts') ?? true;
    final readingStamp = latest.recordedAt.toUtc().toIso8601String();

    if (offlineEnabled) {
      final age = DateTime.now().difference(latest.recordedAt);
      if (age >= const Duration(minutes: 90)) {
        final lastOfflineKey = prefs.getString('last_offline_alert_stamp');
        if (lastOfflineKey != readingStamp) {
          await showNotification(
            id: 101,
            title: '$deviceName — brak pomiarów',
            body:
                'Urządzenie $deviceId nie wysłało danych od ponad ${age.inMinutes} min.',
          );
          await prefs.setString('last_offline_alert_stamp', readingStamp);
        }
      }
    }

    if (!alertsEnabled) return;

    if (latest.waterLevelOk == false) {
      final lastWaterKey = prefs.getString('last_water_alert_stamp');
      if (lastWaterKey != readingStamp) {
        await showNotification(
          id: 102,
          title: '$deviceName — brak wody w zbiorniku',
          body: 'Uzupełnij wodę, aby pompka mogła bezpiecznie podlać roślinę.',
        );
        await prefs.setString('last_water_alert_stamp', readingStamp);
      }
    }

    final threshold = config?.moistureThreshold ?? 35;
    final soilValues = <double>[
      if (latest.soilMoisture1 != null) latest.soilMoisture1!,
      if (latest.soilMoisture2 != null) latest.soilMoisture2!,
    ];
    if (soilValues.isNotEmpty) {
      final avgSoil =
          soilValues.reduce((a, b) => a + b) / soilValues.length;
      if (avgSoil < threshold) {
        final lastSoilKey = prefs.getString('last_soil_alert_stamp');
        if (lastSoilKey != readingStamp) {
          await showNotification(
            id: 103,
            title: '$deviceName — sucha gleba',
            body:
                'Wilgotność gleby spadła do ${avgSoil.toStringAsFixed(0)}% (próg $threshold%).',
          );
          await prefs.setString('last_soil_alert_stamp', readingStamp);
        }
      }
    }

    if (latest.temperature < 10.0 || latest.temperature > 35.0) {
      final lastTempKey = prefs.getString('last_temp_alert_stamp');
      if (lastTempKey != readingStamp) {
        await showNotification(
          id: 104,
          title: '$deviceName — nietypowa temperatura',
          body:
              'Aktualna temperatura wokół rośliny to ${latest.temperature.toStringAsFixed(1)}°C.',
        );
        await prefs.setString('last_temp_alert_stamp', readingStamp);
      }
    }
  }
}
