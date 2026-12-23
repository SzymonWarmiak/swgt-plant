import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

class BleProvisioningUuids {
  static const service = '9a500001-7377-6774-0000-000000000001';
  static const deviceInfo = '9a500002-7377-6774-0000-000000000001';
  static const wifiConfig = '9a500003-7377-6774-0000-000000000001';
  static const status = '9a500004-7377-6774-0000-000000000001';
  static const wifiScan = '9a500005-7377-6774-0000-000000000001';
}

class DiscoveredWifiNetwork {
  const DiscoveredWifiNetwork({required this.ssid, required this.rssi});

  final String ssid;
  final int rssi;
}

class DiscoveredSwgtDevice {
  const DiscoveredSwgtDevice({
    required this.remoteId,
    required this.name,
    required this.rssi,
  });

  final String remoteId;
  final String name;
  final int rssi;
}

class BleProvisioningException implements Exception {
  const BleProvisioningException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract interface class BleProvisioningService {
  bool get isSupported;

  Stream<List<DiscoveredSwgtDevice>> get discoveredDevices;

  Future<void> startScan();

  Future<void> stopScan();

  String? get lastProvisionedDeviceType;

  Future<List<DiscoveredWifiNetwork>> scanWifiOnDevice(
    DiscoveredSwgtDevice device, {
    bool forceRescan = false,
  });

  Future<String> provisionDevice({
    required DiscoveredSwgtDevice device,
    required String ssid,
    required String password,
    ValueChanged<String>? onStatus,
  });
}

class FlutterBlueProvisioningService implements BleProvisioningService {
  FlutterBlueProvisioningService();

  final Map<String, BluetoothDevice> _devicesById = {};
  final _serviceGuid = Guid(BleProvisioningUuids.service);
  final _infoGuid = Guid(BleProvisioningUuids.deviceInfo);
  final _wifiGuid = Guid(BleProvisioningUuids.wifiConfig);
  final _statusGuid = Guid(BleProvisioningUuids.status);
  final _wifiScanGuid = Guid(BleProvisioningUuids.wifiScan);
  String? _lastProvisionedDeviceType;

  @override
  String? get lastProvisionedDeviceType => _lastProvisionedDeviceType;

  @override
  bool get isSupported =>
      kIsWeb || defaultTargetPlatform == TargetPlatform.android;

  @override
  Stream<List<DiscoveredSwgtDevice>> get discoveredDevices {
    if (!isSupported) {
      return const Stream<List<DiscoveredSwgtDevice>>.empty();
    }
    return FlutterBluePlus.scanResults.map((results) {
      final found = <String, DiscoveredSwgtDevice>{};
      for (final result in results) {
        final advName = result.advertisementData.advName.trim();
        final platformName = result.device.platformName.trim();
        final name = advName.isNotEmpty ? advName : platformName;
        final matchesService = result.advertisementData.serviceUuids.contains(
          _serviceGuid,
        );
        final matchesPrefix = name.toUpperCase().startsWith('SWGT-');
        if (!matchesService && !matchesPrefix) continue;

        final remoteId = result.device.remoteId.str;
        _devicesById[remoteId] = result.device;
        found[remoteId] = DiscoveredSwgtDevice(
          remoteId: remoteId,
          name: name.isNotEmpty ? name : 'SWGT ($remoteId)',
          rssi: result.rssi,
        );
      }
      final list = found.values.toList()
        ..sort((a, b) => b.rssi.compareTo(a.rssi));
      return list;
    });
  }

