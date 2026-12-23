import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../models/device_config.dart';
import 'device_repository.dart';
import 'supabase_config.dart';

class SupabaseDeviceRepository implements DeviceRepository {
  const SupabaseDeviceRepository();

  static const _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  @override
  Future<DeviceConfig> connectDevice({
    required String deviceId,
    required String name,
    String deviceType = 'plant_station',
  }) async {
    final normalizedId = deviceId.trim().toUpperCase();
    final trimmedName = name.trim();
    final existing = await _findDevice(normalizedId);
    if (existing != null) {
      final changes = <String, dynamic>{};
      if (trimmedName.isNotEmpty && existing.name != trimmedName) {
        changes['name'] = trimmedName;
      }
      if (deviceType.isNotEmpty && existing.deviceType != deviceType) {
        changes['device_type'] = deviceType;
      }
      if (existing.shareCode == null || existing.shareCode!.trim().isEmpty) {
        changes['share_code'] = _generateShareCode();
      }
      if (changes.isEmpty) return existing;
      return _patchDevice(existing.deviceId, changes);
    }

    final response = await _request(
      () => http.post(
        _devicesUri(),
        headers: {...SupabaseConfig.headers, 'Prefer': 'return=representation'},
        body: jsonEncode({
          'device_id': normalizedId,
          'name': trimmedName,
          'device_type': deviceType,
          'sleep_interval_min': 30,
          'share_code': _generateShareCode(),
          'auto_water_enabled': false,
          'moisture_threshold': 35,
          'water_duration_sec': 5,
          'water_now_pending': false,
        }),
      ),
    );
    return _singleDevice(response);
  }

  @override
  Future<DeviceConfig> joinByShareCode(String shareCode) async {
    final normalized = _normalizeShareCode(shareCode);
    if (normalized.isEmpty) {
      throw const DeviceRepositoryException('Wpisz tajny kod dostępu.');
    }
    final response = await _request(
      () => http.get(
        _devicesUri(shareCode: normalized),
        headers: SupabaseConfig.headers,
      ),
    );
    final decoded = jsonDecode(response.body);
    if (decoded is! List) {
      throw const DeviceRepositoryException(
        'Odpowiedź serwera ma nieprawidłowy format.',
      );
    }
    if (decoded.isEmpty) {
      throw const DeviceRepositoryException(
        'Nieprawidłowy lub nieaktualny kod dostępu. Poproś właściciela płytki o kod z Ustawień.',
      );
    }
    return DeviceConfig.fromJson(decoded.first as Map<String, dynamic>);
  }

  @override
  Future<DeviceConfig> regenerateShareCode(String deviceId) {
    return _patchDevice(deviceId.trim().toUpperCase(), {
      'share_code': _generateShareCode(),
    });
  }

  @override
  Future<DeviceConfig> getDevice(String deviceId) async {
    final device = await _findDevice(deviceId.trim().toUpperCase());
    if (device == null) {
      throw const DeviceRepositoryException(
        'Nie znaleziono urządzenia o podanym kodzie.',
      );
    }
    return device;
  }

  @override
  Future<DeviceConfig> requestWatering(String deviceId) {
    return _patchDevice(deviceId, {'water_now_pending': true});
  }

  @override
  Future<DeviceConfig> updateDevice(DeviceConfig config) {
    return _patchDevice(config.deviceId, config.toUpdateJson());
  }

  Future<DeviceConfig?> _findDevice(String deviceId) async {
    final response = await _request(
      () => http.get(
        _devicesUri(deviceId: deviceId),
        headers: SupabaseConfig.headers,
      ),
    );
    final decoded = jsonDecode(response.body);
    if (decoded is! List) {
      throw const DeviceRepositoryException(
        'Odpowiedź serwera ma nieprawidłowy format.',
      );
    }
    if (decoded.isEmpty) return null;
    return DeviceConfig.fromJson(decoded.first as Map<String, dynamic>);
  }

  Future<DeviceConfig> _patchDevice(
    String deviceId,
    Map<String, dynamic> changes,
  ) async {
    final response = await _request(
      () => http.patch(
        _devicesUri(deviceId: deviceId),
        headers: {...SupabaseConfig.headers, 'Prefer': 'return=representation'},
        body: jsonEncode(changes),
      ),
    );
    return _singleDevice(response);
  }

  Uri _devicesUri({String? deviceId, String? shareCode}) {
    return Uri.parse('${SupabaseConfig.baseUrl}/rest/v1/devices').replace(
      queryParameters: {
        'select': '*',
        if (deviceId != null) 'device_id': 'eq.$deviceId',
        if (shareCode != null) 'share_code': 'eq.$shareCode',
      },
    );
  }

  String _generateShareCode() {
    final random = Random.secure();
    final chars = List.generate(
      8,
      (_) => _codeAlphabet[random.nextInt(_codeAlphabet.length)],
    );
    return '${chars.sublist(0, 4).join()}-${chars.sublist(4).join()}';
  }

  String _normalizeShareCode(String raw) {
    final cleaned = raw.trim().toUpperCase().replaceAll(
      RegExp(r'[^A-Z0-9]'),
      '',
    );
    if (cleaned.length == 8) {
      return '${cleaned.substring(0, 4)}-${cleaned.substring(4)}';
    }
    return raw.trim().toUpperCase();
  }

  Future<http.Response> _request(
    Future<http.Response> Function() request,
  ) async {
    try {
      final response = await request().timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        if (response.body.contains('share_code')) {
          throw const DeviceRepositoryException(
            'Brak kolumny share_code w tabeli devices w Supabase. Wykonaj migrację SQL.',
          );
        }
        throw DeviceRepositoryException(
          'Serwer zwrócił błąd ${response.statusCode}. Sprawdź konfigurację tabeli devices i polityki RLS.',
        );
      }
      return response;
    } on DeviceRepositoryException {
      rethrow;
    } on Object {
      throw const DeviceRepositoryException(
        'Nie udało się połączyć z Supabase. Sprawdź internet i spróbuj ponownie.',
      );
    }
  }

  DeviceConfig _singleDevice(http.Response response) {
    final decoded = jsonDecode(response.body);
    if (decoded is! List || decoded.isEmpty) {
      throw const DeviceRepositoryException(
        'Supabase nie zwrócił zapisanego urządzenia.',
      );
    }
    return DeviceConfig.fromJson(decoded.first as Map<String, dynamic>);
  }
}
