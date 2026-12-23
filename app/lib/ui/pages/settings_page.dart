import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/device_repository.dart';
import '../../models/device_config.dart';
import '../../models/notification_preferences.dart';
import '../app_theme.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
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
    this.sleepIntervalMin = 30,
    this.onSleepIntervalChanged,
  });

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
  final int sleepIntervalMin;
  final ValueChanged<int>? onSleepIntervalChanged;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late int _sleepIntervalMin;
  bool _savingSleep = false;

  @override
  void initState() {
    super.initState();
    _sleepIntervalMin = widget.sleepIntervalMin;
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sleepIntervalMin != widget.sleepIntervalMin &&
        !_savingSleep) {
      _sleepIntervalMin = widget.sleepIntervalMin;
    }
  }

  Future<void> _selectSleepPreset(int minutes) async {
    if (_savingSleep || minutes == _sleepIntervalMin) return;
    final previous = _sleepIntervalMin;
    setState(() {
      _sleepIntervalMin = minutes;
      _savingSleep = true;
    });
    try {
      final current = await widget.deviceRepository.getDevice(widget.deviceId);
      final updated = await widget.deviceRepository.updateDevice(
        current.copyWith(sleepIntervalMin: minutes),
      );
      if (mounted) {
        setState(() => _sleepIntervalMin = updated.sleepIntervalMin);
        widget.onSleepIntervalChanged?.call(updated.sleepIntervalMin);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Ustawiono Deep Sleep co ${formatSleepInterval(updated.sleepIntervalMin)}. Zmiana zadziała przy kolejnym wybudzeniu płytki.',
            ),
          ),
        );
      }
    } on DeviceRepositoryException catch (error) {
      if (mounted) {
        setState(() => _sleepIntervalMin = previous);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.message),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _savingSleep = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final offlineMin = offlineThresholdMinutes(_sleepIntervalMin);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 28),
      children: [
        Text('Ustawienia', style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 5),
        const Text('Dostosuj swoją stację i aplikację.'),
        const SizedBox(height: 24),
        const _SectionLabel('WYGLĄD'),
        const SizedBox(height: 9),
        Card(
          child: SwitchListTile(
            value: widget.darkMode,
            onChanged: widget.onThemeChanged,
            secondary: _TileIcon(
              widget.darkMode
                  ? Icons.dark_mode_rounded
                  : Icons.light_mode_rounded,
            ),
            title: const Text('Tryb ciemny'),
            subtitle: const Text('Ustawienie zostanie zapamiętane'),
          ),
        ),
        const SizedBox(height: 22),
        const _SectionLabel('URZĄDZENIE'),
        const SizedBox(height: 9),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const _TileIcon(Icons.sensors_rounded),
                title: Text(
                  widget.deviceName,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${widget.deviceId} · pomiar co ${formatSleepInterval(_sleepIntervalMin)}',
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 5,
                ),
              ),
              const Divider(height: 1, indent: 70),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const _TileIcon(Icons.bedtime_outlined),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Czas uśpienia (Deep Sleep)',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                _savingSleep
                                    ? 'Zapisywanie w Supabase…'
                                    : 'Częstotliwość wybudzania ESP32',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final preset in sleepIntervalPresetsMinutes)
                          ChoiceChip(
                            label: Text(formatSleepInterval(preset)),
                            selected: _sleepIntervalMin == preset,
                            onSelected: _savingSleep
                                ? null
                                : (_) => _selectSleepPreset(preset),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, indent: 70),
              ListTile(
                onTap: () => _openShareCodeDialog(context),
                leading: const _TileIcon(Icons.vpn_key_rounded),
                title: const Text(
                  'Udostępnij urządzenie',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Tajny kod dostępu dla kolejnego telefonu',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
              ),
              const Divider(height: 1, indent: 70),
              ListTile(
                onTap: () => _confirmRemove(context),
                leading: const _TileIcon(
                  Icons.link_off_rounded,
                  destructive: true,
                ),
                title: Text(
                  'Usuń urządzenie',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: const Text(
                  'Usunie tę stację z listy urządzeń w aplikacji',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const _SectionLabel('POWIADOMIENIA'),
        const SizedBox(height: 9),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                value: widget.notificationPreferences.watering,
                onChanged: (value) => widget.onNotificationPreferencesChanged(
                  widget.notificationPreferences.copyWith(watering: value),
                ),
                secondary: const _TileIcon(Icons.water_drop_outlined),
                title: const Text('Podlewanie'),
                subtitle: const Text(
                  'Polecenie wysłane i potwierdzenie pracy pompki',
                ),
              ),
              const Divider(height: 1, indent: 70),
              SwitchListTile(
                value: widget.notificationPreferences.waterLevel,
                onChanged: (value) => widget.onNotificationPreferencesChanged(
                  widget.notificationPreferences.copyWith(waterLevel: value),
                ),
                secondary: const _TileIcon(Icons.water_damage_outlined),
                title: const Text('Niski poziom wody'),
                subtitle: const Text('Ostrzeżenie z pływaka w zbiorniku'),
              ),
              const Divider(height: 1, indent: 70),
              SwitchListTile(
                value: widget.notificationPreferences.soilMoisture,
                onChanged: (value) => widget.onNotificationPreferencesChanged(
                  widget.notificationPreferences.copyWith(soilMoisture: value),
                ),
                secondary: const _TileIcon(Icons.grass_rounded),
                title: const Text('Sucha gleba'),
                subtitle: const Text('Wilgotność poniżej ustawionego progu'),
              ),
              const Divider(height: 1, indent: 70),
              SwitchListTile(
                value: widget.notificationPreferences.temperature,
                onChanged: (value) => widget.onNotificationPreferencesChanged(
                  widget.notificationPreferences.copyWith(temperature: value),
                ),
                secondary: const _TileIcon(Icons.thermostat_rounded),
                title: const Text('Temperatura'),
                subtitle: const Text('Alert poniżej 10°C lub powyżej 35°C'),
              ),
              const Divider(height: 1, indent: 70),
              SwitchListTile(
                value: widget.notificationPreferences.airHumidity,
                onChanged: (value) => widget.onNotificationPreferencesChanged(
                  widget.notificationPreferences.copyWith(airHumidity: value),
                ),
                secondary: const _TileIcon(Icons.opacity_rounded),
                title: const Text('Wilgotność powietrza'),
                subtitle: const Text('Alert poniżej 30% lub powyżej 75%'),
              ),
              const Divider(height: 1, indent: 70),
              SwitchListTile(
                value: widget.notificationPreferences.offline,
                onChanged: (value) => widget.onNotificationPreferencesChanged(
                  widget.notificationPreferences.copyWith(offline: value),
                ),
                secondary: const _TileIcon(Icons.wifi_off_rounded),
                title: const Text('Brak pomiarów'),
                subtitle: Text(
                  'Powiadom po $offlineMin minutach bez danych',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const _SectionLabel('DANE'),
        const SizedBox(height: 9),
        Card(
          child: Column(
            children: [
              const ListTile(
                leading: _TileIcon(Icons.cloud_outlined),
                title: Text('Źródło danych'),
                subtitle: Text('Supabase · tabela measurements'),
              ),
              const Divider(height: 1, indent: 70),
              SwitchListTile(
                value: widget.demoMode,
                onChanged: widget.onDemoModeChanged,
                secondary: const _TileIcon(Icons.science_outlined),
                title: const Text('Tryb symulacyjny'),
                subtitle: const Text('Użyj lokalnych przykładowych pomiarów'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 26),
        const Center(child: Text('SWGT Smart Home')),
      ],
    );
  }

  Future<void> _openShareCodeDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _ShareCodeDialog(
        repository: widget.deviceRepository,
        deviceId: widget.deviceId,
        deviceName: widget.deviceName,
      ),
    );
  }

  Future<void> _confirmRemove(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Usunąć urządzenie?'),
        content: const Text(
          'Dane pozostaną w Supabase, ale aplikacja przestanie wyświetlać tę stację.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Usuń'),
          ),
        ],
      ),
    );
    if (confirmed == true) await widget.onRemoveDevice();
  }
}

