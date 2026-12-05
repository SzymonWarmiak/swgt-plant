import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/device_repository.dart';
import '../data/weather_repository.dart';
import '../models/device_config.dart';
import '../models/notification_preferences.dart';
import '../models/weather_reading.dart';
import '../services/plant_notification_service.dart';
import '../services/plant_widget_service.dart';
import 'app_theme.dart';
import 'pages/dashboard_page.dart';
import 'pages/history_page.dart';
import 'pages/settings_page.dart';
import 'pages/watering_page.dart';

class WeatherAppShell extends StatefulWidget {
  const WeatherAppShell({
    super.key,
    required this.repository,
    required this.deviceRepository,
    required this.deviceId,
    required this.deviceName,
    required this.darkMode,
    required this.demoMode,
    required this.notificationPreferences,
    required this.onThemeChanged,
    required this.onDemoModeChanged,
    required this.onNotificationPreferencesChanged,
    required this.onRemoveDevice,
  });

  final WeatherRepository repository;
  final DeviceRepository deviceRepository;
  final String deviceId;
  final String deviceName;
  final bool darkMode;
  final bool demoMode;
  final NotificationPreferences notificationPreferences;
  final ValueChanged<bool> onThemeChanged;
  final ValueChanged<bool> onDemoModeChanged;
  final ValueChanged<NotificationPreferences> onNotificationPreferencesChanged;
  final Future<void> Function() onRemoveDevice;

  @override
  State<WeatherAppShell> createState() => _WeatherAppShellState();
}

class _WeatherAppShellState extends State<WeatherAppShell>
    with WidgetsBindingObserver {
  static const _refreshInterval = Duration(seconds: 30);

  int _selectedIndex = 0;
  HistoryMetric _historyMetric = HistoryMetric.temperature;
  List<WeatherReading>? _readings;
  String? _error;
  Timer? _refreshTimer;
  bool _refreshInProgress = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadReadings();
    _startTimer();
  }

  @override
  void didUpdateWidget(covariant WeatherAppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository.runtimeType != widget.repository.runtimeType ||
        oldWidget.deviceId != widget.deviceId) {
      _readings = null;
      _error = null;
      _loadReadings();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadReadings();
      _startTimer();
    } else {
      _refreshTimer?.cancel();
      _refreshTimer = null;
    }
  }

  void _startTimer() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(_refreshInterval, (_) => _loadReadings());
  }

  void _openHistory(HistoryMetric metric) {
    setState(() {
      _historyMetric = metric;
      _selectedIndex = 1;
    });
  }

  Future<void> _loadReadings() async {
    if (_refreshInProgress) return;
    _refreshInProgress = true;
    try {
      final readings = await widget.repository.getRecentReadings(
        deviceId: widget.demoMode ? null : widget.deviceId,
      );
      if (mounted) {
        setState(() {
          _readings = readings;
          _error = null;
        });
      }
      final latest = readings.isNotEmpty ? readings.last : null;
      if (PlantWidgetService.isSupported) {
        unawaited(
          PlantWidgetService.updateFromReading(
            deviceName: widget.deviceName,
            deviceId: widget.deviceId,
            reading: latest,
          ),
        );
      }
      if (!widget.demoMode &&
          latest != null &&
          PlantNotificationService.isSupported) {
        unawaited(_evaluateAlerts(latest));
      }
    } on WeatherRepositoryException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      _refreshInProgress = false;
    }
  }

  Future<void> _evaluateAlerts(WeatherReading latest) async {
    final prefs = await SharedPreferences.getInstance();
    DeviceConfig? config;
    try {
      config = await widget.deviceRepository.getDevice(widget.deviceId);
    } on DeviceRepositoryException {
      config = null;
    }
    await PlantNotificationService.evaluateAndNotify(
      prefs: prefs,
      deviceName: widget.deviceName,
      deviceId: widget.deviceId,
      latest: latest,
      config: config,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = _buildContent();
    return Scaffold(
      body: SafeArea(bottom: false, child: content),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (value) =>
            setState(() => _selectedIndex = value),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.grid_view_rounded),
            label: 'Pulpit',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_rounded),
            label: 'Historia',
          ),
          NavigationDestination(
            icon: Icon(Icons.water_drop_rounded),
            label: 'Podlewanie',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_rounded),
            label: 'Ustawienia',
          ),
        ],
      ),
    );
  }

  Widget _buildContent() {
    if (_error != null && _selectedIndex < 2) {
      return _MessageState(
        icon: Icons.cloud_off_rounded,
        title: 'Nie udało się pobrać danych',
        message: _error!,
        actionLabel: 'Spróbuj ponownie',
        onAction: _loadReadings,
      );
    }
    if (_readings == null && _selectedIndex < 2) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.green),
      );
    }

    final readings = _readings ?? const <WeatherReading>[];
    return IndexedStack(
      index: _selectedIndex,
      children: [
        readings.isEmpty
            ? _MessageState(
                icon: Icons.query_stats_rounded,
                title: 'Brak pomiarów',
                message: 'Urządzenie nie wysłało jeszcze danych. Wciśnij przycisk na obudowie lub poczekaj na kolejny cykl.',
                actionLabel: 'Odśwież',
                onAction: _loadReadings,
              )
            : DashboardPage(
                readings: readings,
                deviceName: widget.deviceName,
                deviceId: widget.deviceId,
                onRefresh: _loadReadings,
                darkMode: widget.darkMode,
                onThemeChanged: widget.onThemeChanged,
                onOpenHistory: _openHistory,
              ),
        HistoryPage(readings: readings, selectedMetric: _historyMetric),
        WateringPage(
          repository: widget.deviceRepository,
          deviceId: widget.deviceId,
          deviceName: widget.deviceName,
          demoMode: widget.demoMode,
          notificationsEnabled: widget.notificationPreferences.watering,
        ),
        SettingsPage(
          deviceRepository: widget.deviceRepository,
          deviceId: widget.deviceId,
          deviceName: widget.deviceName,
          darkMode: widget.darkMode,
          demoMode: widget.demoMode,
          notificationPreferences: widget.notificationPreferences,
          onThemeChanged: widget.onThemeChanged,
          onDemoModeChanged: widget.onDemoModeChanged,
          onNotificationPreferencesChanged:
              widget.onNotificationPreferencesChanged,
          onRemoveDevice: widget.onRemoveDevice,
        ),
      ],
    );
  }
}

class _MessageState extends StatelessWidget {
  const _MessageState({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final Future<void> Function() onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 58, color: AppColors.green),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(message, textAlign: TextAlign.center),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onAction,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}
