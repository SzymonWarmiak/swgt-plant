class WeatherReading {
  const WeatherReading({
    required this.recordedAt,
    required this.temperature,
    required this.pressure,
    required this.humidity,
    this.soilMoisture1,
    this.soilMoisture2,
    this.waterLevelOk,
    this.deviceId,
  });

  final DateTime recordedAt;
  final double temperature;
  final double pressure;
  final double humidity;
  final double? soilMoisture1;
  final double? soilMoisture2;
  final bool? waterLevelOk;
  final String? deviceId;
}
