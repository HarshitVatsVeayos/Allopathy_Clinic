// File: lib/features/dashboard/presentation/dashboard_charts.dart
// Purpose: Custom-painted Doctor Dashboard charts (clamped >= 0 visits trend, signed +/- net collections bars, partial period marking, theme-safe).

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/veayos_theme.dart';
import '../../../core/theme/veayos_tokens.dart';
import '../../../core/theme/veayos_typography.dart';
import '../../admin/domain/onboarding_models.dart';

/// Formats integer paise cleanly as `₹3150` or `-₹100` (with `.XX` when non-zero paise exist).
String formatNetRupees(int paise) {
  final sign = paise < 0 ? '-' : '';
  final abs = paise.abs();
  final whole = abs ~/ 100;
  final rem = abs % 100;
  if (rem == 0) return '$sign₹$whole';
  return '$sign₹$whole.${rem.toString().padLeft(2, '0')}';
}

/// Visits trend line + area chart that strictly never curves below zero and marks current partial period with `*`.
class VisitsTrendChart extends StatelessWidget {
  /// Creates a [VisitsTrendChart].
  const VisitsTrendChart({
    super.key,
    required this.title,
    required this.buckets,
  });

  final String title;
  final List<DashboardBucketModel> buckets;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final active = buckets.where((b) => !b.isFuture).toList();
    final hasAnyData = buckets.any((b) => b.visitsCount > 0);

