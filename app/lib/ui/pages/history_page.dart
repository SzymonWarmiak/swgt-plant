import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/weather_reading.dart';
import '../app_theme.dart';
import '../widgets/line_chart.dart';

enum HistoryMetric {
  temperature,
  airHumidity,
  soilMoisture1,
  soilMoisture2,
  pressure,
}

class HistoryPage extends StatefulWidget {
  const HistoryPage({
    super.key,
    required this.readings,
    this.selectedMetric = HistoryMetric.temperature,
  });

  final List<WeatherReading> readings;
  final HistoryMetric selectedMetric;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  late HistoryMetric _metric;

  @override
  void initState() {
    super.initState();
    _metric = widget.selectedMetric;
  }

  @override
  void didUpdateWidget(covariant HistoryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedMetric != widget.selectedMetric) {
      _metric = widget.selectedMetric;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.readings.isEmpty) {
      return const Center(child: Text('Brak historii pomiarów.'));
    }

    final soil1Values = widget.readings
        .map((e) => e.soilMoisture1)
        .whereType<double>()
        .toList();
    final soil2Values = widget.readings
        .map((e) => e.soilMoisture2)
        .whereType<double>()
        .toList();
    final values = switch (_metric) {
      HistoryMetric.temperature =>
        widget.readings.map((e) => e.temperature).toList(),
      HistoryMetric.airHumidity =>
        widget.readings.map((e) => e.humidity).toList(),
      HistoryMetric.soilMoisture1 => soil1Values,
      HistoryMetric.soilMoisture2 => soil2Values,
      HistoryMetric.pressure => widget.readings.map((e) => e.pressure).toList(),
    };
    final unit = switch (_metric) {
      HistoryMetric.temperature => '°C',
      HistoryMetric.airHumidity ||
      HistoryMetric.soilMoisture1 ||
      HistoryMetric.soilMoisture2 => '%',
      HistoryMetric.pressure => 'hPa',
    };
    final axisTitle = switch (_metric) {
      HistoryMetric.temperature => 'Temperatura',
      HistoryMetric.airHumidity => 'Wilgotność powietrza',
      HistoryMetric.soilMoisture1 => 'Wilgotność gleby 1',
      HistoryMetric.soilMoisture2 => 'Wilgotność gleby 2',
      HistoryMetric.pressure => 'Ciśnienie',
    };
    final color = switch (_metric) {
      HistoryMetric.temperature => AppColors.green,
      HistoryMetric.airHumidity => AppColors.blue,
      HistoryMetric.soilMoisture1 ||
      HistoryMetric.soilMoisture2 => AppColors.green,
      HistoryMetric.pressure => AppColors.amber,
    };
    final visibleReadings = widget.readings.reversed.take(6).toList();
    final firstDate = widget.readings.first.recordedAt;
    final lastDate = widget.readings.last.recordedAt;
    final middleDate = firstDate.add(
      Duration(
        microseconds: lastDate.difference(firstDate).inMicroseconds ~/ 2,
      ),
    );

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 28),
          sliver: SliverList.list(
            children: [
              Text(
                'Historia',
                style: Theme.of(context).textTheme.headlineLarge,
              ),
              const SizedBox(height: 5),
              const Text('Ostatnie odczyty ze stacji pogodowej.'),
              const SizedBox(height: 22),
              _MetricSelector(
                selected: _metric,
                soil1Available: soil1Values.isNotEmpty,
                soil2Available: soil2Values.isNotEmpty,
                onSelected: (value) => setState(() => _metric = value),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${values.last.toStringAsFixed(_metric == HistoryMetric.pressure ? 0 : 1)} $unit',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 3),
                      Text(_rangeLabel(firstDate, lastDate)),
                      const SizedBox(height: 24),
                      _HistoryChart(
                        values: values,
                        color: color,
                        unit: unit,
                        axisTitle: axisTitle,
                        firstDate: firstDate,
                        middleDate: middleDate,
                        lastDate: lastDate,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 22),
              Text(
                'Ostatnie pomiary',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              Card(
                child: Column(
                  children: visibleReadings.asMap().entries.map((entry) {
                    return _ReadingRow(
                      reading: entry.value,
                      showDivider: entry.key != visibleReadings.length - 1,
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MetricSelector extends StatelessWidget {
  const _MetricSelector({
    required this.selected,
    required this.soil1Available,
    required this.soil2Available,
    required this.onSelected,
  });

  final HistoryMetric selected;
  final bool soil1Available;
  final bool soil2Available;
  final ValueChanged<HistoryMetric> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _MetricChip(
          label: 'Temperatura',
          selected: selected == HistoryMetric.temperature,
          onSelected: () => onSelected(HistoryMetric.temperature),
        ),
        _MetricChip(
          label: 'Wilgotność powietrza',
          selected: selected == HistoryMetric.airHumidity,
          onSelected: () => onSelected(HistoryMetric.airHumidity),
        ),
        _MetricChip(
          label: 'Wilgotność gleby 1',
          selected: selected == HistoryMetric.soilMoisture1,
          onSelected: soil1Available
              ? () => onSelected(HistoryMetric.soilMoisture1)
              : null,
        ),
        _MetricChip(
          label: 'Wilgotność gleby 2',
          selected: selected == HistoryMetric.soilMoisture2,
          onSelected: soil2Available
              ? () => onSelected(HistoryMetric.soilMoisture2)
              : null,
        ),
        _MetricChip(
          label: 'Ciśnienie',
          selected: selected == HistoryMetric.pressure,
          onSelected: () => onSelected(HistoryMetric.pressure),
        ),
      ],
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: onSelected == null ? null : (_) => onSelected!(),
      labelStyle: const TextStyle(fontWeight: FontWeight.w700),
    );
  }
}

class _HistoryChart extends StatelessWidget {
  const _HistoryChart({
    required this.values,
    required this.color,
    required this.unit,
    required this.axisTitle,
    required this.firstDate,
    required this.middleDate,
    required this.lastDate,
  });

  final List<double> values;
  final Color color;
  final String unit;
  final String axisTitle;
  final DateTime firstDate;
  final DateTime middleDate;
  final DateTime lastDate;

  @override
  Widget build(BuildContext context) {
    final minValue = values.reduce(math.min);
    final maxValue = values.reduce(math.max);
    final middleValue = (minValue + maxValue) / 2;
    final digits = unit == 'hPa' ? 0 : 1;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 18),
          child: RotatedBox(
            quarterTurns: 3,
            child: Text(
              '$axisTitle [$unit]',
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        SizedBox(
          width: 44,
          height: 170,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(maxValue.toStringAsFixed(digits)),
              Text(middleValue.toStringAsFixed(digits)),
              Text(minValue.toStringAsFixed(digits)),
            ],
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Column(
            children: [
              LineChart(
                values: values,
                color: color,
                height: 170,
                showGrid: true,
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_axisLabel(firstDate)),
                  Text(_axisLabel(middleDate)),
                  Text(_axisLabel(lastDate)),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Czas pomiaru',
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReadingRow extends StatelessWidget {
  const _ReadingRow({required this.reading, required this.showDivider});

  final WeatherReading reading;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final soilMoisture = _soilAverage(reading);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 48,
                child: Text(
                  _formatTime(reading.recordedAt),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.center,
                  runAlignment: WrapAlignment.center,
                  spacing: 18,
                  runSpacing: 10,
                  children: [
                    _SmallValue(
                      icon: Icons.thermostat_rounded,
                      color: AppColors.green,
                      text: '${reading.temperature.toStringAsFixed(1)}°C',
                    ),
                    _SmallValue(
                      icon: Icons.water_drop_rounded,
                      color: AppColors.blue,
                      text: '${reading.humidity.toStringAsFixed(0)}%',
                    ),
                    _SmallValue(
                      icon: Icons.grass_rounded,
                      color: AppColors.green,
                      text: soilMoisture == null
                          ? '-'
                          : '${soilMoisture.toStringAsFixed(0)}%',
                    ),
                    _SmallValue(
                      icon: Icons.speed_rounded,
                      color: AppColors.amber,
                      text: '${reading.pressure.toStringAsFixed(0)} hPa',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (showDivider) const Divider(height: 1, indent: 18, endIndent: 18),
      ],
    );
  }
}

class _SmallValue extends StatelessWidget {
  const _SmallValue({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 3),
        Text(
          text,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

String _formatTime(DateTime value) =>
    '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

double? _soilAverage(WeatherReading reading) {
  final values = <double>[
    if (reading.soilMoisture1 != null) reading.soilMoisture1!,
    if (reading.soilMoisture2 != null) reading.soilMoisture2!,
  ];
  if (values.isEmpty) return null;
  return values.reduce((a, b) => a + b) / values.length;
}

String _axisLabel(DateTime value) {
  final hour = value.hour.toString().padLeft(2, '0');
  final minute = value.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

String _rangeLabel(DateTime first, DateTime last) {
  final duration = last.difference(first);
  if (duration.inDays >= 1) {
    return 'Zakres: ${duration.inDays} dni';
  }
  if (duration.inHours >= 1) {
    return 'Zakres: ${duration.inHours} godz.';
  }
  return 'Zakres: ${duration.inMinutes} min';
}
