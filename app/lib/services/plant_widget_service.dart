import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../models/weather_reading.dart';

class PlantWidgetService {
  static const _androidWidgetName = 'PlantWidgetProvider';

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> updateFromReading({
    required String deviceName,
    required String deviceId,
    required WeatherReading? reading,
  }) async {
    if (!isSupported) return;
    try {
      await HomeWidget.saveWidgetData<String>(
        'widget_title',
        '$deviceName · $deviceId',
      );

      if (reading == null) {
        await HomeWidget.saveWidgetData<String>('widget_status', 'BRAK DANYCH');
        await HomeWidget.saveWidgetData<bool>('widget_online', false);
        await HomeWidget.saveWidgetData<String>('widget_temp', '--.-°');
        await HomeWidget.saveWidgetData<String>(
          'widget_humidity',
          'Powietrze: --%',
        );
        await HomeWidget.saveWidgetData<String>(
          'widget_pressure',
          'Ciśnienie: -- hPa',
        );
        await HomeWidget.saveWidgetData<String>('widget_soil', 'Gleba: --');
        await HomeWidget.saveWidgetData<String>(
          'widget_updated',
          'Brak pomiarów w bazie',
        );
      } else {
        final online =
            DateTime.now().difference(reading.recordedAt) <=
            const Duration(minutes: 45);
        final soilValues = <double>[
          if (reading.soilMoisture1 != null) reading.soilMoisture1!,
          if (reading.soilMoisture2 != null) reading.soilMoisture2!,
        ];
        final soilText = soilValues.isEmpty
            ? 'Gleba: --'
            : 'Gleba: ${(soilValues.reduce((a, b) => a + b) / soilValues.length).toStringAsFixed(0)}%';

        final day = reading.recordedAt.day.toString().padLeft(2, '0');
        final month = reading.recordedAt.month.toString().padLeft(2, '0');
        final hour = reading.recordedAt.hour.toString().padLeft(2, '0');
        final minute = reading.recordedAt.minute.toString().padLeft(2, '0');

        await HomeWidget.saveWidgetData<String>(
          'widget_status',
          online ? 'ONLINE' : 'OFFLINE',
        );
        await HomeWidget.saveWidgetData<bool>('widget_online', online);
        await HomeWidget.saveWidgetData<String>(
          'widget_temp',
          '${reading.temperature.toStringAsFixed(1)}°',
        );
        await HomeWidget.saveWidgetData<String>(
          'widget_humidity',
          'Powietrze: ${reading.humidity.toStringAsFixed(0)}%',
        );
        await HomeWidget.saveWidgetData<String>(
          'widget_pressure',
          'Ciśnienie: ${reading.pressure.toStringAsFixed(0)} hPa',
        );
        await HomeWidget.saveWidgetData<String>('widget_soil', soilText);
        await HomeWidget.saveWidgetData<String>(
          'widget_updated',
          'Pomiar: $day.$month, $hour:$minute',
        );
      }

      await HomeWidget.updateWidget(androidName: _androidWidgetName);
    } on Object catch (error) {
      debugPrint('Widget update skipped: $error');
    }
  }
}
