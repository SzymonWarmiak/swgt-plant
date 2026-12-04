import 'package:flutter/material.dart';

import '../../models/weather_reading.dart';
import '../app_theme.dart';
import '../widgets/line_chart.dart';

enum _ChartMetric { temperature, humidity, pressure }

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, required this.readings});

  final List<WeatherReading> readings;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  _ChartMetric _metric = _ChartMetric.temperature;

  @override
  Widget build(BuildContext context) {
    if (widget.readings.isEmpty) {
      return const Center(child: Text('Brak historii pomiarów.'));
    }

    final values = switch (_metric) {
      _ChartMetric.temperature =>
        widget.readings.map((e) => e.temperature).toList(),
      _ChartMetric.humidity => widget.readings.map((e) => e.humidity).toList(),
      _ChartMetric.pressure => widget.readings.map((e) => e.pressure).toList(),
    };
    final unit = switch (_metric) {
      _ChartMetric.temperature => '°C',
      _ChartMetric.humidity => '%',
      _ChartMetric.pressure => 'hPa',
    };
    final color = switch (_metric) {
      _ChartMetric.temperature => AppColors.green,
      _ChartMetric.humidity => AppColors.blue,
      _ChartMetric.pressure => AppColors.amber,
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
                        '${values.last.toStringAsFixed(_metric == _ChartMetric.pressure ? 0 : 1)} $unit',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 3),
                      Text(_rangeLabel(firstDate, lastDate)),
                      const SizedBox(height: 24),
                      LineChart(values: values, color: color, height: 170),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(_axisLabel(firstDate)),
                          Text(_axisLabel(middleDate)),
                          Text(_axisLabel(lastDate)),
                        ],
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
  const _MetricSelector({required this.selected, required this.onSelected});

  final _ChartMetric selected;
  final ValueChanged<_ChartMetric> onSelected;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<_ChartMetric>(
      segments: const [
        ButtonSegment(value: _ChartMetric.temperature, label: Text('Temp.')),
        ButtonSegment(value: _ChartMetric.humidity, label: Text('Wilgot.')),
        ButtonSegment(value: _ChartMetric.pressure, label: Text('Ciśnienie')),
      ],
      selected: {selected},
      onSelectionChanged: (value) => onSelected(value.first),
      showSelectedIcon: false,
      style: const ButtonStyle(
        visualDensity: VisualDensity(vertical: 1),
        textStyle: WidgetStatePropertyAll(
          TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

class _ReadingRow extends StatelessWidget {
  const _ReadingRow({required this.reading, required this.showDivider});

  final WeatherReading reading;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
          child: Row(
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
                child: _SmallValue(
                  icon: Icons.thermostat_rounded,
                  color: AppColors.green,
                  text: '${reading.temperature.toStringAsFixed(1)}°',
                ),
              ),
              Expanded(
                child: _SmallValue(
                  icon: Icons.water_drop_rounded,
                  color: AppColors.blue,
                  text: '${reading.humidity.toStringAsFixed(0)}%',
                ),
              ),
              Expanded(
                child: Text(
                  reading.pressure.toStringAsFixed(0),
                  textAlign: TextAlign.end,
                  style: const TextStyle(color: AppColors.muted),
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
