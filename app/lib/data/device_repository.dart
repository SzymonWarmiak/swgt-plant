import '../models/device_config.dart';

abstract interface class DeviceRepository {
  Future<DeviceConfig> connectDevice({
    required String deviceId,
    required String name,
    String deviceType = 'plant_station',
  });

  Future<DeviceConfig> joinByShareCode(String shareCode);

  Future<DeviceConfig> regenerateShareCode(String deviceId);

  Future<DeviceConfig> getDevice(String deviceId);

  Future<DeviceConfig> updateDevice(DeviceConfig config);

  Future<DeviceConfig> requestWatering(String deviceId);
}

class DeviceRepositoryException implements Exception {
  const DeviceRepositoryException(this.message);

  final String message;

  @override
  String toString() => message;
}
