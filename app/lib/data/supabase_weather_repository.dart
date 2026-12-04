import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/weather_reading.dart';
import 'supabase_config.dart';
import 'weather_repository.dart';

class SupabaseWeatherRepository implements WeatherRepository {
  const SupabaseWeatherRepository();

  @override
  Future<List<WeatherReading>> getRecentReadings({String? deviceId}) async {
    final query = <String, String>{
      'select': '*',
      'order': 'created_at.desc',
      'limit': '100',
      if (deviceId != null && deviceId.isNotEmpty) 'device_id': 'eq.$deviceId',
    };
    final uri = Uri.parse('${SupabaseConfig.baseUrl}/rest/v1/measurements')
        .replace(queryParameters: query);

    try {
      final response = await http
          .get(
            uri,
            headers: {...SupabaseConfig.headers, 'Cache-Control': 'no-cache'},
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw WeatherRepositoryException(
          'Serwer zwrócił błąd ${response.statusCode}.',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! List) {
        throw const WeatherRepositoryException(
          'Odpowiedź serwera ma nieprawidłowy format.',
        );
      }

      final readings = decoded.map((item) {
        if (item is! Map<String, dynamic>) {
          throw const WeatherRepositoryException(
            'Pomiar ma nieprawidłowy format.',
          );
        }
        return WeatherReading(
          recordedAt: DateTime.parse(item['created_at'] as String).toLocal(),
          temperature: (item['temperature'] as num).toDouble(),
          pressure: (item['pressure'] as num).toDouble(),
          humidity: (item['humidity'] as num).toDouble(),
          soilMoisture1: (item['soil_moisture_1'] as num?)?.toDouble(),
          soilMoisture2: (item['soil_moisture_2'] as num?)?.toDouble(),
          waterLevelOk: item['water_level_ok'] as bool?,
          deviceId: item['device_id'] as String?,
        );
      }).toList();

      return readings.reversed.toList();
    } on WeatherRepositoryException {
      rethrow;
    } on FormatException {
      throw const WeatherRepositoryException(
        'Nie udało się odczytać danych z serwera.',
      );
    } on Object {
      throw const WeatherRepositoryException(
        'Nie udało się połączyć z Supabase. Sprawdź internet i spróbuj ponownie.',
      );
    }
  }
}
