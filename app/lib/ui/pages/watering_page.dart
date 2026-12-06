import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../data/device_repository.dart';
import '../../models/device_config.dart';
import '../../services/plant_notification_service.dart';
import '../app_theme.dart';

class WateringPage extends StatefulWidget {
  const WateringPage({
    super.key,
    required this.repository,
    required this.deviceId,
    required this.deviceName,
    required this.demoMode,
    required this.notificationsEnabled,
  });

  final DeviceRepository repository;
  final String deviceId;
  final String deviceName;
  final bool demoMode;
  final bool notificationsEnabled;

  @override
  State<WateringPage> createState() => _WateringPageState();
}

class _WateringPageState extends State<WateringPage> {
  final AudioPlayer _wateringPlayer = AudioPlayer();
  DeviceConfig? _config;
  String? _error;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant WateringPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository.runtimeType != widget.repository.runtimeType ||
        oldWidget.deviceId != widget.deviceId ||
        oldWidget.demoMode != widget.demoMode) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final config = await widget.repository.getDevice(widget.deviceId);
      if (mounted) setState(() => _config = config);
    } on DeviceRepositoryException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _requestWatering() async {
    final localConfig = _config;
    if (localConfig == null) return;
    setState(() => _saving = true);
    try {
      final response = await widget.repository.requestWatering(widget.deviceId);
      final config = DeviceConfig(
        deviceId: localConfig.deviceId,
        name: localConfig.name,
        shareCode: localConfig.shareCode,
        autoWaterEnabled: localConfig.autoWaterEnabled,
        moistureThreshold: localConfig.moistureThreshold,
        waterDurationSec: localConfig.waterDurationSec,
        waterNowPending: response.waterNowPending,
        waterIntervalHours: localConfig.waterIntervalHours,
        nextScheduledWaterAt: localConfig.nextScheduledWaterAt,
        lastWateredAt: response.lastWateredAt ?? localConfig.lastWateredAt,
      );
      if (mounted) {
        setState(() => _config = config);
        if (widget.demoMode) {
          unawaited(_playDemoWateringSound());
        }
        if (widget.notificationsEnabled &&
            PlantNotificationService.isSupported) {
          unawaited(
            PlantNotificationService.showWateringNotification(
              deviceName: widget.deviceName,
              simulated: widget.demoMode,
            ).catchError((Object _) {}),
          );
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.demoMode ? 'Zasymulowano pracę pompki.' : 'Zaplanowano podlewanie przy następnym wybudzeniu urządzenia.',
            ),
          ),
        );
      }
    } on DeviceRepositoryException catch (error) {
      if (mounted) _showError(error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _playDemoWateringSound() async {
    try {
      await _wateringPlayer.stop();
      await _wateringPlayer.play(
        AssetSource('audio/watering_sound.mp3'),
        volume: 0.8,
      );
    } on Object {
      // The visual confirmation remains available if audio playback fails.
    }
  }

  @override
  void dispose() {
    _wateringPlayer.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final config = _config;
    if (config == null) return;
    setState(() => _saving = true);
    try {
      final saved = await widget.repository.updateDevice(config);
      if (mounted) {
        setState(() => _config = saved);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Zapisano ustawienia podlewania.')),
        );
      }
    } on DeviceRepositoryException catch (error) {
      if (mounted) _showError(error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  void _update({
    bool? autoWaterEnabled,
    int? moistureThreshold,
    int? waterDurationSec,
    int? waterIntervalHours,
    bool clearInterval = false,
  }) {
    final current = _config;
    if (current == null) return;
    setState(() {
      _config = DeviceConfig(
        deviceId: current.deviceId,
        name: current.name,
        autoWaterEnabled: autoWaterEnabled ?? current.autoWaterEnabled,
        moistureThreshold: moistureThreshold ?? current.moistureThreshold,
        waterDurationSec: waterDurationSec ?? current.waterDurationSec,
        waterNowPending: current.waterNowPending,
        waterIntervalHours: clearInterval
            ? null
            : waterIntervalHours ?? current.waterIntervalHours,
        nextScheduledWaterAt: clearInterval
            ? null
            : waterIntervalHours != null
            ? DateTime.now().add(Duration(hours: waterIntervalHours))
            : current.nextScheduledWaterAt,
        lastWateredAt: current.lastWateredAt,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 28),
      children: [
        Text('Podlewanie', style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 5),
        Text('${widget.deviceName} · ${widget.deviceId}'),
        const SizedBox(height: 22),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(48),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_error != null)
          _ErrorCard(message: _error!, onRetry: _load)
        else if (_config != null)
          ..._buildControls(context, _config!),
      ],
    );
  }

  List<Widget> _buildControls(BuildContext context, DeviceConfig config) {
    return [
      if (widget.demoMode) ...[
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.mint,
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.science_outlined, color: AppColors.greenDark),
              SizedBox(width: 10),
              Text(
                'Symulacja',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.greenDark,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
      Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: AppColors.mint,
                    child: Icon(
                      Icons.water_drop_rounded,
                      color: AppColors.green,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Podlej teraz',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          widget.demoMode
                              ? 'Uruchamia lokalną symulację cyklu podlewania.'
                              : 'Polecenie czeka na najbliższe wybudzenie ESP32.',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (config.waterNowPending) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.mint,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Text(
                    'Zaplanowano - wykona się przy następnym wybudzeniu lub po wciśnięciu przycisku na urządzeniu.',
                    style: TextStyle(
                      color: AppColors.greenDark,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _saving || config.waterNowPending
                    ? null
                    : _requestWatering,
                icon: const Icon(Icons.water_drop_outlined),
                label: const Text('Podlej'),
              ),
              const SizedBox(height: 12),
              Text(
                config.lastWateredAt == null
                    ? 'Brak informacji o ostatnim podlewaniu'
                    : 'Ostatnio podlano: ${_formatDate(config.lastWateredAt!)}',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
      Card(
        child: Column(
          children: [
            SwitchListTile(
              value: config.autoWaterEnabled,
              onChanged: (value) => _update(autoWaterEnabled: value),
              title: const Text('Automatyczne podlewanie'),
              subtitle: const Text('Podlewaj, gdy gleba jest zbyt sucha'),
            ),
            if (config.autoWaterEnabled) ...[
              const Divider(height: 1),
              _SliderSetting(
                title: 'Próg wilgotności gleby',
                valueLabel: '${config.moistureThreshold}%',
                value: config.moistureThreshold.toDouble(),
                min: 0,
                max: 100,
                divisions: 20,
                onChanged: (value) => _update(moistureThreshold: value.round()),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 16),
      Card(
        child: Column(
          children: [
            _SliderSetting(
              title: 'Czas pracy pompki',
              valueLabel: '${config.waterDurationSec} s',
              value: config.waterDurationSec.toDouble(),
              min: 1,
              max: 15,
              divisions: 14,
              onChanged: (value) => _update(waterDurationSec: value.round()),
            ),
            const Divider(height: 1),
            SwitchListTile(
              value: config.waterIntervalHours != null,
              onChanged: (enabled) => enabled
                  ? _update(waterIntervalHours: 24)
                  : _update(clearInterval: true),
              title: const Text('Harmonogram'),
              subtitle: Text(
                config.waterIntervalHours == null
                    ? 'Wyłączony'
                    : 'Co ${_intervalLabel(config.waterIntervalHours!)}',
              ),
            ),
            if (config.waterIntervalHours != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: DropdownButtonFormField<int>(
                  initialValue: config.waterIntervalHours,
                  decoration: const InputDecoration(
                    labelText: 'Częstotliwość',
                    border: OutlineInputBorder(),
                  ),
                  items: const [6, 12, 24, 48, 72, 168]
                      .map(
                        (hours) => DropdownMenuItem(
                          value: hours,
                          child: Text('Co ${_intervalLabel(hours)}'),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) _update(waterIntervalHours: value);
                  },
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      FilledButton.icon(
        onPressed: _saving ? null : _save,
        icon: const Icon(Icons.save_outlined),
        label: Text(_saving ? 'Zapisywanie…' : 'Zapisz ustawienia'),
      ),
    ];
  }
}

class _SliderSetting extends StatelessWidget {
  const _SliderSetting({
    required this.title,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String title;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text(valueLabel),
            ],
          ),
          Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 42,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: onRetry,
              child: const Text('Spróbuj ponownie'),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatDate(DateTime date) {
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');
  return '$day.$month.${date.year}, $hour:$minute';
}

String _intervalLabel(int hours) {
  if (hours == 24) return '1 dzień';
  if (hours == 48) return '2 dni';
  if (hours == 72) return '3 dni';
  if (hours == 168) return '7 dni';
  return '$hours godzin';
}
