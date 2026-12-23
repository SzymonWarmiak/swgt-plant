class IntercomState {
  const IntercomState({
    required this.deviceId,
    this.isAwake = false,
    this.awakeUntil,
    this.keepAwake = false,
    this.liveCloudEnabled = false,
    this.flashEnabled = false,
    this.captureNowPending = false,
    this.sleepNowPending = false,
    this.localIp,
    this.awakeWindowSec = 120,
    this.lastRingAt,
    this.lastSnapshotUrl,
  });

  factory IntercomState.fromJson(Map<String, dynamic> json) {
    final rawWin = (json['awake_window_sec'] as num?)?.toInt() ?? 120;
    return IntercomState(
      deviceId: (json['device_id'] as String? ?? '').trim().toUpperCase(),
      isAwake: (json['is_awake'] as bool?) ?? false,
      awakeUntil: _parseDate(json['awake_until']),
      keepAwake: (json['keep_awake'] as bool?) ?? false,
      liveCloudEnabled: (json['live_cloud_enabled'] as bool?) ?? false,
      flashEnabled: (json['flash_enabled'] as bool?) ?? false,
      captureNowPending: (json['capture_now_pending'] as bool?) ?? false,
      sleepNowPending: (json['sleep_now_pending'] as bool?) ?? false,
      localIp: (json['local_ip'] as String?)?.trim(),
      awakeWindowSec: rawWin.clamp(30, 900),
      lastRingAt: _parseDate(json['last_ring_at']),
      lastSnapshotUrl: (json['last_snapshot_url'] as String?)?.trim(),
    );
  }

  final String deviceId;
  final bool isAwake;
  final DateTime? awakeUntil;
  final bool keepAwake;
  final bool liveCloudEnabled;
  final bool flashEnabled;
  final bool captureNowPending;
  final bool sleepNowPending;
  final String? localIp;
  final int awakeWindowSec;
  final DateTime? lastRingAt;
  final String? lastSnapshotUrl;

  bool get isEffectivelyAwake {
    if (!isAwake || sleepNowPending) return false;
    if (keepAwake) return true;
    final until = awakeUntil;
    if (until == null) return true;
    return until.isAfter(DateTime.now().subtract(const Duration(seconds: 10)));
  }

  int get remainingSeconds {
    if (!isEffectivelyAwake) return 0;
    if (keepAwake) return awakeWindowSec;
    final until = awakeUntil;
    if (until == null) return awakeWindowSec;
    final diff = until.difference(DateTime.now()).inSeconds;
    return diff > 0 ? diff : 0;
  }

  IntercomState copyWith({
    bool? isAwake,
    DateTime? awakeUntil,
    bool? keepAwake,
    bool? liveCloudEnabled,
    bool? flashEnabled,
    bool? captureNowPending,
    bool? sleepNowPending,
    String? localIp,
    int? awakeWindowSec,
    DateTime? lastRingAt,
    String? lastSnapshotUrl,
  }) {
    return IntercomState(
      deviceId: deviceId,
      isAwake: isAwake ?? this.isAwake,
      awakeUntil: awakeUntil ?? this.awakeUntil,
      keepAwake: keepAwake ?? this.keepAwake,
      liveCloudEnabled: liveCloudEnabled ?? this.liveCloudEnabled,
      flashEnabled: flashEnabled ?? this.flashEnabled,
      captureNowPending: captureNowPending ?? this.captureNowPending,
      sleepNowPending: sleepNowPending ?? this.sleepNowPending,
      localIp: localIp ?? this.localIp,
      awakeWindowSec: awakeWindowSec ?? this.awakeWindowSec,
      lastRingAt: lastRingAt ?? this.lastRingAt,
      lastSnapshotUrl: lastSnapshotUrl ?? this.lastSnapshotUrl,
    );
  }
}

class IntercomEvent {
  const IntercomEvent({
    required this.id,
    required this.deviceId,
    required this.eventType,
    required this.createdAt,
    this.imageUrl,
  });

  factory IntercomEvent.fromJson(Map<String, dynamic> json) {
    return IntercomEvent(
      id: (json['id'] as num?)?.toInt() ?? 0,
      deviceId: (json['device_id'] as String? ?? '').trim().toUpperCase(),
      eventType: (json['event_type'] as String? ?? 'ring').trim(),
      imageUrl: (json['image_url'] as String?)?.trim(),
      createdAt: _parseDate(json['created_at']) ?? DateTime.now(),
    );
  }

  final int id;
  final String deviceId;
  final String eventType;
  final String? imageUrl;
  final DateTime createdAt;
}

const intercomWindowPresetsSec = [60, 120, 180, 300];

DateTime? _parseDate(Object? value) {
  if (value is! String || value.isEmpty) return null;
  return DateTime.tryParse(value)?.toLocal();
}
