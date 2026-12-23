import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/device_config.dart';
import '../models/notification_preferences.dart';
import '../models/weather_reading.dart';

class PlantNotificationService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static const _channelId = 'swgt_plant_alerts';
  static const _channelName = 'Alerty SWGT Smart Home';
  static const _channelDesc = 'Powiadomienia o warunkach i statusie urządzeń SWGT';

  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.windows);

  static Future<void> init({bool requestPermission = false}) async {
    if (!isSupported) return;
    if (!_initialized) {
      const androidSettings = AndroidInitializationSettings(
        '@mipmap/ic_launcher',
      );
      const windowsSettings = WindowsInitializationSettings(
        appName: 'SWGT Smart Home',
        appUserModelId: 'Vmagic.SWGTPlant',
        guid: 'bca7ab5e-2231-4c25-a5e4-86c6c0667803',
      );
      const settings = InitializationSettings(
        android: androidSettings,
        windows: windowsSettings,
      );
      await _plugin.initialize(settings: settings);
      _initialized = true;
    }
    if (requestPermission && defaultTargetPlatform == TargetPlatform.android) {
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
    final details = NotificationDetails(
      android: const AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
        importance: Importance.high,
        priority: Priority.high,
      ),
      windows: WindowsNotificationDetails(
        duration: WindowsNotificationDuration.short,
        timestamp: DateTime.now(),
      ),
    );
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: details,
    );
  }

  static Future<void> showWateringNotification({
    required String deviceName,
    required bool simulated,
  }) async {
    final now = DateTime.now();
    final time = _time(now);
    await showNotification(
      id: _eventId(now, 5),
      title: simulated
          ? '$deviceName - podlewanie symulacyjne'
          : '$deviceName - podlewanie zaplanowane',
      body: simulated
          ? 'Podlano w trybie symulacyjnym o $time.'
          : 'Polecenie wysłano o $time. Pompka ruszy po wybudzeniu ESP32.',
    );
  }

  static Future<void> sendTestNotification({
    required String deviceName,
    required String deviceId,
  }) async {
    await init(requestPermission: true);
    await showNotification(
      id: 1000,
      title: '$deviceName ($deviceId)',
      body: 'Powiadomienia aplikacji SWGT Smart Home działają poprawnie.',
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
    final preferences = NotificationPreferences.fromStorage(prefs);
    if (!preferences.offline) {
      await prefs.setBool('offline_alert_active', false);
    }
    if (!preferences.waterLevel) {
      await prefs.setBool('water_level_alert_active', false);
    }
    if (!preferences.soilMoisture) {
      await prefs.setBool('soil_alert_active', false);
    }
    if (!preferences.temperature) {
      await prefs.setBool('temperature_alert_active', false);
    }
    if (!preferences.airHumidity) {
      await prefs.setBool('humidity_alert_active', false);
    }

    if (preferences.offline) {
      final offlineMin = offlineThresholdMinutes(
        config?.sleepIntervalMin ?? 30,
      );
      final age = DateTime.now().difference(latest.recordedAt);
      if (age >= Duration(minutes: offlineMin)) {
        final alertActive = prefs.getBool('offline_alert_active') ?? false;
        if (!alertActive) {
          await showNotification(
            id: 101,
            title: '$deviceName - brak pomiarów',
            body:
                'Urządzenie $deviceId nie wysłało danych od ponad ${age.inMinutes} min.',
          );
          await prefs.setBool('offline_alert_active', true);
        }
      } else {
        await prefs.setBool('offline_alert_active', false);
      }
    }

    final lastWateredAt = config?.lastWateredAt;
    if (preferences.watering &&
        lastWateredAt != null &&
        DateTime.now().difference(lastWateredAt).abs() <=
            const Duration(hours: 2)) {
      final wateringStamp = lastWateredAt.toUtc().toIso8601String();
      final lastNotified = prefs.getString('last_watering_done_stamp');
      if (lastNotified != wateringStamp) {
        await showNotification(
          id: _eventId(lastWateredAt, 6),
          title: '$deviceName - podlano roślinę',
          body: 'Podlewanie zakończono o ${_time(lastWateredAt)}.',
        );
        await prefs.setString('last_watering_done_stamp', wateringStamp);
      }
    }

    if (preferences.waterLevel && latest.waterLevelOk == false) {
      final alertActive = prefs.getBool('water_level_alert_active') ?? false;
      if (!alertActive) {
        await showNotification(
          id: 102,
          title: '$deviceName - brak wody w zbiorniku',
          body: 'Uzupełnij wodę, aby pompka mogła bezpiecznie podlać roślinę.',
        );
        await prefs.setBool('water_level_alert_active', true);
      }
    } else if (latest.waterLevelOk == true) {
      await prefs.setBool('water_level_alert_active', false);
    }

    final threshold = config?.moistureThreshold ?? 35;
    final soilValues = <double>[
      if (latest.soilMoisture1 != null) latest.soilMoisture1!,
      if (latest.soilMoisture2 != null) latest.soilMoisture2!,
    ];
    if (preferences.soilMoisture && soilValues.isNotEmpty) {
      final avgSoil = soilValues.reduce((a, b) => a + b) / soilValues.length;
      if (avgSoil < threshold) {
        final alertActive = prefs.getBool('soil_alert_active') ?? false;
        if (!alertActive) {
          await showNotification(
            id: 103,
            title: '$deviceName - sucha gleba',
            body:
                'Wilgotność gleby spadła do ${avgSoil.toStringAsFixed(0)}% (próg $threshold%).',
          );
          await prefs.setBool('soil_alert_active', true);
        }
      } else {
        await prefs.setBool('soil_alert_active', false);
      }
    }

    if (preferences.temperature &&
        (latest.temperature < 10.0 || latest.temperature > 35.0)) {
      final alertActive = prefs.getBool('temperature_alert_active') ?? false;
      if (!alertActive) {
        await showNotification(
          id: 104,
          title: '$deviceName - nietypowa temperatura',
          body:
              'Aktualna temperatura wokół rośliny to ${latest.temperature.toStringAsFixed(1)}°C.',
        );
        await prefs.setBool('temperature_alert_active', true);
      }
    } else if (latest.temperature >= 10.0 && latest.temperature <= 35.0) {
      await prefs.setBool('temperature_alert_active', false);
    }

    if (preferences.airHumidity &&
        (latest.humidity < 30.0 || latest.humidity > 75.0)) {
      final alertActive = prefs.getBool('humidity_alert_active') ?? false;
      if (!alertActive) {
        final direction = latest.humidity < 30.0 ? 'zbyt niska' : 'zbyt wysoka';
        await showNotification(
          id: 107,
          title: '$deviceName - $direction wilgotność powietrza',
          body:
              'Aktualna wilgotność powietrza wynosi ${latest.humidity.toStringAsFixed(0)}%.',
        );
        await prefs.setBool('humidity_alert_active', true);
      }
    } else if (latest.humidity >= 30.0 && latest.humidity <= 75.0) {
      await prefs.setBool('humidity_alert_active', false);
    }
  }
}

int _eventId(DateTime value, int salt) {
  return ((value.millisecondsSinceEpoch ~/ 1000) * 10 + salt) & 0x7fffffff;
}

String _time(DateTime value) {
  final hour = value.hour.toString().padLeft(2, '0');
  final minute = value.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}
