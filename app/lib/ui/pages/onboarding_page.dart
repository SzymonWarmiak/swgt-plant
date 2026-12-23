import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/ble_provisioning_service.dart';
import '../../data/device_repository.dart';
import '../../models/device_config.dart';
import '../../models/saved_device.dart';
import '../app_theme.dart';

enum _OnboardingMode { bluetooth, shareCode }

class OnboardingPage extends StatefulWidget {
  const OnboardingPage({
    super.key,
    required this.repository,
    required this.bleService,
    required this.onConnected,
    required this.onDemoMode,
    this.existingDevices = const [],
    this.onBack,
  });

  final DeviceRepository repository;
  final BleProvisioningService bleService;
  final ValueChanged<DeviceConfig> onConnected;
  final VoidCallback onDemoMode;
  final List<SavedDevice> existingDevices;
  final VoidCallback? onBack;

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final _shareCodeFormKey = GlobalKey<FormState>();
  final _bleFormKey = GlobalKey<FormState>();
  final _shareCodeController = TextEditingController();
  final _ssidController = TextEditingController();
  final _passwordController = TextEditingController();

  late _OnboardingMode _mode;
  StreamSubscription<List<DiscoveredSwgtDevice>>? _scanSub;
  Timer? _scanStopTimer;
  List<DiscoveredSwgtDevice> _discovered = const [];
  DiscoveredSwgtDevice? _selectedDevice;
  List<DiscoveredWifiNetwork> _wifiNetworks = const [];
  bool _scanningWifi = false;
  bool _wifiScanAttempted = false;
  bool _scanning = false;
  bool _hasScanned = false;
  bool _saving = false;
  bool _obscurePassword = true;
  String? _statusMessage;
  String? _error;

  @override
  void initState() {
    super.initState();
    _mode = widget.bleService.isSupported
        ? _OnboardingMode.bluetooth
        : _OnboardingMode.shareCode;
    _scanSub = widget.bleService.discoveredDevices.listen((devices) {
      if (mounted) {
        setState(() => _discovered = devices);
      }
    });
  }

