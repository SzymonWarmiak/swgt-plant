import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/ble_provisioning_service.dart';
import 'data/device_repository.dart';
import 'data/intercom_repository.dart';
import 'data/mock_device_repository.dart';
import 'data/mock_weather_repository.dart';
import 'data/supabase_device_repository.dart';
import 'data/supabase_weather_repository.dart';
import 'data/weather_repository.dart';
import 'models/device_config.dart';
import 'models/notification_preferences.dart';
import 'models/saved_device.dart';
import 'services/background_sync_service.dart';
import 'services/plant_notification_service.dart';
import 'ui/app_theme.dart';
import 'ui/pages/device_hub_page.dart';
import 'ui/pages/intercom_shell.dart';
import 'ui/pages/onboarding_page.dart';
import 'ui/weather_app_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await PlantNotificationService.init(requestPermission: true);
  await BackgroundSyncService.initialize();
  runApp(const WeatherStationApp());
}

class WeatherStationApp extends StatefulWidget {
  const WeatherStationApp({
    super.key,
    this.repository,
    this.deviceRepository,
    this.intercomRepository,
    this.bleService,
    this.initialDeviceId,
  });

  final WeatherRepository? repository;
  final DeviceRepository? deviceRepository;
  final IntercomRepository? intercomRepository;
  final BleProvisioningService? bleService;
  final String? initialDeviceId;

  @override
  State<WeatherStationApp> createState() => _WeatherStationAppState();
}

class _WeatherStationAppState extends State<WeatherStationApp> {
  SharedPreferences? _preferences;
  late final BleProvisioningService _bleService;
  late final MockDeviceRepository _mockDeviceRepository;
  late final MockIntercomRepository _mockIntercomRepository;
  bool _ready = false;
  bool _darkMode = false;
  bool _demoMode = false;
  bool _addingDevice = false;
  NotificationPreferences _notificationPreferences =
      const NotificationPreferences();
  List<SavedDevice> _devices = const [];
  SavedDevice? _activeDevice;

  DeviceRepository get _deviceRepository =>
      widget.deviceRepository ??
      (_demoMode ? _mockDeviceRepository : const SupabaseDeviceRepository());

  IntercomRepository get _intercomRepository =>
      widget.intercomRepository ??
      (_demoMode ? _mockIntercomRepository : const SupabaseIntercomRepository());

  WeatherRepository get _weatherRepository {
    if (_demoMode) return MockWeatherRepository();
    return widget.repository ?? const SupabaseWeatherRepository();
  }

  @override
  void initState() {
    super.initState();
    _bleService = widget.bleService ?? FlutterBlueProvisioningService();
    _mockDeviceRepository = MockDeviceRepository();
    _mockIntercomRepository = MockIntercomRepository();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final preferences = await SharedPreferences.getInstance();
    var devices = SavedDevice.loadFromPrefs(preferences);
    SavedDevice? activeDevice;

    final initialId = widget.initialDeviceId?.trim().toUpperCase();
    if (initialId != null && initialId.isNotEmpty) {
      final existing = devices.where((d) => d.deviceId == initialId).toList();
      if (existing.isNotEmpty) {
        activeDevice = existing.first;
      } else {
        final created = SavedDevice(
          deviceId: initialId,
          name: preferences.getString('device_name') ?? initialId,
        );
        devices = [...devices, created];
        activeDevice = created;
      }
    } else if (devices.isNotEmpty) {
      await SavedDevice.saveToPrefs(preferences, devices);
    }

    if (!mounted) return;
    setState(() {
      _preferences = preferences;
      _darkMode = preferences.getBool('dark_mode') ?? false;
      _demoMode = preferences.getBool('demo_mode') ?? false;
      _notificationPreferences = NotificationPreferences.fromStorage(
        preferences,
      );
      _devices = devices;
      _activeDevice = activeDevice;
      _ready = true;
    });
  }

  Future<void> _connectDevice(DeviceConfig device) async {
    final saved = SavedDevice(
      deviceId: device.deviceId.trim().toUpperCase(),
      name: device.name.trim(),
      deviceType: device.deviceType,
    );
    final updated = <SavedDevice>[
      for (final item in _devices)
        if (item.deviceId != saved.deviceId) item,
      saved,
    ];
    final prefs = _preferences;
    if (prefs != null) {
      await SavedDevice.saveToPrefs(prefs, updated, primary: saved);
    }
    if (mounted) {
      setState(() {
        _devices = updated;
        _activeDevice = saved;
        _addingDevice = false;
      });
    }
  }

