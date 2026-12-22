import 'package:flutter/material.dart';

import '../../models/device_config.dart';
import '../../models/weather_reading.dart';
import '../app_theme.dart';
import '../widgets/line_chart.dart';
import 'history_page.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({
    super.key,
    required this.readings,
    required this.deviceName,
    required this.deviceId,
    required this.onRefresh,
    required this.darkMode,
    required this.onThemeChanged,
    required this.onOpenHistory,
    this.sleepIntervalMin = 30,
    this.onBackToHub,
  });

  final List<WeatherReading> readings;
  final String deviceName;
  final String deviceId;
  final Future<void> Function() onRefresh;
  final bool darkMode;
  final ValueChanged<bool> onThemeChanged;
  final ValueChanged<HistoryMetric> onOpenHistory;
  final int sleepIntervalMin;
  final VoidCallback? onBackToHub;

  @override
  Widget build(BuildContext context) {
    if (readings.isEmpty) {
      return const Center(child: Text('Brak pomiarów do wyświetlenia.'));
    }

    final latest = readings.last;
    final previous = readings.length > 1 ? readings[readings.length - 2] : null;
    return RefreshIndicator(
      color: AppColors.green,
      onRefresh: onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
            sliver: SliverList.list(
              children: [
                _Header(
                  deviceName: deviceName,
                  onRefresh: onRefresh,
                  darkMode: darkMode,
                  onThemeChanged: onThemeChanged,
                  onBackToHub: onBackToHub,
                ),
                const SizedBox(height: 22),
                _HeroCard(
                  reading: latest,
                  sleepIntervalMin: sleepIntervalMin,
                  onTap: () => onOpenHistory(HistoryMetric.temperature),
                ),
                if (latest.waterLevelOk != null) ...[
                  const SizedBox(height: 14),
                  _WaterLevelCard(ok: latest.waterLevelOk!),
                ],
                const SizedBox(height: 18),
                _ResponsiveCards(
                  cards: [
                    _MetricCard(
                      label: 'Temperatura',
                      value: '${latest.temperature.toStringAsFixed(1)}°C',
                      helper: 'Aktualna',
                      icon: Icons.thermostat_rounded,
                      color: AppColors.green,
                      values: readings.map((e) => e.temperature).toList(),
                      onTap: () => onOpenHistory(HistoryMetric.temperature),
                    ),
                    _MetricCard(
                      label: 'Wilgotność powietrza',
                      value: '${latest.humidity.toStringAsFixed(0)}%',
                      helper: _humidityLabel(latest.humidity),
                      icon: Icons.water_drop_rounded,
                      color: AppColors.blue,
                      values: readings.map((e) => e.humidity).toList(),
                      onTap: () => onOpenHistory(HistoryMetric.airHumidity),
                    ),
                    _MetricCard(
                      label: 'Ciśnienie',
                      value: latest.pressure.toStringAsFixed(0),
                      unit: 'hPa',
                      helper: _pressureLabel(latest, previous),
                      icon: Icons.speed_rounded,
                      color: AppColors.amber,
                      values: readings.map((e) => e.pressure).toList(),
                      onTap: () => onOpenHistory(HistoryMetric.pressure),
                    ),
                  ],
                ),
                if (latest.soilMoisture1 != null ||
                    latest.soilMoisture2 != null) ...[
                  const SizedBox(height: 18),
                  Text(
                    'Wilgotność gleby',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  _ResponsiveCards(
                    cards: [
                      if (latest.soilMoisture1 != null)
                        _MetricCard(
                          label: 'Czujnik gleby 1',
                          value: '${latest.soilMoisture1!.toStringAsFixed(0)}%',
                          helper: _soilLabel(latest.soilMoisture1!),
                          icon: Icons.grass_rounded,
                          color: AppColors.green,
                          values: readings
                              .map((e) => e.soilMoisture1)
                              .whereType<double>()
                              .toList(),
                          onTap: () =>
                              onOpenHistory(HistoryMetric.soilMoisture1),
                        ),
                      if (latest.soilMoisture2 != null)
                        _MetricCard(
                          label: 'Czujnik gleby 2',
                          value: '${latest.soilMoisture2!.toStringAsFixed(0)}%',
                          helper: _soilLabel(latest.soilMoisture2!),
                          icon: Icons.grass_rounded,
                          color: AppColors.green,
                          values: readings
                              .map((e) => e.soilMoisture2)
                              .whereType<double>()
                              .toList(),
                          onTap: () =>
                              onOpenHistory(HistoryMetric.soilMoisture2),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 18),
                _StatusCard(
                  reading: latest,
                  deviceName: deviceName,
                  deviceId: deviceId,
                  sleepIntervalMin: sleepIntervalMin,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.deviceName,
    required this.onRefresh,
    required this.darkMode,
    required this.onThemeChanged,
    this.onBackToHub,
  });

  final String deviceName;
  final Future<void> Function() onRefresh;
  final bool darkMode;
  final ValueChanged<bool> onThemeChanged;
  final VoidCallback? onBackToHub;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        if (onBackToHub != null) ...[
          IconButton.filledTonal(
            onPressed: onBackToHub,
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
                'Dzień dobry!',
                style: Theme.of(context).textTheme.headlineLarge,
              ),
              const SizedBox(height: 4),
              Text('$deviceName · warunki wokół Twojej stacji.'),
            ],
          ),
        ),
        IconButton.filledTonal(
          onPressed: () => onThemeChanged(!darkMode),
          tooltip: darkMode ? 'Włącz jasny motyw' : 'Włącz ciemny motyw',
          icon: Icon(
            darkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          onPressed: onRefresh,
          tooltip: 'Odśwież dane',
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.reading,
    required this.sleepIntervalMin,
    required this.onTap,
  });

  final WeatherReading reading;
  final int sleepIntervalMin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final online =
        DateTime.now().difference(reading.recordedAt) <=
        onlineWindowDuration(sleepIntervalMin);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(30),
      child: Container(
        height: 260,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: online
                ? const [Color(0xFF2E8068), Color(0xFF174C3E)]
                : const [Color(0xFF687A74), Color(0xFF35433E)],
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.greenDark.withValues(alpha: 0.18),
              blurRadius: 30,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Stack(
          children: [
            const Positioned(
              right: -18,
              top: -22,
              child: Icon(
                Icons.eco_rounded,
                size: 160,
                color: Color(0x1AFFFFFF),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: online
                            ? const Color(0xFF8FE2AF)
                            : Colors.orangeAccent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      online ? 'STACJA ONLINE' : 'STACJA OFFLINE',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                const Text(
                  'Temperatura',
                  style: TextStyle(color: Colors.white70),
                ),
                Text(
                  '${reading.temperature.toStringAsFixed(1)}°',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 66,
                    height: 1,
                    fontWeight: FontWeight.w300,
                    letterSpacing: -3,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Icon(
                      Icons.schedule_rounded,
                      size: 17,
                      color: Colors.white70,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Ostatni pomiar: ${_dateTime(reading.recordedAt)}',
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ResponsiveCards extends StatelessWidget {
  const _ResponsiveCards({required this.cards});

  final List<Widget> cards;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 620;
        if (wide && cards.length > 1) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var index = 0; index < cards.length; index++) ...[
                if (index > 0) const SizedBox(width: 14),
                Expanded(child: cards[index]),
              ],
            ],
          );
        }
        return Column(
          children: [
            for (var index = 0; index < cards.length; index++) ...[
              if (index > 0) const SizedBox(height: 14),
              cards[index],
            ],
          ],
        );
      },
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.helper,
    required this.icon,
    required this.color,
    required this.values,
    required this.onTap,
    this.unit,
  });

  final String label;
  final String value;
  final String? unit;
  final String helper;
  final IconData icon;
  final Color color;
  final List<double> values;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(icon, color: color, size: 21),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 14,
                  runSpacing: 8,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          value,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                            fontSize: 32,
                            height: 1,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                          ),
                        ),
                        if (unit != null) ...[
                          const SizedBox(width: 5),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Text(unit!),
                          ),
                        ],
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.mint,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        helper,
                        style: const TextStyle(
                          color: AppColors.greenDark,
                          fontWeight: FontWeight.w700,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              LineChart(values: values, color: color, height: 58),
            ],
          ),
        ),
      ),
    );
  }
}

