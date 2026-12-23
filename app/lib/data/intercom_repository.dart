import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/intercom_state.dart';
import 'supabase_config.dart';

abstract interface class IntercomRepository {
  Future<IntercomState> getState(String deviceId);

  Future<List<IntercomEvent>> getEvents(String deviceId, {int limit = 25});

  Future<IntercomState> patchState(
    String deviceId,
    Map<String, dynamic> changes,
  );

  String liveCloudImageUrl(String deviceId);

  Future<void> registerPushToken({
    required String deviceId,
    required String fcmToken,
    String platform = 'android',
  });
}

class IntercomRepositoryException implements Exception {
  const IntercomRepositoryException(this.message);

  final String message;

  @override
  String toString() => message;
}

class SupabaseIntercomRepository implements IntercomRepository {
  const SupabaseIntercomRepository();

  Uri _stateUri(String deviceId) {
    return Uri.parse('${SupabaseConfig.baseUrl}/rest/v1/intercom_state')
        .replace(
          queryParameters: {
            'select': '*',
            'device_id': 'eq.${deviceId.trim().toUpperCase()}',
          },
        );
  }

  @override
  String liveCloudImageUrl(String deviceId) {
    final id = deviceId.trim().toUpperCase();
    return '${SupabaseConfig.baseUrl}/storage/v1/object/public/intercom-media/$id/live.jpg';
  }

  @override
  Future<IntercomState> getState(String deviceId) async {
    final normalized = deviceId.trim().toUpperCase();
    try {
      final response = await http
          .get(_stateUri(normalized), headers: SupabaseConfig.headers)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw IntercomRepositoryException(
          'Błąd pobierania stanu domofonu (${response.statusCode}).',
        );
      }
      final decoded = jsonDecode(response.body);
      if (decoded is List && decoded.isNotEmpty) {
        return IntercomState.fromJson(decoded.first as Map<String, dynamic>);
      }
      return IntercomState(deviceId: normalized);
    } on IntercomRepositoryException {
      rethrow;
    } on Object {
      throw const IntercomRepositoryException(
        'Nie udało się połączyć z Supabase.',
      );
    }
  }

  @override
  Future<List<IntercomEvent>> getEvents(
    String deviceId, {
    int limit = 25,
  }) async {
    final normalized = deviceId.trim().toUpperCase();
    final uri = Uri.parse('${SupabaseConfig.baseUrl}/rest/v1/intercom_events')
        .replace(
          queryParameters: {
            'select': '*',
            'device_id': 'eq.$normalized',
            'order': 'created_at.desc',
            'limit': '$limit',
          },
        );
    try {
      final response = await http
          .get(uri, headers: SupabaseConfig.headers)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw IntercomRepositoryException(
          'Błąd pobierania historii dzwonków (${response.statusCode}).',
        );
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(IntercomEvent.fromJson)
          .toList();
    } on IntercomRepositoryException {
      rethrow;
    } on Object {
      throw const IntercomRepositoryException(
        'Nie udało się pobrać historii dzwonków.',
      );
    }
  }

  @override
  Future<IntercomState> patchState(
    String deviceId,
    Map<String, dynamic> changes,
  ) async {
    final normalized = deviceId.trim().toUpperCase();
    final uri = Uri.parse('${SupabaseConfig.baseUrl}/rest/v1/intercom_state')
        .replace(queryParameters: {'on_conflict': 'device_id'});
    final body = <String, dynamic>{
      'device_id': normalized,
      ...changes,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    try {
      final response = await http
          .post(
            uri,
            headers: {
              ...SupabaseConfig.headers,
              'Prefer': 'resolution=merge-duplicates,return=representation',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw IntercomRepositoryException(
          'Błąd aktualizacji stanu domofonu (${response.statusCode}).',
        );
      }
      final decoded = jsonDecode(response.body);
      if (decoded is List && decoded.isNotEmpty) {
        return IntercomState.fromJson(decoded.first as Map<String, dynamic>);
      }
      return await getState(normalized);
    } on IntercomRepositoryException {
      rethrow;
    } on Object {
      throw const IntercomRepositoryException(
        'Nie udało się wysłać polecenia do domofonu.',
      );
    }
  }

  @override
  Future<void> registerPushToken({
    required String deviceId,
    required String fcmToken,
    String platform = 'android',
  }) async {
    final normalized = deviceId.trim().toUpperCase();
    final uri =
        Uri.parse(
          '${SupabaseConfig.baseUrl}/rest/v1/device_push_tokens',
        ).replace(queryParameters: {'on_conflict': 'device_id,fcm_token'});
    try {
      await http
          .post(
            uri,
            headers: {
              ...SupabaseConfig.headers,
              'Prefer': 'resolution=merge-duplicates,return=minimal',
            },
            body: jsonEncode({
              'device_id': normalized,
              'fcm_token': fcmToken,
              'platform': platform,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            }),
          )
          .timeout(const Duration(seconds: 10));
    } on Object {
      return;
    }
  }
}

class MockIntercomRepository implements IntercomRepository {
  IntercomState _state = IntercomState(
    deviceId: 'SWGT-CAM1',
    isAwake: true,
    awakeUntil: DateTime.now().add(const Duration(minutes: 2)),
    keepAwake: false,
    liveCloudEnabled: false,
    flashEnabled: false,
    awakeWindowSec: 120,
    lastRingAt: DateTime.now().subtract(const Duration(minutes: 1)),
  );

  @override
  String liveCloudImageUrl(String deviceId) => '';

  @override
  Future<IntercomState> getState(String deviceId) async => _state;

  @override
  Future<List<IntercomEvent>> getEvents(
    String deviceId, {
    int limit = 25,
  }) async {
    return [
      IntercomEvent(
        id: 1,
        deviceId: deviceId,
        eventType: 'ring',
        createdAt: DateTime.now().subtract(const Duration(minutes: 1)),
      ),
    ];
  }

  @override
  Future<IntercomState> patchState(
    String deviceId,
    Map<String, dynamic> changes,
  ) async {
    DateTime? parsedUntil;
    if (changes['awake_until'] is String) {
      parsedUntil = DateTime.tryParse(
        changes['awake_until'] as String,
      )?.toLocal();
    }
    _state = _state.copyWith(
      keepAwake: changes['keep_awake'] as bool?,
      liveCloudEnabled: changes['live_cloud_enabled'] as bool?,
      flashEnabled: changes['flash_enabled'] as bool?,
      captureNowPending: changes['capture_now_pending'] as bool?,
      sleepNowPending: changes['sleep_now_pending'] as bool?,
      awakeWindowSec: (changes['awake_window_sec'] as num?)?.toInt(),
      awakeUntil: parsedUntil,
      isAwake: changes['sleep_now_pending'] == true ? false : null,
    );
    return _state;
  }

  @override
  Future<void> registerPushToken({
    required String deviceId,
    required String fcmToken,
    String platform = 'android',
  }) async {}
}
