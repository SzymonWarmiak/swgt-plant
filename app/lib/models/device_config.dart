class DeviceConfig {
  const DeviceConfig({
    required this.deviceId,
    required this.name,
    required this.autoWaterEnabled,
    required this.moistureThreshold,
    required this.waterDurationSec,
    required this.waterNowPending,
    this.deviceType = 'plant_station',
    this.sleepIntervalMin = 30,
    this.shareCode,
    this.waterIntervalHours,
    this.nextScheduledWaterAt,
    this.lastWateredAt,
  });

  factory DeviceConfig.fromJson(Map<String, dynamic> json) {
    final rawSleep = (json['sleep_interval_min'] as num?)?.toInt() ?? 30;
    return DeviceConfig(
      deviceId: json['device_id'] as String,
      name: (json['name'] as String?) ?? 'Moja roślina',
      deviceType: (json['device_type'] as String?) ?? 'plant_station',
      sleepIntervalMin: rawSleep.clamp(1, 1440),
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
  final String deviceType;
  final int sleepIntervalMin;
  final String? shareCode;
  final bool autoWaterEnabled;
  final int moistureThreshold;
  final int waterDurationSec;
  final bool waterNowPending;
  final int? waterIntervalHours;
  final DateTime? nextScheduledWaterAt;
  final DateTime? lastWateredAt;

  DeviceConfig copyWith({
    String? name,
    String? deviceType,
    int? sleepIntervalMin,
    String? shareCode,
    bool? autoWaterEnabled,
    int? moistureThreshold,
    int? waterDurationSec,
    bool? waterNowPending,
    int? waterIntervalHours,
    bool clearWaterInterval = false,
    DateTime? nextScheduledWaterAt,
    bool clearNextScheduledWaterAt = false,
    DateTime? lastWateredAt,
  }) {
    return DeviceConfig(
      deviceId: deviceId,
      name: name ?? this.name,
      deviceType: deviceType ?? this.deviceType,
      sleepIntervalMin: sleepIntervalMin ?? this.sleepIntervalMin,
      shareCode: shareCode ?? this.shareCode,
      autoWaterEnabled: autoWaterEnabled ?? this.autoWaterEnabled,
      moistureThreshold: moistureThreshold ?? this.moistureThreshold,
      waterDurationSec: waterDurationSec ?? this.waterDurationSec,
      waterNowPending: waterNowPending ?? this.waterNowPending,
      waterIntervalHours: clearWaterInterval
          ? null
          : (waterIntervalHours ?? this.waterIntervalHours),
      nextScheduledWaterAt: clearNextScheduledWaterAt
          ? null
          : (nextScheduledWaterAt ?? this.nextScheduledWaterAt),
      lastWateredAt: lastWateredAt ?? this.lastWateredAt,
    );
  }

  Map<String, dynamic> toUpdateJson() {
    return {
      'name': name,
      'sleep_interval_min': sleepIntervalMin,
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

const sleepIntervalPresetsMinutes = [5, 15, 30, 60, 120, 360];

int offlineThresholdMinutes(int sleepIntervalMin) {
  final scaled = sleepIntervalMin * 3;
  return scaled < 90 ? 90 : scaled;
}

Duration onlineWindowDuration(int sleepIntervalMin) {
  final scaled = (sleepIntervalMin * 1.5).round();
  final minutes = scaled < 45 ? 45 : scaled;
  return Duration(minutes: minutes);
}

String formatSleepInterval(int minutes) {
  if (minutes < 60) return '$minutes min';
  if (minutes % 60 == 0) {
    final hours = minutes ~/ 60;
    return '$hours godz.';
  }
  final hours = minutes ~/ 60;
  final rem = minutes % 60;
  return '$hours godz. $rem min';
}

DateTime? _date(Object? value) {
  if (value is! String || value.isEmpty) return null;
  return DateTime.tryParse(value)?.toLocal();
}
