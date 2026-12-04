class DeviceConfig {
  const DeviceConfig({
    required this.deviceId,
    required this.name,
    required this.autoWaterEnabled,
    required this.moistureThreshold,
    required this.waterDurationSec,
    required this.waterNowPending,
    this.shareCode,
    this.waterIntervalHours,
    this.nextScheduledWaterAt,
    this.lastWateredAt,
  });

  factory DeviceConfig.fromJson(Map<String, dynamic> json) {
    return DeviceConfig(
      deviceId: json['device_id'] as String,
      name: (json['name'] as String?) ?? 'Moja roślina',
      shareCode: json['share_code'] as String?,
      autoWaterEnabled: (json['auto_water_enabled'] as bool?) ?? false,
      moistureThreshold: (json['moisture_threshold'] as num?)?.toInt() ?? 35,
      waterDurationSec: (json['water_duration_sec'] as num?)?.toInt() ?? 5,
      waterNowPending: (json['water_now_pending'] as bool?) ?? false,
      waterIntervalHours: (json['water_interval_hours'] as num?)?.toInt(),
      nextScheduledWaterAt: _date(json['next_scheduled_water_at']),
      lastWateredAt: _date(json['last_watered_at']),
    );
  }

  final String deviceId;
  final String name;
  final String? shareCode;
  final bool autoWaterEnabled;
  final int moistureThreshold;
  final int waterDurationSec;
  final bool waterNowPending;
  final int? waterIntervalHours;
  final DateTime? nextScheduledWaterAt;
  final DateTime? lastWateredAt;

  Map<String, dynamic> toUpdateJson() {
    return {
      'name': name,
      'auto_water_enabled': autoWaterEnabled,
      'moisture_threshold': moistureThreshold,
      'water_duration_sec': waterDurationSec,
      'water_interval_hours': waterIntervalHours,
      'next_scheduled_water_at': nextScheduledWaterAt
          ?.toUtc()
          .toIso8601String(),
    };
  }
}

DateTime? _date(Object? value) {
  if (value is! String || value.isEmpty) return null;
  return DateTime.tryParse(value)?.toLocal();
}