  Future<void> _selectDevice(SavedDevice device) async {
    final prefs = _preferences;
    if (prefs != null) {
      await SavedDevice.saveToPrefs(prefs, _devices, primary: device);
    }
    if (mounted) {
      setState(() {
        _activeDevice = device;
        _addingDevice = false;
      });
    }
  }

  Future<void> _removeActiveDevice() async {
    final active = _activeDevice;
    if (active == null) {
      if (_demoMode) _setDemoMode(false);
      return;
    }
    final remaining = _devices
        .where((d) => d.deviceId != active.deviceId)
        .toList();
    final prefs = _preferences;
    if (prefs != null) {
      await SavedDevice.saveToPrefs(prefs, remaining);
    }
    if (mounted) {
      setState(() {
        _devices = remaining;
        _activeDevice = null;
        _addingDevice = false;
      });
    }
  }

  void _setDarkMode(bool value) {
    setState(() => _darkMode = value);
    _preferences?.setBool('dark_mode', value);
  }

  void _setDemoMode(bool value) {
    setState(() {
      _demoMode = value;
      if (value) _addingDevice = false;
    });
    _preferences?.setBool('demo_mode', value);
  }

  void _startDemoMode() => _setDemoMode(true);

  void _setNotificationPreferences(NotificationPreferences value) {
    setState(() => _notificationPreferences = value);
    final preferences = _preferences;
    if (preferences != null) value.save(preferences);
  }

  Widget _buildHome() {
    if (!_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_demoMode) {
      return WeatherAppShell(
        repository: _weatherRepository,
        deviceRepository: _deviceRepository,
        deviceId: 'SWGT-DEMO',
        deviceName: 'Roślina',
        darkMode: _darkMode,
        demoMode: true,
        notificationPreferences: _notificationPreferences,
        onThemeChanged: _setDarkMode,
        onDemoModeChanged: _setDemoMode,
        onNotificationPreferencesChanged: _setNotificationPreferences,
        onRemoveDevice: () async => _setDemoMode(false),
        onBackToHub: _devices.isNotEmpty
            ? () => _setDemoMode(false)
            : null,
      );
    }
    if (_devices.isEmpty || _addingDevice) {
      return OnboardingPage(
        repository: _deviceRepository,
        bleService: _bleService,
        existingDevices: _devices,
        onConnected: _connectDevice,
        onDemoMode: _startDemoMode,
        onBack: _devices.isNotEmpty
            ? () => setState(() => _addingDevice = false)
            : null,
      );
    }
    final active = _activeDevice;
    if (active != null) {
      if (active.deviceType == 'intercom_cam') {
        return IntercomShell(
          intercomRepository: _intercomRepository,
          deviceRepository: _deviceRepository,
          deviceId: active.deviceId,
          deviceName: active.displayName,
          darkMode: _darkMode,
          onThemeChanged: _setDarkMode,
          onRemoveDevice: _removeActiveDevice,
          onBackToHub: () => setState(() => _activeDevice = null),
        );
      }
      return WeatherAppShell(
        repository: _weatherRepository,
        deviceRepository: _deviceRepository,
        deviceId: active.deviceId,
        deviceName: active.displayName,
        darkMode: _darkMode,
        demoMode: false,
        notificationPreferences: _notificationPreferences,
        onThemeChanged: _setDarkMode,
        onDemoModeChanged: _setDemoMode,
        onNotificationPreferencesChanged: _setNotificationPreferences,
        onRemoveDevice: _removeActiveDevice,
        onBackToHub: () => setState(() => _activeDevice = null),
      );
    }
    return DeviceHubPage(
      devices: _devices,
      weatherRepository: _weatherRepository,
      deviceRepository: _deviceRepository,
      intercomRepository: _intercomRepository,
      darkMode: _darkMode,
      onThemeChanged: _setDarkMode,
      onSelectDevice: _selectDevice,
      onAddDevice: () => setState(() => _addingDevice = true),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SWGT Smart Home',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: _darkMode ? ThemeMode.dark : ThemeMode.light,
      home: _buildHome(),
    );
  }
}