  Future<void> _ensureReady() async {
    if (!isSupported) {
      throw const BleProvisioningException(
        'Skanowanie Bluetooth jest dostępne na Androidzie oraz w Chrome.',
      );
    }

    if (kIsWeb) {
      final supported = await FlutterBluePlus.isSupported;
      if (!supported) {
        throw const BleProvisioningException(
          'Ta przeglądarka nie obsługuje Web Bluetooth. Użyj Chrome lub Edge.',
        );
      }
      return;
    }

    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();

    final scanGranted = statuses[Permission.bluetoothScan]?.isGranted ?? false;
    final connectGranted =
        statuses[Permission.bluetoothConnect]?.isGranted ?? false;
    final locationGranted =
        statuses[Permission.locationWhenInUse]?.isGranted ?? false;

    if (!scanGranted && !locationGranted) {
      throw const BleProvisioningException(
        'Brak uprawnień Bluetooth. Nadaj aplikacji dostęp do pobliskich urządzeń.',
      );
    }
    if (!connectGranted && !locationGranted) {
      throw const BleProvisioningException(
        'Brak uprawnień do łączenia z urządzeniami Bluetooth.',
      );
    }

    final supported = await FlutterBluePlus.isSupported;
    if (!supported) {
      throw const BleProvisioningException(
        'To urządzenie nie obsługuje Bluetooth Low Energy.',
      );
    }

    var adapterState = await FlutterBluePlus.adapterState.first;
    if (adapterState != BluetoothAdapterState.on) {
      try {
        await FlutterBluePlus.turnOn();
        adapterState = await FlutterBluePlus.adapterState
            .where((state) => state == BluetoothAdapterState.on)
            .first
            .timeout(const Duration(seconds: 6));
      } on Object {
        throw const BleProvisioningException(
          'Włącz Bluetooth w telefonie i spróbuj ponownie.',
        );
      }
    }
  }