    return Container(
      padding: const EdgeInsets.all(VeayosSpace.s4),
      decoration: BoxDecoration(
        color: c.surfaceDefault,
        borderRadius: BorderRadius.circular(VeayosRadius.lg),
        border: Border.all(color: c.borderDefault),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: VeayosSpace.s2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                title,
                style: VeayosTypography.headingH4.copyWith(
                  color: c.textPrimary,
                ),
              ),
              Text(
                '(* = partial current period)',
                style: VeayosTypography.caption.copyWith(
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s3),
          if (buckets.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: VeayosSpace.s4),
              child: Text(
                'No visit intervals available.',
                style: VeayosTypography.bodySmall.copyWith(
                  color: c.textSecondary,
                ),
              ),
            )
          else ...[
            SizedBox(
              height: 190,
              width: double.infinity,
              child: CustomPaint(
                painter: _VisitsPainter(
                  buckets: buckets,
                  lineColor: c.textAccent,
                  fillColor: c.textAccent.withValues(alpha: 0.16),
                  gridColor: c.borderDefault,
                  labelColor: c.textSecondary,
                  textDirection: Directionality.of(context),
                ),
              ),
            ),
            const SizedBox(height: VeayosSpace.s3),
            Wrap(
              spacing: VeayosSpace.s2,
              runSpacing: VeayosSpace.s2,
              children: [
                for (final b in active)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: VeayosSpace.s3,
                      vertical: VeayosSpace.s1,
                    ),
                    decoration: BoxDecoration(
                      color: c.surfaceSunken,
                      borderRadius: BorderRadius.circular(VeayosRadius.md),
                      border: Border.all(color: c.borderDefault),
                    ),
                    child: Text(
                      '${b.label}${b.isPartial ? '*' : ''}: ${b.visitsCount}',
                      style: VeayosTypography.caption.copyWith(
                        color: c.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
            if (!hasAnyData) ...[
              const SizedBox(height: VeayosSpace.s2),
              Text(
                'No visits recorded in this period.',
                style: VeayosTypography.caption.copyWith(
                  color: c.textSecondary,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _VisitsPainter extends CustomPainter {
  _VisitsPainter({
    required this.buckets,
    required this.lineColor,
    required this.fillColor,
    required this.gridColor,
    required this.labelColor,
    required this.textDirection,
  });

  final List<DashboardBucketModel> buckets;
  final Color lineColor;
  final Color fillColor;
  final Color gridColor;
  final Color labelColor;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    if (buckets.isEmpty) return;
    const leftPad = 38.0;
    const rightPad = 14.0;
    const topPad = 12.0;
    const bottomPad = 24.0;
    final chartW = math.max(10.0, size.width - leftPad - rightPad);
    final chartH = math.max(10.0, size.height - topPad - bottomPad);
    final maxVal = math.max(
      4,
      buckets.fold<int>(0, (m, b) => math.max(m, b.visitsCount)),
    );

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (int i = 0; i <= 3; i++) {
      final frac = i / 3.0;
      final y = topPad + chartH * (1.0 - frac);
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(leftPad + chartW, y),
        gridPaint,
      );
      final tickVal = (maxVal * frac).round();
      _drawText(canvas, '$tickVal', Offset(2, y - 7), 32, TextAlign.right);
    }

    final n = buckets.length;
    final step = n > 1 ? chartW / (n - 1) : 0.0;
    final baselineY = topPad + chartH;

    final pts = <Offset>[];
    for (int i = 0; i < n; i++) {
      final b = buckets[i];
      final x = n > 1 ? leftPad + i * step : leftPad + chartW / 2;
      final xLbl = '${b.label}${b.isPartial ? '*' : ''}';
      _drawText(
        canvas,
        xLbl,
        Offset(x - 22, baselineY + 6),
        44,
        TextAlign.center,
      );
      if (b.isFuture) continue;
      final val = math.max(0, b.visitsCount);
      final y = (baselineY - (val / maxVal) * chartH).clamp(topPad, baselineY);
      pts.add(Offset(x, y));
    }

    if (pts.isEmpty) return;

    // Clamped linear segments ensure the path NEVER curves below zero baselineY.
    final areaPath = Path()..moveTo(pts.first.dx, baselineY);
    for (final p in pts) {
      areaPath.lineTo(p.dx, p.dy);
    }
    areaPath
      ..lineTo(pts.last.dx, baselineY)
      ..close();
    canvas.drawPath(areaPath, Paint()..color = fillColor);

    final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (int i = 1; i < pts.length; i++) {
      linePath.lineTo(pts[i].dx, pts[i].dy);
    }
    canvas.drawPath(
      linePath,
      Paint()
        ..color = lineColor
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );

    final dotPaint = Paint()..color = lineColor;
    for (final p in pts) {
      canvas.drawCircle(p, 3.6, dotPaint);
    }
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset offset,
    double width,
    TextAlign align,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: labelColor, fontSize: 10),
      ),
      textAlign: align,
      textDirection: textDirection,
      maxLines: 1,
    )..layout(minWidth: width, maxWidth: width);
    tp.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _VisitsPainter old) =>
      old.buckets != buckets || old.lineColor != lineColor;
}

/// Net collections bar chart rendering both positive and negative net collections cleanly.
class CollectionsBarChart extends StatelessWidget {
  /// Creates a [CollectionsBarChart].
  const CollectionsBarChart({
    super.key,
    required this.title,
    required this.buckets,
  });

  final String title;
  final List<DashboardBucketModel> buckets;

  @override
  Widget build(BuildContext context) {
    final c = context.veayosColors;
    final hasNonZero = buckets.any((b) => b.netPaise != 0);

    return Container(
      padding: const EdgeInsets.all(VeayosSpace.s4),
      decoration: BoxDecoration(
        color: c.surfaceDefault,
        borderRadius: BorderRadius.circular(VeayosRadius.lg),
        border: Border.all(color: c.borderDefault),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: VeayosSpace.s2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                title,
                style: VeayosTypography.headingH4.copyWith(
                  color: c.textPrimary,
                ),
              ),
              Text(
                '(* = partial current period)',
                style: VeayosTypography.caption.copyWith(
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: VeayosSpace.s3),
          if (buckets.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: VeayosSpace.s4),
              child: Text(
                'No collection intervals available.',
                style: VeayosTypography.bodySmall.copyWith(
                  color: c.textSecondary,
                ),
              ),
            )
          else ...[
            SizedBox(
              height: 190,
              width: double.infinity,
              child: CustomPaint(
                painter: _CollectionsBarPainter(
                  buckets: buckets,
                  posColor: c.textAccent,
                  negColor: c.actionCritical,
                  gridColor: c.borderDefault,
                  labelColor: c.textSecondary,
                  textDirection: Directionality.of(context),
                ),
              ),
            ),
            if (!hasNonZero) ...[
              const SizedBox(height: VeayosSpace.s2),
              Text(
                'No collections or refunds recorded in this period.',
                style: VeayosTypography.caption.copyWith(
                  color: c.textSecondary,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _CollectionsBarPainter extends CustomPainter {
  _CollectionsBarPainter({
    required this.buckets,
    required this.posColor,
    required this.negColor,
    required this.gridColor,
    required this.labelColor,
    required this.textDirection,
  });

  final List<DashboardBucketModel> buckets;
  final Color posColor;
  final Color negColor;
  final Color gridColor;
  final Color labelColor;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    if (buckets.isEmpty) return;
    const leftPad = 52.0;
    const rightPad = 14.0;
    const topPad = 12.0;
    const bottomPad = 24.0;
    final chartW = math.max(10.0, size.width - leftPad - rightPad);
    final chartH = math.max(10.0, size.height - topPad - bottomPad);

    int minPaise = 0;
    int maxPaise = 10000; // ₹100 minimum ceiling when zero
    bool seenMax = false;
    for (final b in buckets) {
      if (b.netPaise < minPaise) minPaise = b.netPaise;
      if (!seenMax || b.netPaise > maxPaise) {
        maxPaise = math.max(maxPaise, b.netPaise);
        seenMax = true;
      }
    }
    final span = math.max(1, maxPaise - minPaise);
    final zeroY = topPad + (maxPaise / span) * chartH;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(leftPad, topPad),
      Offset(leftPad + chartW, topPad),
      gridPaint,
    );
    _drawText(
      canvas,
      formatNetRupees(maxPaise),
      const Offset(2, topPad - 6),
      46,
      TextAlign.right,
    );
    canvas.drawLine(
      Offset(leftPad, zeroY),
      Offset(leftPad + chartW, zeroY),
      Paint()
        ..color = gridColor
        ..strokeWidth = 1.4,
    );
    _drawText(canvas, '₹0', Offset(2, zeroY - 6), 46, TextAlign.right);
    if (minPaise < 0) {
      final minY = topPad + chartH;
      canvas.drawLine(
        Offset(leftPad, minY),
        Offset(leftPad + chartW, minY),
        gridPaint,
      );
      _drawText(
        canvas,
        formatNetRupees(minPaise),
        Offset(2, minY - 6),
        46,
        TextAlign.right,
      );
    }

    final n = buckets.length;
    final slotW = chartW / n;
    final barW = math.min(24.0, slotW * 0.42);
    for (int i = 0; i < n; i++) {
      final b = buckets[i];
      final cx = leftPad + slotW * i + slotW / 2;
      _drawText(
        canvas,
        '${b.label}${b.isPartial ? '*' : ''}',
        Offset(cx - 24, topPad + chartH + 6),
        48,
        TextAlign.center,
      );
      if (b.isFuture || b.netPaise == 0) continue;

      final barY = topPad + ((maxPaise - b.netPaise) / span) * chartH;
      final rect = Rect.fromLTRB(
        cx - barW / 2,
        math.min(zeroY, barY),
        cx + barW / 2,
        math.max(zeroY, barY),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        Paint()..color = b.netPaise >= 0 ? posColor : negColor,
      );
    }
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset offset,
    double width,
    TextAlign align,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: labelColor, fontSize: 10),
      ),
      textAlign: align,
      textDirection: textDirection,
      maxLines: 1,
    )..layout(minWidth: width, maxWidth: width);
    tp.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _CollectionsBarPainter old) =>
      old.buckets != buckets || old.posColor != posColor;
}
