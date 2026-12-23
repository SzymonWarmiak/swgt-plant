import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/device_repository.dart';
import '../../data/intercom_repository.dart';
import '../../data/weather_repository.dart';
import '../../models/device_config.dart';
import '../../models/intercom_state.dart';
import '../../models/saved_device.dart';
import '../../models/weather_reading.dart';
import '../app_theme.dart';

class DeviceHubPage extends StatefulWidget {
  const DeviceHubPage({
    super.key,
    required this.devices,
    required this.weatherRepository,
    required this.deviceRepository,
    required this.intercomRepository,
    required this.darkMode,
    required this.onThemeChanged,
    required this.onSelectDevice,
    required this.onAddDevice,
  });

  final List<SavedDevice> devices;
  final WeatherRepository weatherRepository;
  final DeviceRepository deviceRepository;
  final IntercomRepository intercomRepository;
  final bool darkMode;
  final ValueChanged<bool> onThemeChanged;
  final ValueChanged<SavedDevice> onSelectDevice;
  final VoidCallback onAddDevice;

  @override
  State<DeviceHubPage> createState() => _DeviceHubPageState();
}

class _DeviceHubPageState extends State<DeviceHubPage> {
  final Map<String, _DeviceSummary> _summaries = {};
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _refreshAll();
  }

  @override
  void didUpdateWidget(covariant DeviceHubPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldIds = oldWidget.devices.map((e) => e.deviceId).join(',');
    final newIds = widget.devices.map((e) => e.deviceId).join(',');
    if (oldIds != newIds) {
      _refreshAll();
    }
  }

  Future<void> _refreshAll() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      await Future.wait(widget.devices.map(_loadSummary));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadSummary(SavedDevice device) async {
    if (device.deviceType == 'intercom_cam') {
      IntercomState? intercomState;
      try {
        intercomState = await widget.intercomRepository.getState(
          device.deviceId,
        );
      } on Object {
        intercomState = null;
      }
      if (mounted) {
        setState(() {
          _summaries[device.deviceId] = _DeviceSummary(
            intercomState: intercomState,
            loaded: true,
          );
        });
      }
      return;
    }

    WeatherReading? latest;
    DeviceConfig? config;
    try {
      final readings = await widget.weatherRepository.getRecentReadings(
        deviceId: device.deviceId,
      );
      if (readings.isNotEmpty) {
        latest = readings.last;
      }
    } on Object {
      latest = null;
    }

    try {
      config = await widget.deviceRepository.getDevice(device.deviceId);
    } on Object {
      config = null;
    }

    if (mounted) {
      setState(() {
        _summaries[device.deviceId] = _DeviceSummary(
          latest: latest,
          config: config,
          loaded: true,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.green,
          onRefresh: _refreshAll,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
                sliver: SliverList.list(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Dzień dobry!',
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineLarge,
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Twoje urządzenia z rodziny SWGT.',
                              ),
                            ],
                          ),
                        ),
                        IconButton.filledTonal(
                          onPressed: () =>
                              widget.onThemeChanged(!widget.darkMode),
                          tooltip: widget.darkMode
                              ? 'Włącz jasny motyw'
                              : 'Włącz ciemny motyw',
                          icon: Icon(
                            widget.darkMode
                                ? Icons.light_mode_rounded
                                : Icons.dark_mode_rounded,
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          onPressed: _refreshAll,
                          tooltip: 'Odśwież urządzenia',
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final columns = constraints.maxWidth >= 700 ? 3 : 2;
                        final itemCount = widget.devices.length + 1;
                        return GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: itemCount,
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: columns,
                                crossAxisSpacing: 14,
                                mainAxisSpacing: 14,
                                childAspectRatio: 0.92,
                              ),
                          itemBuilder: (context, index) {
                            if (index == widget.devices.length) {
                              return _AddDeviceTile(onTap: widget.onAddDevice);
                            }
                            final device = widget.devices[index];
                            return _DeviceTile(
                              device: device,
                              summary: _summaries[device.deviceId],
                              onTap: () => widget.onSelectDevice(device),
                            );
                          },
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeviceSummary {
  const _DeviceSummary({
    this.latest,
    this.config,
    this.intercomState,
    required this.loaded,
  });

  final WeatherReading? latest;
  final DeviceConfig? config;
  final IntercomState? intercomState;
  final bool loaded;
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({
    required this.device,
    required this.summary,
    required this.onTap,
  });

  final SavedDevice device;
  final _DeviceSummary? summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isIntercom = device.deviceType == 'intercom_cam';
    final accent = isIntercom ? AppColors.blue : AppColors.green;

    final latest = summary?.latest;
    final sleepMin = summary?.config?.sleepIntervalMin ?? 30;
    final online = isIntercom
        ? (summary?.intercomState?.isEffectivelyAwake ?? false)
        : (latest != null &&
              DateTime.now().difference(latest.recordedAt) <=
                  onlineWindowDuration(sleepMin));

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      isIntercom
                          ? Icons.videocam_rounded
                          : Icons.eco_rounded,
                      color: accent,
                      size: 20,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: summary?.loaded != true
                          ? AppColors.muted
                          : (online
                                ? const Color(0xFF4CD98B)
                                : Colors.orangeAccent),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                device.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                device.deviceId,
                style: const TextStyle(fontSize: 11, color: AppColors.muted),
              ),
              const Spacer(),
              if (summary?.loaded != true)
                const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.green,
                  ),
                )
              else if (isIntercom)
                _buildIntercomFooter(summary?.intercomState)
              else
                _buildPlantFooter(context, latest),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildIntercomFooter(IntercomState? st) {
    final awake = st?.isEffectivelyAwake ?? false;
    final lastRing = st?.lastRingAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          awake ? 'Podgląd aktywny' : 'Czuwanie',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: awake ? AppColors.blue : AppColors.muted,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          lastRing != null
              ? 'Dzwonek: ${lastRing.hour.toString().padLeft(2, '0')}:${lastRing.minute.toString().padLeft(2, '0')}'
              : 'Brak dzwonków',
          style: const TextStyle(fontSize: 12, color: AppColors.muted),
        ),
      ],
    );
  }

  Widget _buildPlantFooter(BuildContext context, WeatherReading? latest) {
    if (latest == null) {
      return const Text(
        'Brak pomiarów',
        style: TextStyle(fontSize: 12, color: AppColors.muted),
      );
    }
    final soilValues = <double>[
      if (latest.soilMoisture1 != null) latest.soilMoisture1!,
      if (latest.soilMoisture2 != null) latest.soilMoisture2!,
    ];
    final avgSoil = soilValues.isEmpty
        ? null
        : soilValues.reduce((a, b) => a + b) / soilValues.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              '${latest.temperature.toStringAsFixed(1)}°C',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: Theme.of(context).colorScheme.onSurface,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${latest.humidity.toStringAsFixed(0)}%',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.blue,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            if (avgSoil != null) ...[
              const Icon(
                Icons.grass_rounded,
                size: 14,
                color: AppColors.green,
              ),
              const SizedBox(width: 3),
              Text(
                '${avgSoil.toStringAsFixed(0)}%',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
            ],
            if (latest.waterLevelOk != null)
              Icon(
                latest.waterLevelOk!
                    ? Icons.water_drop_rounded
                    : Icons.water_drop_outlined,
                size: 14,
                color: latest.waterLevelOk!
                    ? AppColors.green
                    : Theme.of(context).colorScheme.error,
              ),
          ],
        ),
      ],
    );
  }
}

class _AddDeviceTile extends StatelessWidget {
  const _AddDeviceTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final borderColor = Theme.of(
      context,
    ).colorScheme.outline.withValues(alpha: 0.45);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: borderColor, width: 1.5),
            color: Theme.of(
              context,
            ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.25),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: AppColors.mint.withValues(alpha: 0.85),
                  child: const Icon(
                    Icons.add_rounded,
                    size: 32,
                    color: AppColors.greenDark,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Dodaj urządzenie',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                const Text(
                  'Rodzina SWGT',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