class _WaterLevelCard extends StatelessWidget {
  const _WaterLevelCard({required this.ok});

  final bool ok;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final foreground = ok ? Colors.white : colorScheme.onErrorContainer;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: ok ? null : colorScheme.errorContainer,
        gradient: ok
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF3B9278), Color(0xFF236650)],
              )
            : null,
        boxShadow: ok
            ? [
                BoxShadow(
                  color: AppColors.greenDark.withValues(alpha: 0.16),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: ListTile(
        leading: Icon(
          ok ? Icons.water_drop_rounded : Icons.water_drop_outlined,
          color: ok ? Colors.white : colorScheme.error,
        ),
        title: Text(
          ok ? 'Poziom wody prawidłowy' : 'Brak wody w zbiorniku',
          style: TextStyle(color: foreground, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          ok
              ? 'Pływak zezwala na uruchomienie pompki.'
              : 'Uzupełnij wodę przed uruchomieniem pompki.',
          style: TextStyle(color: foreground.withValues(alpha: 0.82)),
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.reading,
    required this.deviceName,
    required this.deviceId,
    required this.sleepIntervalMin,
  });

  final WeatherReading reading;
  final String deviceName;
  final String deviceId;
  final int sleepIntervalMin;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            const CircleAvatar(
              radius: 24,
              backgroundColor: AppColors.mint,
              child: Icon(Icons.sensors_rounded, color: AppColors.green),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$deviceName · $deviceId',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _nextMeasurementLabel(reading.recordedAt, sleepIntervalMin),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _humidityLabel(double humidity) {
  if (humidity < 40) return 'Za sucho';
  if (humidity <= 60) return 'Komfortowo';
  return 'Wilgotno';
}

String _soilLabel(double moisture) {
  if (moisture < 30) return 'Sucha';
  if (moisture < 70) return 'Odpowiednia';
  return 'Mokra';
}

String _pressureLabel(WeatherReading latest, WeatherReading? previous) {
  if (previous == null) return 'Pierwszy odczyt';
  final difference = latest.pressure - previous.pressure;
  if (difference.abs() < 0.5) return 'Stabilne';
  return difference > 0 ? 'Rośnie' : 'Spada';
}

String _nextMeasurementLabel(DateTime lastMeasurement, int sleepIntervalMin) {
  final remaining = lastMeasurement
      .add(Duration(minutes: sleepIntervalMin))
      .difference(DateTime.now());
  if (remaining.isNegative) return 'Oczekiwanie na kolejny pomiar';
  if (remaining.inMinutes < 1) return 'Następny pomiar za mniej niż minutę';
  if (remaining.inMinutes >= 60) {
    final hours = remaining.inHours;
    final mins = remaining.inMinutes % 60;
    if (mins == 0) return 'Następny pomiar za około $hours godz.';
    return 'Następny pomiar za około $hours godz. $mins min';
  }
  return 'Następny pomiar za około ${remaining.inMinutes} min';
}

String _dateTime(DateTime value) {
  final day = value.day.toString().padLeft(2, '0');
  final month = value.month.toString().padLeft(2, '0');
  final hour = value.hour.toString().padLeft(2, '0');
  final minute = value.minute.toString().padLeft(2, '0');
  return '$day.$month, $hour:$minute';
}
