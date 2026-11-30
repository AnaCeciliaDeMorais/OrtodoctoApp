import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'dashboard_data.dart';

/// Pedaço de uma barra (barras empilhadas têm vários).
class ChartSegment {
  const ChartSegment(this.value, this.color);
  final double value;
  final Color color;
}

/// Uma barra. Com um só pedaço, o valor pode ser negativo (barra para baixo).
class ChartBar {
  const ChartBar(this.segments);
  ChartBar.single(double value, Color color) : segments = [ChartSegment(value, color)];
  final List<ChartSegment> segments;
  double get total => segments.fold(0, (a, s) => a + s.value);
}

/// Um ponto do eixo X (ex.: um mês) com uma ou mais barras lado a lado.
class ChartGroup {
  const ChartGroup(this.label, this.bars);
  final String label;
  final List<ChartBar> bars;
}

/// Gráfico de barras simples (agrupadas e/ou empilhadas). Toque escolhe o grupo.
class BarChart extends StatelessWidget {
  const BarChart({
    super.key,
    required this.groups,
    required this.formatY,
    this.height = 220,
    this.selected,
    this.onSelect,
  });

  final List<ChartGroup> groups;
  final String Function(double) formatY;
  final double height;
  final int? selected;
  final ValueChanged<int>? onSelect;

  static const _leftPad = 64.0;
  static const _minGroupWidth = 34.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme.labelSmall!;
    return LayoutBuilder(builder: (context, c) {
      final perBar = groups.fold<int>(1, (a, g) => math.max(a, g.bars.length));
      final minW = _leftPad + groups.length * math.max(_minGroupWidth, perBar * 12.0 + 10);
      final width = math.max(c.maxWidth, minW);
      final chart = GestureDetector(
        onTapUp: onSelect == null || groups.isEmpty
            ? null
            : (d) {
                final gw = (width - _leftPad) / groups.length;
                final i = ((d.localPosition.dx - _leftPad) / gw).floor();
                if (i >= 0 && i < groups.length) onSelect!(i);
              },
        child: CustomPaint(
          size: Size(width, height),
          painter: _BarPainter(
            groups: groups,
            formatY: formatY,
            selected: selected,
            grid: scheme.outlineVariant,
            axis: scheme.outline,
            highlight: scheme.primary.withValues(alpha: 0.10),
            labelStyle: text.copyWith(color: scheme.onSurfaceVariant),
            selectedLabelStyle: text.copyWith(color: scheme.onSurface, fontWeight: FontWeight.bold),
            leftPad: _leftPad,
          ),
        ),
      );
      if (width <= c.maxWidth) return chart;
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        reverse: true, // começa mostrando os meses mais recentes
        child: chart,
      );
    });
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter({
    required this.groups,
    required this.formatY,
    required this.selected,
    required this.grid,
    required this.axis,
    required this.highlight,
    required this.labelStyle,
    required this.selectedLabelStyle,
    required this.leftPad,
  });

  final List<ChartGroup> groups;
  final String Function(double) formatY;
  final int? selected;
  final Color grid;
  final Color axis;
  final Color highlight;
  final TextStyle labelStyle;
  final TextStyle selectedLabelStyle;
  final double leftPad;

  static const _top = 8.0;
  static const _bottom = 22.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (groups.isEmpty) return;
    var minV = 0.0, maxV = 0.0;
    for (final g in groups) {
      for (final b in g.bars) {
        minV = math.min(minV, b.total);
        maxV = math.max(maxV, b.total);
      }
    }
    if (minV == 0 && maxV == 0) maxV = 1;
    final step = niceStep(maxV - minV);
    final lo = (minV / step).floor() * step;
    final hi = (maxV / step).ceil() * step;
    final plotH = size.height - _top - _bottom;
    final plotW = size.width - leftPad;
    double y(double v) => _top + plotH * (hi - v) / (hi - lo);

    final gw = plotW / groups.length;
    if (selected != null && selected! >= 0 && selected! < groups.length) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(leftPad + gw * selected! + 1, _top, gw - 2, plotH), const Radius.circular(6)),
        Paint()..color = highlight,
      );
    }

    // Linhas de grade e valores do eixo Y.
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var v = lo; v <= hi + step / 2; v += step) {
      final yy = y(v);
      canvas.drawLine(Offset(leftPad, yy), Offset(size.width, yy), gridPaint);
      _text(canvas, formatY(v), labelStyle, Offset(leftPad - 6, yy), align: _Align.right);
    }
    canvas.drawLine(Offset(leftPad, y(0)), Offset(size.width, y(0)), Paint()
      ..color = axis
      ..strokeWidth = 1.2);

    // Barras.
    final labelEvery = math.max(1, (44 / gw).ceil());
    for (var gi = 0; gi < groups.length; gi++) {
      final g = groups[gi];
      final area = gw * 0.72;
      final bw = math.min(28.0, area / math.max(1, g.bars.length));
      final start = leftPad + gw * gi + (gw - bw * g.bars.length) / 2;
      for (var bi = 0; bi < g.bars.length; bi++) {
        final x = start + bw * bi;
        var base = 0.0;
        final segs = g.bars[bi].segments;
        for (var si = 0; si < segs.length; si++) {
          final s = segs[si];
          if (s.value == 0) continue;
          final from = base, to = base + s.value;
          base = to;
          final top = y(math.max(from, to)), bottom = y(math.min(from, to));
          final isEnd = si == segs.length - 1 || segs.skip(si + 1).every((e) => e.value == 0);
          final r = isEnd ? const Radius.circular(3) : Radius.zero;
          final rect = Rect.fromLTRB(x + 1, top, x + bw - 1, math.max(bottom, top + 1));
          canvas.drawRRect(
            s.value >= 0
                ? RRect.fromRectAndCorners(rect, topLeft: r, topRight: r)
                : RRect.fromRectAndCorners(rect, bottomLeft: r, bottomRight: r),
            Paint()..color = s.color,
          );
        }
      }
      final showLabel = (groups.length - 1 - gi) % labelEvery == 0 || gi == selected;
      if (showLabel) {
        _text(canvas, g.label, gi == selected ? selectedLabelStyle : labelStyle,
            Offset(leftPad + gw * gi + gw / 2, size.height - _bottom + 4),
            align: _Align.center, top: true);
      }
    }
  }

  void _text(Canvas c, String s, TextStyle style, Offset at, {required _Align align, bool top = false}) {
    final tp = TextPainter(text: TextSpan(text: s, style: style), textDirection: TextDirection.ltr)..layout();
    final dx = switch (align) {
      _Align.right => at.dx - tp.width,
      _Align.center => at.dx - tp.width / 2,
    };
    tp.paint(c, Offset(dx, top ? at.dy : at.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.groups != groups || old.selected != selected || old.labelStyle != labelStyle || old.grid != grid;
}

enum _Align { right, center }

/// Legenda: bolinha colorida + nome.
class ChartLegend extends StatelessWidget {
  const ChartLegend(this.items, {super.key});
  final List<(String, Color)> items;

  @override
  Widget build(BuildContext context) => Wrap(spacing: 14, runSpacing: 4, children: [
        for (final (label, color) in items)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 10, height: 10, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 6),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ]),
      ]);
}