  @override
  Future<void> startScan() async {
    await _ensureReady();
    _devicesById.clear();
    if (FlutterBluePlus.isScanningNow) {
      await FlutterBluePlus.stopScan();
    }
    if (kIsWeb) {
      await FlutterBluePlus.startScan(
        withServices: [_serviceGuid],
        timeout: const Duration(seconds: 15),
      );
    } else {
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 15));
    }
  }

  @override
  Future<void> stopScan() async {
    if (!isSupported) return;
    if (FlutterBluePlus.isScanningNow) {
      await FlutterBluePlus.stopScan();
    }
  }

  Future<void> _clearStaleBond(BluetoothDevice bleDevice) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final state = await bleDevice.bondState.first.timeout(
        const Duration(seconds: 2),
      );
      if (state == BluetoothBondState.bonded ||
          state == BluetoothBondState.bonding) {
        await bleDevice.removeBond(timeout: 5);
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
    } on Object {
      return;
    }
  }

  String _disconnectDetail(BluetoothDevice bleDevice) {
    final reason = bleDevice.disconnectReason;
    if (reason == null || (reason.code == null && reason.description == null)) {
      return '';
    }
    return ' [HCI ${reason.code}: ${reason.description}]';
  }

  Future<List<BluetoothService>> _connectAndDiscover(
    BluetoothDevice bleDevice,
  ) async {
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        await bleDevice.connect(
          license: License.nonprofit,
          mtu: null,
          timeout: const Duration(seconds: 15),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (bleDevice.isDisconnected) {
          throw BleProvisioningException(
            'Urządzenie rozłączyło się po połączeniu${_disconnectDetail(bleDevice)}.',
          );
        }
        return await bleDevice.discoverServices(
          subscribeToServicesChanged: false,
        );
      } on Object catch (error) {
        lastError = error;
        await bleDevice.disconnect().catchError((_) {});
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
    }
    throw lastError ??
        const BleProvisioningException('Nie udało się połączyć z BLE.');
  }

  @override
  Future<List<DiscoveredWifiNetwork>> scanWifiOnDevice(
    DiscoveredSwgtDevice device, {
    bool forceRescan = false,
  }) async {
    await _ensureReady();
    await stopScan();
    await Future<void>.delayed(const Duration(milliseconds: 250));

    final bleDevice =
        _devicesById[device.remoteId] ??
        BluetoothDevice.fromId(device.remoteId);

    try {
      await _clearStaleBond(bleDevice);
      final services = await _connectAndDiscover(bleDevice);
      BluetoothService? targetService;
      for (final service in services) {
        if (service.uuid == _serviceGuid) {
          targetService = service;
          break;
        }
      }
      if (targetService == null) return const [];

      BluetoothCharacteristic? wifiScanChar;
      for (final characteristic in targetService.characteristics) {
        if (characteristic.uuid == _wifiScanGuid) {
          wifiScanChar = characteristic;
          break;
        }
      }
      if (wifiScanChar == null) return const [];

      if (forceRescan) {
        try {
          await wifiScanChar.write(
            utf8.encode('SCAN'),
            withoutResponse: false,
          );
          await Future<void>.delayed(const Duration(milliseconds: 2800));
        } on Object {
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
      }

      final bytes = await wifiScanChar.read();
      final text = utf8.decode(bytes, allowMalformed: true).trim();
      if (text.isEmpty) return const [];

      final decoded = jsonDecode(text);
      if (decoded is! List) return const [];

      final networks = <DiscoveredWifiNetwork>[];
      final seen = <String>{};
      for (final entry in decoded) {
        if (entry is Map) {
          final ssid = (entry['s'] ?? entry['ssid'] ?? '').toString().trim();
          final rssi = (entry['r'] ?? entry['rssi']);
          if (ssid.isNotEmpty && seen.add(ssid)) {
            networks.add(
              DiscoveredWifiNetwork(
                ssid: ssid,
                rssi: rssi is num ? rssi.toInt() : -70,
              ),
            );
          }
        }
      }
      networks.sort((a, b) => b.rssi.compareTo(a.rssi));
      return networks;
    } on Object {
      return const [];
    } finally {
      await bleDevice.disconnect().catchError((_) {});
    }
  }

  @override
  Future<String> provisionDevice({
    required DiscoveredSwgtDevice device,
    required String ssid,
    required String password,
    ValueChanged<String>? onStatus,
  }) async {
    await _ensureReady();
    await stopScan();
    await Future<void>.delayed(const Duration(milliseconds: 350));

    final bleDevice =
        _devicesById[device.remoteId] ??
        BluetoothDevice.fromId(device.remoteId);

    Timer? pollTimer;
    var step = 'połączenie i odkrywanie usług';

    try {
      onStatus?.call('Łączenie z ${device.name} przez Bluetooth…');
      await _clearStaleBond(bleDevice);
      final services = await _connectAndDiscover(bleDevice);
      BluetoothService? targetService;
      for (final service in services) {
        if (service.uuid == _serviceGuid) {
          targetService = service;
          break;
        }
      }
      if (targetService == null) {
        throw const BleProvisioningException(
          'Urządzenie nie obsługuje protokołu konfiguracji SWGT.',
        );
      }

      BluetoothCharacteristic? infoChar;
      BluetoothCharacteristic? wifiChar;
      BluetoothCharacteristic? statusChar;

      for (final characteristic in targetService.characteristics) {
        if (characteristic.uuid == _infoGuid) {
          infoChar = characteristic;
        } else if (characteristic.uuid == _wifiGuid) {
          wifiChar = characteristic;
        } else if (characteristic.uuid == _statusGuid) {
          statusChar = characteristic;
        }
      }

      if (wifiChar == null || statusChar == null) {
        throw const BleProvisioningException(
          'Brak wymaganych charakterystyk BLE na urządzeniu.',
        );
      }

      _lastProvisionedDeviceType = 'plant_station';
      var resolvedDeviceId = device.name.trim().toUpperCase();
      if (infoChar != null) {
        step = 'odczyt ID';
        try {
          final rawInfo = await infoChar.read();
          final decoded = jsonDecode(utf8.decode(rawInfo));
          if (decoded is Map<String, dynamic>) {
            if (decoded['device_id'] is String &&
                (decoded['device_id'] as String).trim().isNotEmpty) {
              resolvedDeviceId = (decoded['device_id'] as String)
                  .trim()
                  .toUpperCase();
            }
            if (decoded['type'] is String &&
                (decoded['type'] as String).trim().isNotEmpty) {
              _lastProvisionedDeviceType = (decoded['type'] as String).trim();
            }
          }
        } on Object {
          resolvedDeviceId = device.name.trim().toUpperCase();
        }
      }

      final resultCompleter = Completer<String>();
      void handleStatusText(String statusText) {
        if (statusText == 'CONNECTING') {
          onStatus?.call('Urządzenie łączy się z siecią Wi-Fi…');
        } else if (statusText == 'OK') {
          if (!resultCompleter.isCompleted) {
            resultCompleter.complete(resolvedDeviceId);
          }
        } else if (statusText == 'WIFI_FAILED') {
          if (!resultCompleter.isCompleted) {
            resultCompleter.completeError(
              const BleProvisioningException(
                'Płytka nie mogła połączyć się z Wi-Fi. Sprawdź nazwę sieci (2.4 GHz) i hasło.',
              ),
            );
          }
        } else if (statusText == 'MAX_ATTEMPTS') {
          if (!resultCompleter.isCompleted) {
            resultCompleter.completeError(
              const BleProvisioningException(
                'Przekroczono limit 5 nieudanych prób. Urządzenie przeszło w uśpienie - wybudź je przyciskiem.',
              ),
            );
          }
        } else if (statusText == 'INVALID_DATA') {
          if (!resultCompleter.isCompleted) {
            resultCompleter.completeError(
              const BleProvisioningException(
                'Nieprawidłowe dane Wi-Fi przesłane do płytki.',
              ),
            );
          }
        }
      }

      step = 'wysyłanie Wi-Fi';
      onStatus?.call('Wysyłanie danych Wi-Fi do $resolvedDeviceId…');
      final payload = jsonEncode({'ssid': ssid.trim(), 'pass': password});
      final payloadBytes = utf8.encode(payload);
      if (kIsWeb) {
        await wifiChar.write(payloadBytes, withoutResponse: false);
      } else {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        const chunkSize = 18;
        for (
          var offset = 0;
          offset < payloadBytes.length;
          offset += chunkSize
        ) {
          final end = (offset + chunkSize > payloadBytes.length)
              ? payloadBytes.length
              : offset + chunkSize;
          await wifiChar.write(
            payloadBytes.sublist(offset, end),
            withoutResponse: false,
            allowLongWrite: false,
          );
          if (end < payloadBytes.length) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        }
      }

      step = 'oczekiwanie na Wi-Fi';
      final activeStatusChar = statusChar;
      pollTimer = Timer.periodic(const Duration(milliseconds: 600), (_) async {
        if (resultCompleter.isCompleted) return;
        try {
          final bytes = await activeStatusChar.read();
          handleStatusText(utf8.decode(bytes, allowMalformed: true).trim());
        } on Object {
          if (!resultCompleter.isCompleted && bleDevice.isDisconnected) {
            resultCompleter.completeError(
              const BleProvisioningException(
                'Połączenie Bluetooth zostało przerwane przed potwierdzeniem.',
              ),
            );
          }
        }
      });

      return await resultCompleter.future.timeout(
        const Duration(seconds: 25),
        onTimeout: () => throw const BleProvisioningException(
          'Przekroczono czas oczekiwania na połączenie płytki z Wi-Fi.',
        ),
      );
    } on BleProvisioningException {
      rethrow;
    } on Object catch (error) {
      throw BleProvisioningException(
        'Błąd Bluetooth ($step): $error${_disconnectDetail(bleDevice)}',
      );
    } finally {
      pollTimer?.cancel();
      await bleDevice.disconnect().catchError((_) {});
    }
  }
}
