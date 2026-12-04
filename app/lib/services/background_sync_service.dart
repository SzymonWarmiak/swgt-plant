import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../data/supabase_device_repository.dart';
import '../data/supabase_weather_repository.dart';
import '../models/device_config.dart';
import 'plant_notification_service.dart';
import 'plant_widget_service.dart';

const _periodicTaskId = 'swgt_periodic_sync_v1';
const _periodicTaskName = 'swgtPeriodicSync';

@pragma('vm:entry-point')
void swgtBackgroundDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      final prefs = await SharedPreferences.getInstance();
      final deviceId = prefs.getString('device_id');
      final demoMode = prefs.getBool('demo_mode') ?? false;
      if (deviceId == null || deviceId.isEmpty || demoMode) {
        return true;
      }

      final deviceName = prefs.getString('device_name') ?? deviceId;
      const weatherRepo = SupabaseWeatherRepository();
      const deviceRepo = SupabaseDeviceRepository();

      final readings = await weatherRepo.getRecentReadings(deviceId: deviceId);
      final latest = readings.isNotEmpty ? readings.last : null;

      DeviceConfig? config;
      try {
        config = await deviceRepo.getDevice(deviceId);
      } on Object catch (error) {
        debugPrint('Background device fetch skipped: $error');
      }

      await PlantWidgetService.updateFromReading(
        deviceName: deviceName,
        deviceId: deviceId,
        reading: latest,
      );

      await PlantNotificationService.evaluateAndNotify(
        prefs: prefs,
        deviceName: deviceName,
        deviceId: deviceId,
        latest: latest,
        config: config,
      );
    } on Object catch (error) {
      debugPrint('Background sync error: $error');
    }
    return true;
  });
}

class BackgroundSyncService {
  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> initialize() async {
    if (!isSupported) return;
    await Workmanager().initialize(swgtBackgroundDispatcher);
    await Workmanager().registerPeriodicTask(
      _periodicTaskId,
      _periodicTaskName,
      frequency: const Duration(minutes: 15),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      constraints: Constraints(networkType: NetworkType.connected),
    );
  }
}
