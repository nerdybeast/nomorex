import 'dart:ui' show PathMetric;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/one_rep_max_formula.dart';
import '../models/personal_best.dart';
import '../utils/progression_axis.dart';
import '../utils/progression_points.dart';

/// A lift's graph (#249): the all-time PR as a solid orange staircase that
/// only goes up, and the current max as a dashed blue one wherever it isn't
/// the PR, both running to today. Until there's a second step to draw, a
/// note says when the graph starts.
///
/// Steps are spaced by date and scaled to the lift's own min/max. The y-axis
/// labels that min, max and the midpoint between them in the user's
/// [unitPreference]; for 'both', lbs go on the left axis and kg on the right.
/// The x-axis labels years or months (see [progressionXTicks]).
class PrProgression extends StatelessWidget {
  const PrProgression({
    super.key,
    required this.entries,
    required this.formula,
    required this.unitPreference,
    required this.now,
  });

  final List<PersonalBest> entries;
  final OneRepMaxFormula formula;
  final String unitPreference;

  /// Where both lines end.
  final DateTime now;

  static const chartHeight = 152.0;

  @override
  Widget build(BuildContext context) {
    final tokens = NomorexTokens.of(context);
    final palette = tokens.palette;
    final caption = Theme.of(context).textTheme.bodySmall?.copyWith(color: palette.fg2);
    final prs = prSteps(entries);
    final current = currentMaxSteps(entries, formula);
    final today = DateTime(now.year, now.month, now.day);
    final currentLines = currentMaxLines(current, prs, today);

    final starts = [if (prs.isNotEmpty) prs.first.date, if (current.isNotEmpty) current.first.date];
    final first = starts.isEmpty ? today : starts.reduce((a, b) => a.isBefore(b) ? a : b);
    if ((prs.length < 2 && currentLines.isEmpty) || !first.isBefore(today)) {
      return Text(
        prs.isEmpty ? 'Your graph starts with your first PR.' : 'Your graph starts with your next PR.',
        key: const Key('pr_progression_hint'),
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: palette.fg3),
      );
    }

    final values = [for (final p in prs) p.kg, for (final line in currentLines) for (final p in line) p.kg];
    final minKg = values.reduce((a, b) => a < b ? a : b);
    final maxKg = values.reduce((a, b) => a > b ? a : b);
    final leftUnit = unitPreference == 'kg' ? 'kg' : 'lbs';
    final rightUnit = unitPreference == 'both' ? 'kg' : null;
    String weight(double kg) => formatAxisWeight(kg, leftUnit);

    return Semantics(
      container: true,
      label: [
        if (prs.length > 1)
          'Graph: your all-time PR went from ${weight(prs.first.kg)} to ${weight(prs.last.kg)}.'
        else if (prs.isNotEmpty)
          'Graph: your all-time PR is ${weight(prs.last.kg)}.',
        if (current.isNotEmpty) 'Your current max is ${weight(current.last.kg)}.',
      ].join(' '),
      excludeSemantics: true,
      child: Column(
        children: [
          SizedBox(
            key: const Key('pr_progression_chart'),
            height: chartHeight,
            width: double.infinity,
            child: CustomPaint(
              painter: _ProgressionChartPainter(
                prs: prs,
                currentLines: currentLines,
                first: first,
                last: today,
                minKg: minKg,
                maxKg: maxKg,
                leftUnit: leftUnit,
                rightUnit: rightUnit,
                xTicks: progressionXTicks(first, today),
                prColor: palette.primaryText,
                currentColor: palette.info,
                gridColor: palette.borderSubtle,
                labelStyle: tokens.weightXs.copyWith(color: palette.fg3),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 20,
            runSpacing: 4,
            children: [
              if (prs.isNotEmpty) _Legend(label: 'All-time PR', color: palette.primaryText, style: caption),
              if (currentLines.isNotEmpty)
                _Legend(label: 'Current max', color: palette.info, dashed: true, style: caption),
            ],
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.label, required this.color, required this.style, this.dashed = false});

  final String label;
  final Color color;
  final TextStyle? style;
  final bool dashed;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: 20, height: 2, child: CustomPaint(painter: _LegendPainter(color, dashed))),
          const SizedBox(width: 6),
          Text(label, style: style),
        ],
      );
}

class _LegendPainter extends CustomPainter {
  const _LegendPainter(this.color, this.dashed);
  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height / 2)
      ..lineTo(size.width, size.height / 2);
    canvas.drawPath(dashed ? dashPath(path) : path, linePaint(color));
  }

  @override
  bool shouldRepaint(_LegendPainter old) => old.color != color || old.dashed != dashed;
}

/// The stroke both lines share.
Paint linePaint(Color color, {double width = 2}) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeJoin = StrokeJoin.round;

/// [source] cut into dashes: how a current max line is told from a PR line
/// without color.
Path dashPath(Path source, {double dash = 4, double gap = 3}) {
  final out = Path();
  for (final PathMetric metric in source.computeMetrics()) {
    for (var at = 0.0; at < metric.length; at += dash + gap) {
      out.addPath(metric.extractPath(at, at + dash), Offset.zero);
    }
  }
  return out;
}

class _ProgressionChartPainter extends CustomPainter {
  _ProgressionChartPainter({
    required this.prs,
    required this.currentLines,
    required this.first,
    required this.last,
    required this.minKg,
    required this.maxKg,
    required this.leftUnit,
    required this.rightUnit,
    required this.xTicks,
    required this.prColor,
    required this.currentColor,
    required this.gridColor,
    required this.labelStyle,
  });

