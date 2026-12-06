import '../models/weather_reading.dart';
import 'weather_repository.dart';

class MockWeatherRepository implements WeatherRepository {
  @override
  Future<List<WeatherReading>> getRecentReadings({String? deviceId}) async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final now = DateTime.now();
    const temperatures = [
      19.6,
      19.4,
      19.1,
      18.9,
      19.3,
      20.2,
      21.4,
      22.1,
      22.8,
      23.2,
      23.6,
      23.4,
      22.9,
      22.6,
      22.4,
      22.7,
    ];
    const humidity = [
      62.0,
      64.0,
      65.0,
      67.0,
      65.0,
      61.0,
      58.0,
      56.0,
      54.0,
      52.0,
      51.0,
      53.0,
      55.0,
      56.0,
      57.0,
      56.0,
    ];
    const pressure = [
      1012.1,
      1012.3,
      1012.5,
      1012.7,
      1012.6,
      1012.4,
      1012.2,
      1012.0,
      1011.8,
      1011.7,
      1011.9,
      1012.1,
      1012.3,
      1012.5,
      1012.7,
      1012.8,
    ];
    const soilMoisture1 = [
      58.0,
      56.0,
      54.0,
      51.0,
      48.0,
      45.0,
      42.0,
      39.0,
      36.0,
      34.0,
      38.0,
      43.0,
      47.0,
      50.0,
      48.0,
      46.0,
    ];
    const soilMoisture2 = [
      63.0,
      61.0,
      59.0,
      57.0,
      54.0,
      51.0,
      48.0,
      45.0,
      42.0,
      40.0,
      44.0,
      49.0,
      53.0,
      56.0,
      54.0,
      52.0,
    ];

    return List<WeatherReading>.generate(temperatures.length, (index) {
      final stepsFromNow = temperatures.length - 1 - index;
      return WeatherReading(
        recordedAt: now.subtract(Duration(minutes: stepsFromNow * 30)),
        temperature: temperatures[index],
        pressure: pressure[index],
        humidity: humidity[index],
        soilMoisture1: soilMoisture1[index],
        soilMoisture2: soilMoisture2[index],
        waterLevelOk: true,
        deviceId: deviceId ?? 'SWGT-DEMO',
      );
    });
  }
}
