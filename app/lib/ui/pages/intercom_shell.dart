import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/device_repository.dart';
import '../../data/intercom_repository.dart';
import '../../models/intercom_state.dart';
import '../app_theme.dart';
import '../widgets/mjpeg_stream_view.dart';

class IntercomShell extends StatefulWidget {
  const IntercomShell({
    super.key,
    required this.intercomRepository,
    required this.deviceRepository,
    required this.deviceId,
    required this.deviceName,
    required this.darkMode,
    required this.onThemeChanged,
    required this.onRemoveDevice,
    this.onBackToHub,
  });

  final IntercomRepository intercomRepository;
  final DeviceRepository deviceRepository;
  final String deviceId;
  final String deviceName;
  final bool darkMode;
  final ValueChanged<bool> onThemeChanged;
  final Future<void> Function() onRemoveDevice;
  final VoidCallback? onBackToHub;

  @override
  State<IntercomShell> createState() => _IntercomShellState();
}

class _IntercomShellState extends State<IntercomShell> {
  int _selectedIndex = 0;
  IntercomState? _state;
  List<IntercomEvent> _events = const [];
  String? _error;
  bool _loading = true;
  bool _busy = false;
  bool _lanFailed = false;
  int _liveTick = 0;
  Timer? _pollTimer;
  Timer? _countdownTimer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _pollQuietly();
    });
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _state?.isEffectivelyAwake == true) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _countdownTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = _state == null;
      _error = null;
      _lanFailed = false;
    });
    try {
      final results = await Future.wait([
        widget.intercomRepository.getState(widget.deviceId),
        widget.intercomRepository.getEvents(widget.deviceId),
      ]);
      if (mounted) {
        setState(() {
          _state = results[0] as IntercomState;
          _events = results[1] as List<IntercomEvent>;
          _loading = false;
          _liveTick++;
        });
      }
    } on IntercomRepositoryException catch (err) {
      if (mounted) {
        setState(() {
          _error = err.message;
          _loading = false;
        });
      }
    }
  }

  Future<void> _pollQuietly() async {
    try {
      final st = await widget.intercomRepository.getState(widget.deviceId);
      if (mounted) {
        final becameAwake = _state?.isEffectivelyAwake != true && st.isEffectivelyAwake;
        setState(() {
          _state = st;
          if (becameAwake) _lanFailed = false;
          if (st.liveCloudEnabled && st.isEffectivelyAwake) {
            _liveTick++;
          }
        });
      }
    } on Object {
      return;
    }
  }

  Future<void> _patch(Map<String, dynamic> changes, {String? toast}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final updated = await widget.intercomRepository.patchState(
        widget.deviceId,
        changes,
      );
      if (mounted) {
        setState(() => _state = updated);
        if (toast != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(toast)),
          );
        }
      }
    } on IntercomRepositoryException catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(err.message),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _extendAwake() async {
    final current = _state;
    final base = current?.awakeUntil != null &&
            current!.awakeUntil!.isAfter(DateTime.now())
        ? current.awakeUntil!
        : DateTime.now();
    final nextUntil = base.add(const Duration(minutes: 2));
    await _patch(
      {
        'awake_until': nextUntil.toUtc().toIso8601String(),
        'sleep_now_pending': false,
      },
      toast: 'Przedłużono wybudzenie o 2 minuty.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: _loading
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.blue),
              )
            : IndexedStack(
                index: _selectedIndex,
                children: [
                  _buildLiveTab(context),
                  _buildHistoryTab(context),
                  _buildSettingsTab(context),
                ],
              ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (idx) {
          setState(() => _selectedIndex = idx);
          if (idx == 1) _refresh();
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.videocam_rounded),
            label: 'Podgląd',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_rounded),
            label: 'Historia',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_rounded),
            label: 'Ustawienia',
          ),
        ],
      ),
    );
  }

  Widget _buildLiveTab(BuildContext context) {
    final st = _state ?? IntercomState(deviceId: widget.deviceId);
    final awake = st.isEffectivelyAwake;
    final hasLan = awake &&
        !_lanFailed &&
        st.localIp != null &&
        st.localIp!.isNotEmpty &&
        !st.liveCloudEnabled;
    final rem = st.remainingSeconds;
    final remText =
        '${(rem ~/ 60).toString().padLeft(2, '0')}:${(rem % 60).toString().padLeft(2, '0')}';

    return RefreshIndicator(
      color: AppColors.blue,
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
        children: [
          Row(
            children: [
              if (widget.onBackToHub != null) ...[
                IconButton.filledTonal(
                  onPressed: widget.onBackToHub,
                  tooltip: 'Wszystkie urządzenia',
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.deviceName,
                      style: Theme.of(context).textTheme.headlineLarge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text('${widget.deviceId} · Domofon SWGT'),
                  ],
                ),
              ),
              IconButton.filledTonal(
                onPressed: () => widget.onThemeChanged(!widget.darkMode),
                icon: Icon(
                  widget.darkMode
                      ? Icons.light_mode_rounded
                      : Icons.dark_mode_rounded,
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                onPressed: _refresh,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(_error!),
              ),
            ),
          ],
          const SizedBox(height: 18),
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: AspectRatio(
              aspectRatio: 4 / 3,
              child: Container(
                color: const Color(0xFF10161D),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _buildVideoSurface(st, hasLan),
                    Positioned(
                      left: 12,
                      top: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.62),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: awake
                                    ? const Color(0xFF4CD98B)
                                    : Colors.orangeAccent,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              awake
                                  ? (st.keepAwake
                                        ? 'AKTYWNY · PODTRZYMANIE'
                                        : 'AKTYWNY · $remText')
                                  : 'CZUWANIE (DEEP SLEEP)',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (awake)
                      Positioned(
                        right: 12,
                        top: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.62),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            hasLan
                                ? 'LAN MJPEG'
                                : (st.liveCloudEnabled ? 'CHMURA LIVE' : 'ZDJĘCIE'),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed: (!awake || _busy) ? null : _extendAwake,
                        icon: const Icon(Icons.more_time_rounded),
                        label: const Text('Przedłuż (+2 min)'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: (!awake || _busy)
                            ? null
                            : () => _patch(
                                {'capture_now_pending': true},
                                toast: 'Zlecono zrobienie zdjęcia.',
                              ),
                        icon: const Icon(Icons.camera_alt_rounded),
                        label: const Text('Zrób zdjęcie'),
                      ),
                      OutlinedButton.icon(
                        onPressed: (!awake || _busy)
                            ? null
                            : () => _patch({
                                'flash_enabled': !st.flashEnabled,
                              }),
                        icon: Icon(
                          st.flashEnabled
                              ? Icons.flash_on_rounded
                              : Icons.flash_off_rounded,
                        ),
                        label: Text(st.flashEnabled ? 'Flash: WŁ' : 'Flash: WYŁ'),
                      ),
                      OutlinedButton.icon(
                        onPressed: (!awake || _busy)
                            ? null
                            : () => _patch(
                                {'sleep_now_pending': true, 'keep_awake': false},
                                toast: 'Wysłano polecenie uśpienia.',
                              ),
                        icon: const Icon(Icons.bedtime_rounded),
                        label: const Text('Uśpij teraz'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: st.keepAwake,
                    onChanged: (!awake || _busy)
                        ? null
                        : (val) => _patch({'keep_awake': val}),
                    title: const Text('Podtrzymuj wybudzenie'),
                    subtitle: const Text(
                      'Domofon nie zaśnie po 2 min dopóki opcja jest aktywna',
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: st.liveCloudEnabled,
                    onChanged: (!awake || _busy)
                        ? null
                        : (val) => _patch({'live_cloud_enabled': val}),
                    title: const Text('Podgląd przez chmurę (LTE)'),
                    subtitle: const Text(
                      'Odświeża klatki przez Supabase poza domowym Wi-Fi',
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (st.lastRingAt != null) ...[
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: AppColors.mint,
                  child: Icon(
                    Icons.notifications_active_rounded,
                    color: AppColors.green,
                  ),
                ),
                title: const Text(
                  'Ostatni dzwonek',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(_formatDateTime(st.lastRingAt!)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildVideoSurface(IntercomState st, bool hasLan) {
    if (hasLan) {
      return MjpegStreamView(
        streamUrl: 'http://${st.localIp}/stream',
        onError: () {
          if (mounted) setState(() => _lanFailed = true);
        },
      );
    }

    if (st.isEffectivelyAwake && st.liveCloudEnabled) {
      final base = widget.intercomRepository.liveCloudImageUrl(widget.deviceId);
      if (base.isNotEmpty) {
        return Image.network(
          '$base?t=$_liveTick',
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _buildLastSnapshot(st),
        );
      }
    }

    return _buildLastSnapshot(st);
  }

  Widget _buildLastSnapshot(IntercomState st) {
    final url = st.lastSnapshotUrl;
    if (url != null && url.isNotEmpty) {
      return Image.network(
        url,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _placeholderView(),
      );
    }
    return _placeholderView();
  }

  Widget _placeholderView() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.doorbell_rounded, size: 52, color: Colors.white54),
          SizedBox(height: 10),
          Text(
            'Naciśnij dzwonek, aby wybudzić kamerę',
            style: TextStyle(color: Colors.white70),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryTab(BuildContext context) {
    return RefreshIndicator(
      color: AppColors.blue,
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 28),
        children: [
          Text('Historia dzwonków', style: Theme.of(context).textTheme.headlineLarge),
          const SizedBox(height: 4),
          Text('${widget.deviceName} · ${widget.deviceId}'),
          const SizedBox(height: 18),
          if (_events.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Brak zapisanych zdarzeń z domofonu.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else
            for (final ev in _events) ...[
              Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  leading: ev.imageUrl != null && ev.imageUrl!.isNotEmpty
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.network(
                            ev.imageUrl!,
                            width: 56,
                            height: 44,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const Icon(
                              Icons.photo_rounded,
                              color: AppColors.blue,
                            ),
                          ),
                        )
                      : const CircleAvatar(
                          backgroundColor: AppColors.mint,
                          child: Icon(
                            Icons.doorbell_rounded,
                            color: AppColors.green,
                          ),
                        ),
                  title: Text(
                    ev.eventType == 'ring'
                        ? 'Dzwonek do drzwi'
                        : 'Zdjęcie z kamery',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(_formatDateTime(ev.createdAt)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: ev.imageUrl != null && ev.imageUrl!.isNotEmpty
                      ? () => _showPhotoDialog(context, ev)
                      : null,
                ),
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }

  void _showPhotoDialog(BuildContext context, IntercomEvent ev) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 4 / 3,
              child: Image.network(ev.imageUrl!, fit: BoxFit.cover),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _formatDateTime(ev.createdAt),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Zamknij'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsTab(BuildContext context) {
    final st = _state ?? IntercomState(deviceId: widget.deviceId);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 28),
      children: [
        Text('Ustawienia', style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 5),
        Text('${widget.deviceName} · ${widget.deviceId}'),
        const SizedBox(height: 22),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Czas podglądu po dzwonku',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Jak długo kamera pozostaje wybudzona po naciśnięciu dzwonka',
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final sec in intercomWindowPresetsSec)
                      ChoiceChip(
                        label: Text('${sec ~/ 60} min'),
                        selected: st.awakeWindowSec == sec,
                        onSelected: _busy
                            ? null
                            : (_) => _patch(
                                {'awake_window_sec': sec},
                                toast: 'Ustawiono okno podglądu: ${sec ~/ 60} min.',
                              ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Column(
            children: [
              ListTile(
                onTap: () => _openShareCode(context),
                leading: const Icon(Icons.vpn_key_rounded, color: AppColors.green),
                title: const Text(
                  'Udostępnij domofon',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text('Tajny kod dostępu dla kolejnego telefonu'),
                trailing: const Icon(Icons.chevron_right_rounded),
              ),
              const Divider(height: 1),
              ListTile(
                onTap: () => _confirmRemove(context),
                leading: Icon(
                  Icons.link_off_rounded,
                  color: Theme.of(context).colorScheme.error,
                ),
                title: Text(
                  'Usuń urządzenie',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: const Text('Usunie ten domofon z listy w aplikacji'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openShareCode(BuildContext context) async {
    try {
      var dev = await widget.deviceRepository.getDevice(widget.deviceId);
      if (dev.shareCode == null || dev.shareCode!.trim().isEmpty) {
        dev = await widget.deviceRepository.regenerateShareCode(widget.deviceId);
      }
      if (!context.mounted) return;
      final code = dev.shareCode ?? '-';
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Tajny kod dostępu'),
          content: SelectableText(
            code,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 26,
              fontWeight: FontWeight.w800,
              letterSpacing: 3,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: code));
                Navigator.pop(ctx);
              },
              child: const Text('Kopiuj'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Zamknij'),
            ),
          ],
        ),
      );
    } on DeviceRepositoryException catch (err) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(err.message)),
        );
      }
    }
  }

  Future<void> _confirmRemove(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Usunąć urządzenie?'),
        content: const Text(
          'Domofon zostanie usunięty z listy urządzeń w tej aplikacji.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Usuń'),
          ),
        ],
      ),
    );
    if (ok == true) await widget.onRemoveDevice();
  }
}

String _formatDateTime(DateTime dt) {
  final d = dt.day.toString().padLeft(2, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final h = dt.hour.toString().padLeft(2, '0');
  final min = dt.minute.toString().padLeft(2, '0');
  return '$d.$m, $h:$min';
}
