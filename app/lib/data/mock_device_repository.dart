import '../models/device_config.dart';
import 'device_repository.dart';

class MockDeviceRepository implements DeviceRepository {
  DeviceConfig? _config;
  var _shareCodeVersion = 1;

  Future<void> _simulateDelay() =>
      Future<void>.delayed(const Duration(milliseconds: 250));

  DeviceConfig _device(String deviceId, {String? name}) {
    return _config ??= DeviceConfig(
      deviceId: deviceId,
      name: name?.trim().isNotEmpty == true ? name!.trim() : 'Roślina demo',
      deviceType: 'plant_station',
      sleepIntervalMin: 30,
      shareCode: 'DEMO-0001',
      autoWaterEnabled: false,
      moistureThreshold: 35,
      waterDurationSec: 5,
      waterNowPending: false,
      waterIntervalHours: 24,
      nextScheduledWaterAt: DateTime.now().add(const Duration(hours: 24)),
      lastWateredAt: DateTime.now().subtract(const Duration(days: 2)),
    );
  }

  @override
  Future<DeviceConfig> connectDevice({
    required String deviceId,
    required String name,
    String deviceType = 'plant_station',
  }) async {
    await _simulateDelay();
    _config = null;
    return _device(deviceId, name: name).copyWith(deviceType: deviceType);
  }

  @override
  Future<DeviceConfig> joinByShareCode(String shareCode) async {
    await _simulateDelay();
    return _device('SWGT-DEMO');
  }

  @override
  Future<DeviceConfig> regenerateShareCode(String deviceId) async {
    await _simulateDelay();
    final current = _device(deviceId);
    _shareCodeVersion++;
    _config = current.copyWith(
      shareCode: 'DEMO-${_shareCodeVersion.toString().padLeft(4, '0')}',
    );
    return _config!;
  }

  @override
  Future<DeviceConfig> getDevice(String deviceId) async {
    await _simulateDelay();
    return _device(deviceId);
  }

  @override
  Future<DeviceConfig> requestWatering(String deviceId) async {
    await _simulateDelay();
    final current = _device(deviceId);
    _config = current.copyWith(
      waterNowPending: false,
      lastWateredAt: DateTime.now(),
    );
    return _config!;
  }

  @override
  Future<DeviceConfig> updateDevice(DeviceConfig config) async {
    await _simulateDelay();
    _config = config;
    return config;
  }
}