  @override
  void dispose() {
    _scanStopTimer?.cancel();
    _scanSub?.cancel();
    widget.bleService.stopScan();
    _shareCodeController.dispose();
    _ssidController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _startScan() async {
    _scanStopTimer?.cancel();
    setState(() {
      _scanning = true;
      _hasScanned = true;
      _error = null;
      _discovered = const [];
    });
    try {
      await widget.bleService.startScan();
      _scanStopTimer = Timer(const Duration(seconds: 15), () {
        if (mounted && _scanning) {
          setState(() => _scanning = false);
        }
      });
    } on BleProvisioningException catch (error) {
      if (mounted) {
        setState(() {
          _scanning = false;
          _error = error.message;
        });
      }
    }
  }

  Future<void> _stopScan() async {
    _scanStopTimer?.cancel();
    await widget.bleService.stopScan();
    if (mounted) {
      setState(() => _scanning = false);
    }
  }

  Future<void> _selectDevice(DiscoveredSwgtDevice device) async {
    await _stopScan();
    if (!mounted) return;
    setState(() {
      _selectedDevice = device;
      _wifiNetworks = const [];
      _wifiScanAttempted = false;
      _error = null;
      _statusMessage = null;
    });
    unawaited(_loadWifiNetworks(device, forceRescan: false));
  }

  Future<void> _loadWifiNetworks(
    DiscoveredSwgtDevice device, {
    required bool forceRescan,
  }) async {
    if (_scanningWifi || _saving) return;
    setState(() {
      _scanningWifi = true;
      _wifiScanAttempted = true;
    });
    try {
      final networks = await widget.bleService.scanWifiOnDevice(
        device,
        forceRescan: forceRescan,
      );
      if (mounted && _selectedDevice?.remoteId == device.remoteId) {
        setState(() {
          _wifiNetworks = networks;
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _wifiNetworks = const [];
        });
      }
    } finally {
      if (mounted) {
        setState(() => _scanningWifi = false);
      }
    }
  }

  Future<void> _provisionSelected() async {
    final selected = _selectedDevice;
    if (selected == null) return;
    if (!_bleFormKey.currentState!.validate()) return;

    setState(() {
      _saving = true;
      _error = null;
      _statusMessage = 'Przygotowywanie połączenia Bluetooth…';
    });

    try {
      final deviceId = await widget.bleService.provisionDevice(
        device: selected,
        ssid: _ssidController.text,
        password: _passwordController.text,
        onStatus: (status) {
          if (mounted) {
            setState(() => _statusMessage = status);
          }
        },
      );

      if (mounted) {
        setState(() => _statusMessage = 'Rejestrowanie urządzenia w Supabase…');
      }

      final deviceType =
          widget.bleService.lastProvisionedDeviceType ?? 'plant_station';
      final autoName = _generateAutoDeviceName(
        deviceId: deviceId,
        deviceType: deviceType,
        existing: widget.existingDevices,
      );

      final device = await widget.repository.connectDevice(
        deviceId: deviceId,
        name: autoName,
        deviceType: deviceType,
      );
      widget.onConnected(device);
    } on BleProvisioningException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on DeviceRepositoryException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _statusMessage = null;
        });
      }
    }
  }

  Future<void> _connectWithShareCode() async {
    if (!_shareCodeFormKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final device = await widget.repository.joinByShareCode(
        _shareCodeController.text,
      );
      widget.onConnected(device);
    } on DeviceRepositoryException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.onBack != null) ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _saving ? null : widget.onBack,
                        icon: const Icon(Icons.arrow_back_rounded),
                        label: const Text('Wróć do urządzeń'),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const CircleAvatar(
                    radius: 36,
                    backgroundColor: AppColors.mint,
                    child: Icon(
                      Icons.sensors_rounded,
                      size: 38,
                      color: AppColors.green,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Dodaj urządzenie',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineLarge,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Nową płytkę skonfiguruj przez Bluetooth, albo dołącz do już działającej za pomocą tajnego kodu dostępu.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : widget.onDemoMode,
                    icon: const Icon(Icons.science_rounded),
                    label: const Text('Uruchom tryb symulacyjny'),
                  ),
                  const SizedBox(height: 22),
                  SegmentedButton<_OnboardingMode>(
                    segments: const [
                      ButtonSegment(
                        value: _OnboardingMode.bluetooth,
                        icon: Icon(Icons.bluetooth_searching_rounded),
                        label: Text('Bluetooth'),
                      ),
                      ButtonSegment(
                        value: _OnboardingMode.shareCode,
                        icon: Icon(Icons.vpn_key_rounded),
                        label: Text('Kod dostępu'),
                      ),
                    ],
                    selected: {_mode},
                    onSelectionChanged: _saving
                        ? null
                        : (selection) {
                            setState(() {
                              _mode = selection.first;
                              _error = null;
                            });
                          },
                  ),
                  const SizedBox(height: 22),
                  if (_mode == _OnboardingMode.bluetooth)
                    _buildBluetoothFlow(context)
                  else
                    _buildShareCodeForm(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBluetoothFlow(BuildContext context) {
    if (!widget.bleService.isSupported) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(
                Icons.bluetooth_disabled_rounded,
                size: 36,
                color: AppColors.muted,
              ),
              const SizedBox(height: 12),
              Text(
                'Skanowanie Bluetooth działa na Androidzie i w Chrome',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              const Text(
                'Na tej platformie możesz dołączyć do płytki już podłączonej do Wi-Fi, wpisując tajny kod dostępu wygenerowany na pierwszym telefonie.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () =>
                    setState(() => _mode = _OnboardingMode.shareCode),
                icon: const Icon(Icons.vpn_key_rounded),
                label: const Text('Przejdź do kodu dostępu'),
              ),
            ],
          ),
        ),
      );
    }

    if (_selectedDevice != null) {
      return _buildBleWifiForm(context, _selectedDevice!);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Upewnij się, że płytka jest włączona w trybie parowania (nowe urządzenie lub przytrzymanie przycisku przez 3 sekundy - szybkie miganie LED).',
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _scanning ? _stopScan : _startScan,
                  icon: _scanning
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.bluetooth_searching_rounded),
                  label: Text(
                    _scanning
                        ? 'Szukanie urządzeń SWGT… (Zatrzymaj)'
                        : 'Skanuj urządzenia SWGT',
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 14),
          _ErrorBanner(message: _error!),
        ],
        const SizedBox(height: 16),
        if (_discovered.isNotEmpty)
          Card(
            child: Column(
              children: [
                for (var i = 0; i < _discovered.length; i++) ...[
                  if (i > 0) const Divider(height: 1, indent: 68),
                  ListTile(
                    onTap: () => _selectDevice(_discovered[i]),
                    leading: const CircleAvatar(
                      backgroundColor: AppColors.mint,
                      child: Icon(Icons.memory_rounded, color: AppColors.green),
                    ),
                    title: Text(
                      _discovered[i].name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text('Sygnał: ${_discovered[i].rssi} dBm'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ],
            ),
          )
        else if (_hasScanned && !_scanning)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'Nie wykryto żadnego urządzenia z rodziny SWGT w pobliżu. Przytrzymaj przycisk na płytce przez 3 sekundy i zeskanuj ponownie.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildWifiPickerCard(
    BuildContext context,
    DiscoveredSwgtDevice device,
  ) {
    final selectedSsid = _ssidController.text.trim();
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.wifi_find_rounded,
                  size: 20,
                  color: AppColors.green,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Sieci Wi-Fi 2.4 GHz (z płytki)',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton.icon(
                  onPressed: (_scanningWifi || _saving)
                      ? null
                      : () => _loadWifiNetworks(device, forceRescan: true),
                  icon: _scanningWifi
                      ? const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(_scanningWifi ? 'Skanuję…' : 'Odśwież'),
                ),
              ],
            ),
            if (_scanningWifi && _wifiNetworks.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Pobieranie wykrytych sieci 2.4 GHz z płytki SWGT…',
                  style: TextStyle(fontSize: 13, color: AppColors.muted),
                ),
              )
            else if (_wifiNetworks.isNotEmpty) ...[
              const SizedBox(height: 4),
              for (var i = 0; i < _wifiNetworks.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                  leading: Icon(
                    _wifiSignalIcon(_wifiNetworks[i].rssi),
                    color: _wifiNetworks[i].ssid == selectedSsid
                        ? AppColors.green
                        : AppColors.muted,
                  ),
                  title: Text(
                    _wifiNetworks[i].ssid,
                    style: TextStyle(
                      fontWeight: _wifiNetworks[i].ssid == selectedSsid
                          ? FontWeight.w800
                          : FontWeight.w600,
                    ),
                  ),
                  subtitle: Text('${_wifiNetworks[i].rssi} dBm'),
                  trailing: _wifiNetworks[i].ssid == selectedSsid
                      ? const Icon(
                          Icons.check_circle_rounded,
                          color: AppColors.green,
                        )
                      : const Icon(Icons.chevron_right_rounded),
                  onTap: _saving
                      ? null
                      : () {
                          setState(() {
                            _ssidController.text = _wifiNetworks[i].ssid;
                          });
                        },
                ),
              ],
            ] else if (_wifiScanAttempted)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Brak listy z płytki — możesz wpisać nazwę sieci Wi-Fi 2.4 GHz ręcznie poniżej.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBleWifiForm(BuildContext context, DiscoveredSwgtDevice device) {
    return Form(
      key: _bleFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: AppColors.mint,
                child: Icon(
                  Icons.bluetooth_connected_rounded,
                  color: AppColors.green,
                ),
              ),
              title: Text(
                device.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text('Wybrane urządzenie SWGT'),
              trailing: TextButton(
                onPressed: _saving
                    ? null
                    : () => setState(() {
                        _selectedDevice = null;
                        _wifiNetworks = const [];
                        _wifiScanAttempted = false;
                        _error = null;
                      }),
                child: const Text('Zmień'),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _buildWifiPickerCard(context, device),
          const SizedBox(height: 14),
          TextFormField(
            controller: _ssidController,
            enabled: !_saving,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Nazwa sieci Wi-Fi (2.4 GHz)',
              hintText: 'Wybierz powyżej lub wpisz ręcznie',
              prefixIcon: Icon(Icons.wifi_rounded),
              border: OutlineInputBorder(),
            ),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Podaj nazwę domowej sieci Wi-Fi.'
                : null,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _passwordController,
            enabled: !_saving,
            obscureText: _obscurePassword,
            decoration: InputDecoration(
              labelText: 'Hasło Wi-Fi',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
          if (_statusMessage != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.mint,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.greenDark,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _statusMessage!,
                      style: const TextStyle(
                        color: AppColors.greenDark,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 14),
            _ErrorBanner(message: _error!),
          ],
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: (_saving || _scanningWifi) ? null : _provisionSelected,
            icon: _saving
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.link_rounded),
            label: Text(_saving ? 'Konfigurowanie…' : 'Połącz i skonfiguruj'),
          ),
        ],
      ),
    );
  }

  Widget _buildShareCodeForm(BuildContext context) {
    return Form(
      key: _shareCodeFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Ta opcja działa tylko dla płytki już połączonej z Wi-Fi. Na pierwszym telefonie otwórz Ustawienia → Udostępnij urządzenie, wygeneruj tajny kod i wpisz go poniżej.',
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _shareCodeController,
            enabled: !_saving,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Tajny kod dostępu',
              hintText: 'K7M4-9PX2',
              prefixIcon: Icon(Icons.vpn_key_rounded),
              border: OutlineInputBorder(),
            ),
            validator: (value) {
              final cleaned = (value ?? '').replaceAll(
                RegExp(r'[^A-Za-z0-9]'),
                '',
              );
              if (cleaned.length < 8) {
                return 'Wpisz 8-znakowy tajny kod dostępu (np. K7M4-9PX2).';
              }
              return null;
            },
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            _ErrorBanner(message: _error!),
          ],
          const SizedBox(height: 22),
          FilledButton.icon(
            onPressed: _saving ? null : _connectWithShareCode,
            icon: _saving
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.link_rounded),
            label: Text(
              _saving ? 'Sprawdzanie kodu…' : 'Połącz za pomocą kodu',
            ),
          ),
        ],
      ),
    );
  }
}

String _generateAutoDeviceName({
  required String deviceId,
  required String deviceType,
  required List<SavedDevice> existing,
}) {
  final normalizedId = deviceId.trim().toUpperCase();
  for (final item in existing) {
    if (item.deviceId == normalizedId && item.name.trim().isNotEmpty) {
      return item.name.trim();
    }
  }
  final sameTypeCount = existing
      .where((item) => item.deviceType == deviceType)
      .length;
  if (deviceType == 'intercom_cam') {
    return sameTypeCount == 0 ? 'Domofon' : 'Domofon ${sameTypeCount + 1}';
  }
  return 'Stacja pogodowa ${sameTypeCount + 1}';
}

IconData _wifiSignalIcon(int rssi) {
  if (rssi >= -60) return Icons.wifi_rounded;
  if (rssi >= -75) return Icons.wifi_2_bar_rounded;
  return Icons.wifi_1_bar_rounded;
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        message,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onErrorContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
