import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class SavedDevice {
  const SavedDevice({
    required this.deviceId,
    required this.name,
    this.deviceType = 'plant_station',
  });

  factory SavedDevice.fromJson(Map<String, dynamic> json) {
    return SavedDevice(
      deviceId: (json['device_id'] as String? ?? '').trim().toUpperCase(),
      name: (json['name'] as String? ?? '').trim(),
      deviceType: (json['device_type'] as String? ?? 'plant_station').trim(),
    );
  }

  final String deviceId;
  final String name;
  final String deviceType;

  String get displayName => name.isNotEmpty ? name : deviceId;

  Map<String, dynamic> toJson() {
    return {
      'device_id': deviceId,
      'name': name,
      'device_type': deviceType,
    };
  }

  SavedDevice copyWith({String? name, String? deviceType}) {
    return SavedDevice(
      deviceId: deviceId,
      name: name ?? this.name,
      deviceType: deviceType ?? this.deviceType,
    );
  }

  static const _storageKey = 'saved_devices';

  static List<SavedDevice> loadFromPrefs(SharedPreferences prefs) {
    final raw = prefs.getString(_storageKey);
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final parsed = <SavedDevice>[];
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final device = SavedDevice.fromJson(item);
              if (device.deviceId.isNotEmpty) {
                parsed.add(device);
              }
            }
          }
          if (parsed.isNotEmpty) return parsed;
        }
      } on Object {
        return _migrateLegacy(prefs);
      }
    }
    return _migrateLegacy(prefs);
  }

  static List<SavedDevice> _migrateLegacy(SharedPreferences prefs) {
    final legacyId = prefs.getString('device_id')?.trim().toUpperCase();
    if (legacyId == null || legacyId.isEmpty) return const [];
    final legacyName = prefs.getString('device_name')?.trim() ?? legacyId;
    return [SavedDevice(deviceId: legacyId, name: legacyName)];
  }

  static Future<void> saveToPrefs(
    SharedPreferences prefs,
    List<SavedDevice> devices, {
    SavedDevice? primary,
  }) async {
    final encoded = jsonEncode(devices.map((d) => d.toJson()).toList());
    await prefs.setString(_storageKey, encoded);
    final chosen = primary ?? (devices.isNotEmpty ? devices.first : null);
    if (chosen != null) {
      await prefs.setString('device_id', chosen.deviceId);
      await prefs.setString('device_name', chosen.displayName);
    } else {
      await prefs.remove('device_id');
      await prefs.remove('device_name');
    }
  }
}