class _ShareCodeDialog extends StatefulWidget {
  const _ShareCodeDialog({
    required this.repository,
    required this.deviceId,
    required this.deviceName,
  });

  final DeviceRepository repository;
  final String deviceId;
  final String deviceName;

  @override
  State<_ShareCodeDialog> createState() => _ShareCodeDialogState();
}

class _ShareCodeDialogState extends State<_ShareCodeDialog> {
  String? _shareCode;
  String? _error;
  bool _loading = true;
  bool _rotating = false;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _loadCode();
  }

  Future<void> _loadCode() async {
    setState(() {
      _loading = true;
      _error = null;
      _copied = false;
    });
    try {
      var device = await widget.repository.getDevice(widget.deviceId);
      if (device.shareCode == null || device.shareCode!.trim().isEmpty) {
        device = await widget.repository.regenerateShareCode(widget.deviceId);
      }
      if (mounted) {
        setState(() {
          _shareCode = device.shareCode;
          _loading = false;
        });
      }
    } on DeviceRepositoryException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _loading = false;
        });
      }
    }
  }

  Future<void> _regenerate() async {
    setState(() {
      _rotating = true;
      _error = null;
      _copied = false;
    });
    try {
      final updated = await widget.repository.regenerateShareCode(
        widget.deviceId,
      );
      if (mounted) {
        setState(() {
          _shareCode = updated.shareCode;
          _rotating = false;
        });
      }
    } on DeviceRepositoryException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _rotating = false;
        });
      }
    }
  }

  Future<void> _copyCode() async {
    final code = _shareCode;
    if (code == null || code.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) {
      setState(() => _copied = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Tajny kod dostępu'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Przekaż ten kod innej osobie, aby połączyła swoją aplikację z płytką ${widget.deviceName} (${widget.deviceId}). Płytka musi mieć już skonfigurowane Wi-Fi.',
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: CircularProgressIndicator(color: AppColors.green),
                ),
              )
            else if (_error != null)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _error!,
                  style: TextStyle(
                    color: colorScheme.onErrorContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              )
            else if (_shareCode != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 18,
                ),
                decoration: BoxDecoration(
                  color: AppColors.mint.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.green.withValues(alpha: 0.35),
                  ),
                ),
                child: SelectableText(
                  _shareCode!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 3,
                    color: AppColors.greenDark,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _rotating ? null : _copyCode,
                icon: Icon(_copied ? Icons.check_rounded : Icons.copy_rounded),
                label: Text(_copied ? 'Skopiowano kod' : 'Kopiuj kod'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _rotating ? null : _regenerate,
                icon: _rotating
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded),
                label: Text(_rotating ? 'Generowanie…' : 'Wygeneruj nowy kod'),
              ),
              const SizedBox(height: 8),
              const Text(
                'Wygenerowanie nowego kodu unieważnia poprzedni dla nowych połączeń.',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (_error != null && !_loading)
          TextButton(
            onPressed: _loadCode,
            child: const Text('Spróbuj ponownie'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Zamknij'),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: AppColors.muted,
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.2,
      ),
    );
  }
}

class _TileIcon extends StatelessWidget {
  const _TileIcon(this.icon, {this.destructive = false});

  final IconData icon;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final color = destructive
        ? Theme.of(context).colorScheme.error
        : AppColors.green;
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, size: 21, color: color),
    );
  }
}
