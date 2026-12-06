import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:weather_station_app/data/ble_provisioning_service.dart';
import 'package:weather_station_app/data/device_repository.dart';
import 'package:weather_station_app/data/mock_device_repository.dart';
import 'package:weather_station_app/data/mock_weather_repository.dart';
import 'package:weather_station_app/data/weather_repository.dart';
import 'package:weather_station_app/main.dart';
import 'package:weather_station_app/models/device_config.dart';
import 'package:weather_station_app/models/notification_preferences.dart';
import 'package:weather_station_app/models/weather_reading.dart';
import 'package:weather_station_app/ui/weather_app_shell.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('stores notification categories independently', () async {
    final storage = await SharedPreferences.getInstance();
    final preferences = const NotificationPreferences().copyWith(
      watering: false,
      waterLevel: true,
      soilMoisture: false,
      temperature: true,
      airHumidity: false,
      offline: true,
    );

    await preferences.save(storage);
    final restored = NotificationPreferences.fromStorage(storage);

    expect(restored.watering, isFalse);
    expect(restored.waterLevel, isTrue);
    expect(restored.soilMoisture, isFalse);
    expect(restored.temperature, isTrue);
    expect(restored.airHumidity, isFalse);
    expect(restored.offline, isTrue);
  });

  testWidgets('shows dashboard and navigates to history', (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      WeatherStationApp(
        repository: _FakeWeatherRepository(),
        deviceRepository: _FakeDeviceRepository(),
        bleService: _FakeBleProvisioningService(),
        initialDeviceId: 'SWGT-01',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Dzień dobry!'), findsOneWidget);
    expect(find.text('Temperatura'), findsWidgets);
    expect(find.text('STACJA ONLINE'), findsOneWidget);

    await tester.tap(find.text('Ciśnienie'));
    await tester.pumpAndSettle();

    expect(find.text('Wilgotność powietrza'), findsOneWidget);
    expect(find.textContaining('Wilgotność gleby'), findsWidgets);
    expect(find.textContaining('Czas pomiaru'), findsOneWidget);
    expect(find.text('Ciśnienie [hPa]'), findsOneWidget);
    expect(find.textContaining('Zakres:'), findsOneWidget);
    expect(find.text('43%'), findsOneWidget);
    expect(find.text('1012 hPa'), findsWidgets);
    expect(find.byIcon(Icons.grass_rounded), findsWidgets);
    expect(find.byIcon(Icons.speed_rounded), findsWidgets);
  });

  testWidgets('demo mode shows sensors and simulates watering', (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: WeatherAppShell(
          repository: MockWeatherRepository(),
          deviceRepository: MockDeviceRepository(),
          deviceId: 'SWGT-DEMO',
          deviceName: 'Roślina demo',
          darkMode: false,
          demoMode: true,
          notificationPreferences: const NotificationPreferences(),
          onThemeChanged: (_) {},
          onDemoModeChanged: (_) {},
          onNotificationPreferencesChanged: (_) {},
          onRemoveDevice: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Czujnik gleby 1'), findsOneWidget);
    expect(find.text('Czujnik gleby 2'), findsOneWidget);
    expect(find.text('Poziom wody prawidłowy'), findsOneWidget);

    await tester.tap(find.text('Podlewanie'));
    await tester.pumpAndSettle();

    expect(find.text('Symulacja'), findsOneWidget);
    final waterButton = find.widgetWithText(FilledButton, 'Podlej');
    await tester.ensureVisible(waterButton);
    await tester.tap(waterButton);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(find.text('Zasymulowano pracę pompki.'), findsOneWidget);
    expect(find.textContaining('Ostatnio podlano:'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('refreshes readings automatically every thirty seconds', (
    tester,
  ) async {
    final repository = _FakeWeatherRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: WeatherAppShell(
          repository: repository,
          deviceRepository: _FakeDeviceRepository(),
          deviceId: 'SWGT-01',
          deviceName: 'Testowa roślina',
          darkMode: false,
          demoMode: false,
          notificationPreferences: const NotificationPreferences(),
          onThemeChanged: (_) {},
          onDemoModeChanged: (_) {},
          onNotificationPreferencesChanged: (_) {},
          onRemoveDevice: () async {},
        ),
      ),
    );
    await tester.pump();
    expect(repository.callCount, 1);

    await tester.pump(const Duration(seconds: 30));
    await tester.pump();
    expect(repository.callCount, 2);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('shows explicit empty state', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: WeatherAppShell(
          repository: _EmptyWeatherRepository(),
          deviceRepository: _FakeDeviceRepository(),
          deviceId: 'SWGT-01',
          deviceName: 'Testowa roślina',
          darkMode: false,
          demoMode: false,
          notificationPreferences: const NotificationPreferences(),
          onThemeChanged: (_) {},
          onDemoModeChanged: (_) {},
          onNotificationPreferencesChanged: (_) {},
          onRemoveDevice: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Brak pomiarów'), findsOneWidget);
  });

  testWidgets('discovers SWGT device over BLE and pairs Wi-Fi', (tester) async {
    final bleService = _FakeBleProvisioningService();
    final deviceRepo = _FakeDeviceRepository();

    await tester.pumpWidget(
      WeatherStationApp(
        repository: _FakeWeatherRepository(),
        deviceRepository: deviceRepo,
        bleService: bleService,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Dodaj urządzenie'), findsOneWidget);
    await tester.tap(find.text('Skanuj urządzenia SWGT'));
    await tester.pump();

    bleService.emitDevices([
      const DiscoveredSwgtDevice(
        remoteId: 'AA:BB:CC:DD:AA:44',
        name: 'SWGT-AA44',
        rssi: -52,
      ),
    ]);
    await tester.pump();

    expect(find.text('SWGT-AA44'), findsOneWidget);
    await tester.ensureVisible(find.text('SWGT-AA44'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SWGT-AA44'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nazwa sieci Wi-Fi (2.4 GHz)'),
      'DomoweWiFi',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Hasło Wi-Fi'),
      'tajne123',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nazwa rośliny lub doniczki'),
      'Monstera',
    );

    final submitButton = find.text('Połącz i skonfiguruj');
    await tester.ensureVisible(submitButton);
    await tester.pumpAndSettle();
    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(bleService.lastSsid, 'DomoweWiFi');
    expect(bleService.lastPassword, 'tajne123');
    expect(find.text('Dzień dobry!'), findsOneWidget);
  });

  testWidgets('joins existing device using secret share code', (tester) async {
    final deviceRepo = _FakeDeviceRepository();

    await tester.pumpWidget(
      WeatherStationApp(
        repository: _FakeWeatherRepository(),
        deviceRepository: deviceRepo,
        bleService: _FakeBleProvisioningService(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Kod dostępu'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Tajny kod dostępu'),
      'k7m49px2',
    );
    final joinButton = find.text('Połącz za pomocą kodu');
    await tester.ensureVisible(joinButton);
    await tester.pumpAndSettle();
    await tester.tap(joinButton);
    await tester.pumpAndSettle();

    expect(find.text('Dzień dobry!'), findsOneWidget);
  });

  testWidgets('shows and regenerates secret share code in settings', (
    tester,
  ) async {
    final deviceRepo = _FakeDeviceRepository();

    await tester.pumpWidget(
      WeatherStationApp(
        repository: _FakeWeatherRepository(),
        deviceRepository: deviceRepo,
        bleService: _FakeBleProvisioningService(),
        initialDeviceId: 'SWGT-AA44',
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ustawienia'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Udostępnij urządzenie'));
    await tester.pumpAndSettle();

    expect(find.text('K7M4-9PX2'), findsOneWidget);

    await tester.tap(find.text('Wygeneruj nowy kod'));
    await tester.pumpAndSettle();

    expect(find.text('N3W9-8QK4'), findsOneWidget);
  });
}

class _FakeBleProvisioningService implements BleProvisioningService {
  final _controller = StreamController<List<DiscoveredSwgtDevice>>.broadcast();
  String? lastSsid;
  String? lastPassword;

  void emitDevices(List<DiscoveredSwgtDevice> devices) {
    _controller.add(devices);
  }

  @override
  bool get isSupported => true;

  @override
  Stream<List<DiscoveredSwgtDevice>> get discoveredDevices =>
      _controller.stream;

  @override
  Future<void> startScan() async {}

  @override
  Future<void> stopScan() async {}

  @override
  Future<String> provisionDevice({
    required DiscoveredSwgtDevice device,
    required String ssid,
    required String password,
    ValueChanged<String>? onStatus,
  }) async {
    lastSsid = ssid;
    lastPassword = password;
    onStatus?.call('Urządzenie łączy się z siecią Wi-Fi…');
    return device.name;
  }
}

class _FakeWeatherRepository implements WeatherRepository {
  int callCount = 0;

  @override
  Future<List<WeatherReading>> getRecentReadings({String? deviceId}) async {
    callCount++;
    final now = DateTime.now();
    return [
      WeatherReading(
        recordedAt: now.subtract(const Duration(minutes: 30)),
        temperature: 21,
        pressure: 1011,
        humidity: 52,
        deviceId: deviceId,
      ),
      WeatherReading(
        recordedAt: now,
        temperature: 21.5,
        pressure: 1012,
        humidity: 55,
        soilMoisture1: 43,
        waterLevelOk: true,
        deviceId: deviceId,
      ),
    ];
  }
}

class _EmptyWeatherRepository implements WeatherRepository {
  @override
  Future<List<WeatherReading>> getRecentReadings({String? deviceId}) async =>
      [];
}

class _FakeDeviceRepository implements DeviceRepository {
  DeviceConfig config = const DeviceConfig(
    deviceId: 'SWGT-AA44',
    name: 'Testowa roślina',
    shareCode: 'K7M4-9PX2',
    autoWaterEnabled: false,
    moistureThreshold: 35,
    waterDurationSec: 5,
    waterNowPending: false,
  );

  @override
  Future<DeviceConfig> connectDevice({
    required String deviceId,
    required String name,
  }) async {
    config = DeviceConfig(
      deviceId: deviceId,
      name: name,
      shareCode: config.shareCode ?? 'K7M4-9PX2',
      autoWaterEnabled: false,
      moistureThreshold: 35,
      waterDurationSec: 5,
      waterNowPending: false,
    );
    return config;
  }

  @override
  Future<DeviceConfig> joinByShareCode(String shareCode) async {
    final normalized = shareCode.trim().toUpperCase().replaceAll(
      RegExp(r'[^A-Z0-9]'),
      '',
    );
    final formatted = normalized.length == 8
        ? '${normalized.substring(0, 4)}-${normalized.substring(4)}'
        : normalized;
    if (formatted != config.shareCode) {
      throw const DeviceRepositoryException('Nieprawidłowy kod dostępu.');
    }
    return config;
  }

  @override
  Future<DeviceConfig> regenerateShareCode(String deviceId) async {
    config = DeviceConfig(
      deviceId: config.deviceId,
      name: config.name,
      shareCode: 'N3W9-8QK4',
      autoWaterEnabled: config.autoWaterEnabled,
      moistureThreshold: config.moistureThreshold,
      waterDurationSec: config.waterDurationSec,
      waterNowPending: config.waterNowPending,
    );
    return config;
  }

  @override
  Future<DeviceConfig> getDevice(String deviceId) async => config;

  @override
  Future<DeviceConfig> requestWatering(String deviceId) async {
    config = DeviceConfig(
      deviceId: config.deviceId,
      name: config.name,
      shareCode: config.shareCode,
      autoWaterEnabled: config.autoWaterEnabled,
      moistureThreshold: config.moistureThreshold,
      waterDurationSec: config.waterDurationSec,
      waterNowPending: true,
    );
    return config;
  }

  @override
  Future<DeviceConfig> updateDevice(DeviceConfig config) async {
    this.config = config;
    return config;
  }
}
