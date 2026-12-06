import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/ble_provisioning_service.dart';
import 'data/device_repository.dart';
import 'data/mock_device_repository.dart';
import 'data/mock_weather_repository.dart';
import 'data/supabase_device_repository.dart';
import 'data/supabase_weather_repository.dart';
import 'data/weather_repository.dart';
import 'models/device_config.dart';
import 'models/notification_preferences.dart';
import 'services/background_sync_service.dart';
import 'services/plant_notification_service.dart';
import 'ui/app_theme.dart';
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
    this.bleService,
    this.initialDeviceId,
  });

  final WeatherRepository? repository;
  final DeviceRepository? deviceRepository;
  final BleProvisioningService? bleService;
  final String? initialDeviceId;

  @override
  State<WeatherStationApp> createState() => _WeatherStationAppState();
}

class _WeatherStationAppState extends State<WeatherStationApp> {
  SharedPreferences? _preferences;
  late final BleProvisioningService _bleService;
  late final MockDeviceRepository _mockDeviceRepository;
  bool _ready = false;
  bool _darkMode = false;
  bool _demoMode = false;
  NotificationPreferences _notificationPreferences =
      const NotificationPreferences();
  String? _deviceId;
  String? _deviceName;

  DeviceRepository get _deviceRepository =>
      widget.deviceRepository ??
      (_demoMode ? _mockDeviceRepository : const SupabaseDeviceRepository());

  WeatherRepository get _weatherRepository {
    if (_demoMode) return MockWeatherRepository();
    return widget.repository ?? const SupabaseWeatherRepository();
  }

  @override
  void initState() {
    super.initState();
    _bleService = widget.bleService ?? FlutterBlueProvisioningService();
    _mockDeviceRepository = MockDeviceRepository();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final preferences = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _preferences = preferences;
      _darkMode = preferences.getBool('dark_mode') ?? false;
      _demoMode = preferences.getBool('demo_mode') ?? false;
      _notificationPreferences = NotificationPreferences.fromStorage(
        preferences,
      );
      _deviceId = widget.initialDeviceId ?? preferences.getString('device_id');
      _deviceName = preferences.getString('device_name');
      _ready = true;
    });
  }

  Future<void> _connectDevice(DeviceConfig device) async {
    await _preferences?.setString('device_id', device.deviceId);
    await _preferences?.setString('device_name', device.name);
    if (mounted) {
      setState(() {
        _deviceId = device.deviceId;
        _deviceName = device.name;
      });
    }
  }

  Future<void> _removeDevice() async {
    await _preferences?.remove('device_id');
    await _preferences?.remove('device_name');
    if (mounted) {
      setState(() {
        _deviceId = null;
        _deviceName = null;
      });
    }
  }

  void _setDarkMode(bool value) {
    setState(() => _darkMode = value);
    _preferences?.setBool('dark_mode', value);
  }

  void _setDemoMode(bool value) {
    setState(() => _demoMode = value);
    _preferences?.setBool('demo_mode', value);
  }

  void _startDemoMode() => _setDemoMode(true);

  void _setNotificationPreferences(NotificationPreferences value) {
    setState(() => _notificationPreferences = value);
    final preferences = _preferences;
    if (preferences != null) value.save(preferences);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Plant',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: _darkMode ? ThemeMode.dark : ThemeMode.light,
      home: !_ready
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : _deviceId == null && !_demoMode
          ? OnboardingPage(
              repository: _deviceRepository,
              bleService: _bleService,
              onConnected: _connectDevice,
              onDemoMode: _startDemoMode,
            )
          : WeatherAppShell(
              repository: _weatherRepository,
              deviceRepository: _deviceRepository,
              deviceId: _demoMode ? 'SWGT-DEMO' : _deviceId!,
              deviceName: _demoMode ? 'Roślina' : (_deviceName ?? _deviceId!),
              darkMode: _darkMode,
              demoMode: _demoMode,
              notificationPreferences: _notificationPreferences,
              onThemeChanged: _setDarkMode,
              onDemoModeChanged: _setDemoMode,
              onNotificationPreferencesChanged: _setNotificationPreferences,
              onRemoveDevice: _removeDevice,
            ),
    );
  }
}
