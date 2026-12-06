import 'package:shared_preferences/shared_preferences.dart';

class NotificationPreferences {
  const NotificationPreferences({
    this.watering = true,
    this.waterLevel = true,
    this.soilMoisture = true,
    this.temperature = true,
    this.airHumidity = true,
    this.offline = true,
  });

  static const wateringKey = 'notification_watering';
  static const waterLevelKey = 'notification_water_level';
  static const soilMoistureKey = 'notification_soil_moisture';
  static const temperatureKey = 'notification_temperature';
  static const airHumidityKey = 'notification_air_humidity';
  static const offlineKey = 'offline_alerts';

  final bool watering;
  final bool waterLevel;
  final bool soilMoisture;
  final bool temperature;
  final bool airHumidity;
  final bool offline;

  factory NotificationPreferences.fromStorage(SharedPreferences preferences) {
    final legacyAlerts = preferences.getBool('notifications') ?? true;
    return NotificationPreferences(
      watering: preferences.getBool(wateringKey) ?? legacyAlerts,
      waterLevel: preferences.getBool(waterLevelKey) ?? legacyAlerts,
      soilMoisture: preferences.getBool(soilMoistureKey) ?? legacyAlerts,
      temperature: preferences.getBool(temperatureKey) ?? legacyAlerts,
      airHumidity: preferences.getBool(airHumidityKey) ?? legacyAlerts,
      offline: preferences.getBool(offlineKey) ?? true,
    );
  }

  NotificationPreferences copyWith({
    bool? watering,
    bool? waterLevel,
    bool? soilMoisture,
    bool? temperature,
    bool? airHumidity,
    bool? offline,
  }) {
    return NotificationPreferences(
      watering: watering ?? this.watering,
      waterLevel: waterLevel ?? this.waterLevel,
      soilMoisture: soilMoisture ?? this.soilMoisture,
      temperature: temperature ?? this.temperature,
      airHumidity: airHumidity ?? this.airHumidity,
      offline: offline ?? this.offline,
    );
  }

  Future<void> save(SharedPreferences preferences) async {
    await Future.wait([
      preferences.setBool(wateringKey, watering),
      preferences.setBool(waterLevelKey, waterLevel),
      preferences.setBool(soilMoistureKey, soilMoisture),
      preferences.setBool(temperatureKey, temperature),
      preferences.setBool(airHumidityKey, airHumidity),
      preferences.setBool(offlineKey, offline),
    ]);
  }
}
