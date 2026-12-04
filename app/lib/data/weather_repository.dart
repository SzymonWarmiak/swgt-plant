import '../models/weather_reading.dart';

abstract interface class WeatherRepository {
  Future<List<WeatherReading>> getRecentReadings({String? deviceId});
}

class WeatherRepositoryException implements Exception {
  const WeatherRepositoryException(this.message);

  final String message;

  @override
  String toString() => message;
}