  final List<ProgressionPoint> prs;
  final List<List<ProgressionPoint>> currentLines;
  final DateTime first;
  final DateTime last;
  final double minKg;
  final double maxKg;
  final String leftUnit;
  final String? rightUnit;
  final List<AxisTick> xTicks;
  final Color prColor;
  final Color currentColor;
  final Color gridColor;
  final TextStyle labelStyle;

  static const _dotRadius = 3.5;
  static const _latestDotRadius = 4.0;
  static const _axisGap = 6.0;

  TextPainter _label(String text) => TextPainter(
        text: TextSpan(text: text, style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final flat = maxKg == minKg;

    // Y labels top to bottom: max, midpoint, min — three gridlines so the
    // middle of the chart has a reference too. Just one, centred, when every
    // step is the same weight.
    final midKg = (minKg + maxKg) / 2;
    List<TextPainter> yLabels(String unit) => [
          _label(formatAxisWeight(maxKg, unit)),
          if (!flat) ...[
            _label(formatAxisWeight(midKg, unit)),
            _label(formatAxisWeight(minKg, unit)),
          ],
        ];
    final left = yLabels(leftUnit);
    final right = rightUnit == null ? const <TextPainter>[] : yLabels(rightUnit!);
    double widest(List<TextPainter> ls) => ls.fold(0, (w, l) => l.width > w ? l.width : w);

    final xLabelHeight = _label('0').height;
    final plot = Rect.fromLTRB(
      widest(left) + _axisGap + _latestDotRadius,
      _latestDotRadius + xLabelHeight / 2,
      size.width - (right.isEmpty ? 0 : widest(right) + _axisGap) - _latestDotRadius,
      size.height - xLabelHeight - _axisGap - _latestDotRadius,
    );
    if (plot.width <= 0 || plot.height <= 0) return;

    final firstMs = first.millisecondsSinceEpoch;
    final spanMs = last.millisecondsSinceEpoch - firstMs;
    double xForDate(DateTime d) => spanMs <= 0
        ? plot.center.dx
        : plot.left + ((d.millisecondsSinceEpoch - firstMs) / spanMs).clamp(0.0, 1.0) * plot.width;
    double yForKg(double kg) =>
        flat ? plot.center.dy : plot.bottom - (kg - minKg) / (maxKg - minKg) * plot.height;
    Offset at(ProgressionPoint p) => Offset(xForDate(p.date), yForKg(p.kg));

    // Gridlines at the labelled weights.
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    final gridYs = flat ? [plot.center.dy] : [plot.top, plot.center.dy, plot.bottom];
    for (final y in gridYs) {
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
    }

    // Y-axis labels, vertically centred on their gridlines.
    for (var i = 0; i < left.length; i++) {
      left[i].paint(canvas, Offset(0, gridYs[i] - left[i].height / 2));
    }
    for (var i = 0; i < right.length; i++) {
      right[i].paint(canvas, Offset(size.width - right[i].width, gridYs[i] - right[i].height / 2));
    }

    // X-axis labels, centred under their date but kept inside the plot's
    // horizontal extent so an edge tick doesn't run off the card. One that
    // would touch the label before it is left out.
    final xLabelTop = size.height - xLabelHeight;
    var labelledTo = double.negativeInfinity;
    for (final tick in xTicks) {
      final l = _label(tick.label);
      final x = (xForDate(tick.date) - l.width / 2)
          .clamp(plot.left - _latestDotRadius, plot.right + _latestDotRadius - l.width);
      if (x < labelledTo + _axisGap) continue;
      l.paint(canvas, Offset(x, xLabelTop));
      labelledTo = x + l.width;
    }

    // The current max first, so the PR's line stays whole where they meet.
    for (final line in currentLines) {
      final path = Path()..moveTo(at(line.first).dx, at(line.first).dy);
      for (final p in line.skip(1)) {
        path.lineTo(at(p).dx, at(p).dy);
      }
      canvas.drawPath(dashPath(path), linePaint(currentColor));
    }

    if (prs.isNotEmpty) {
      final path = Path()..moveTo(at(prs.first).dx, at(prs.first).dy);
      for (var i = 1; i < prs.length; i++) {
        path
          ..lineTo(at(prs[i]).dx, at(prs[i - 1]).dy)
          ..lineTo(at(prs[i]).dx, at(prs[i]).dy);
      }
      path.lineTo(plot.right, yForKg(prs.last.kg));
      canvas.drawPath(path, linePaint(prColor));
      final dot = Paint()..color = prColor;
      for (final p in prs) {
        canvas.drawCircle(at(p), _dotRadius, dot);
      }
    }

    // Where the current max is today, when it isn't the PR.
    if (currentLines.isNotEmpty && currentLines.last.last.date == last) {
      canvas.drawCircle(at(currentLines.last.last), _latestDotRadius, Paint()..color = currentColor);
    }
  }

  @override
  bool shouldRepaint(_ProgressionChartPainter old) =>
      old.leftUnit != leftUnit ||
      old.rightUnit != rightUnit ||
      old.prColor != prColor ||
      old.currentColor != currentColor ||
      old.gridColor != gridColor ||
      old.labelStyle != labelStyle ||
      old.last != last ||
      !listEquals(old.prs, prs) ||
      old.currentLines.length != currentLines.length ||
      [for (final (i, l) in currentLines.indexed) listEquals(old.currentLines[i], l)].contains(false) ||
      !listEquals(old.xTicks, xTicks);
}
