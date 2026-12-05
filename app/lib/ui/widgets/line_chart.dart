import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class LineChart extends StatelessWidget {
  const LineChart({
    super.key,
    required this.values,
    required this.color,
    this.height = 120,
    this.fill = true,
    this.showGrid = false,
  });

  final List<double> values;
  final Color color;
  final double height;
  final bool fill;
  final bool showGrid;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: height,
      child: CustomPaint(
        painter: _LineChartPainter(
          values: values,
          color: color,
          fill: fill,
          showGrid: showGrid,
        ),
      ),
    );
  }
}

class _LineChartPainter extends CustomPainter {
  _LineChartPainter({
    required this.values,
    required this.color,
    required this.fill,
    required this.showGrid,
  });

  final List<double> values;
  final Color color;
  final bool fill;
  final bool showGrid;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    if (showGrid) {
      final gridPaint = Paint()
        ..color = color.withValues(alpha: 0.14)
        ..strokeWidth = 1;
      for (final fraction in [0.0, 0.5, 1.0]) {
        final y = 8 + fraction * (size.height - 18);
        canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
      }
    }
    if (values.length == 1) {
      final point = Offset(size.width / 2, size.height / 2);
      canvas.drawCircle(point, 6, Paint()..color = Colors.white);
      canvas.drawCircle(point, 4, Paint()..color = color);
      return;
    }
    final minValue = values.reduce(math.min);
    final maxValue = values.reduce(math.max);
    final range = math.max(maxValue - minValue, 1.0);
    final path = Path();

    for (var index = 0; index < values.length; index++) {
      final x = index * size.width / (values.length - 1);
      final normalized = (values[index] - minValue) / range;
      final y = size.height - 8 - normalized * (size.height - 18);
      if (index == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    if (fill) {
      final fillPath = Path.from(path)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(
        fillPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0)],
          ).createShader(Offset.zero & size),
      );
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    final lastY =
        size.height -
        8 -
        ((values.last - minValue) / range) * (size.height - 18);
    canvas.drawCircle(
      Offset(size.width, lastY),
      4,
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(Offset(size.width, lastY), 2.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _LineChartPainter oldDelegate) {
    return !listEquals(oldDelegate.values, values) ||
        oldDelegate.color != color ||
        oldDelegate.fill != fill ||
        oldDelegate.showGrid != showGrid;
  }
}
