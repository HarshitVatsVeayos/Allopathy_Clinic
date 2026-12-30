// File: lib/core/widgets/veayos_trend_chart.dart
// Purpose: Lightweight offline trend chart widget for vitals and lab values using VEAYOS tokens.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/veayos_theme.dart';
import '../theme/veayos_tokens.dart';
import '../theme/veayos_typography.dart';

/// Draws a simple line trend chart for numeric clinical measurements.
class VeayosTrendChart extends StatelessWidget {
  /// Creates a [VeayosTrendChart].
  const VeayosTrendChart({
    super.key,
    required this.title,
    required this.unit,
    required this.values,
  });

  final String title;
  final String unit;
  final List<double> values;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    return Container(
      padding: const EdgeInsets.all(VeayosSpace.s3),
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: BorderRadius.circular(VeayosRadius.md),
        border: Border.all(
          color: c.borderDefault,
          width: VeayosStroke.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: VeayosTypography.label.copyWith(
                    color: c.textSecondary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (values.isNotEmpty) ...[
                const SizedBox(width: VeayosSpace.s2),
                Text(
                  '${values.last.toStringAsFixed(1)} $unit',
                  style: VeayosTypography.dataSmall.copyWith(
                    color: c.textPrimary,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: VeayosSpace.s2),
          SizedBox(
            height: 64,
            width: double.infinity,
            child: values.length < 2
                ? Center(
                    child: Text(
                      values.isEmpty ? 'No data' : 'Need 2+ readings for trend',
                      style: VeayosTypography.caption.copyWith(
                        color: c.textTertiary,
                      ),
                    ),
                  )
                : CustomPaint(
                    painter: _SparklinePainter(
                      values: values,
                      lineColor: c.actionPrimary,
                      dotColor: c.textAccent,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter({
    required this.values,
    required this.lineColor,
    required this.dotColor,
  });

  final List<double> values;
  final Color lineColor;
  final Color dotColor;

  @override
  void paint(Canvas canvas, Size size) {
    final minVal = values.reduce(math.min);
    final maxVal = values.reduce(math.max);
    final range = (maxVal - minVal).abs() < 0.01 ? 1.0 : (maxVal - minVal);
    const pad = 6.0;
    final usableW = size.width - pad * 2;
    final usableH = size.height - pad * 2;

    final path = Path();
    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = pad + (i / (values.length - 1)) * usableW;
      final norm = (values[i] - minVal) / range;
      final y = pad + (1 - norm) * usableH;
      final pt = Offset(x, y);
      points.add(pt);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }

    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = VeayosStroke.emphasis
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, linePaint);

    final dotPaint = Paint()..color = dotColor;
    for (final pt in points) {
      canvas.drawCircle(pt, 3.5, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.lineColor != lineColor;
}
