import 'dart:ui' show PointMode;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'theme.dart' as theme;
import 'widgets.dart';

/// What the pointer does on the page.
enum Tool { text, solid, dotted, eraser }

/// Paints strokes at their own coordinates. Give it a new list when they change.
class InkPainter extends CustomPainter {
  final List<Stroke> strokes;
  const InkPainter(this.strokes);

  static const _dotGap = 6.0;

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      final paint = Paint()
        ..color = theme.tags[s.color].$2
        ..style = PaintingStyle.stroke
        ..strokeWidth = s.dotted ? 3 : 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final p = s.points;
      if (p.length == 1) {
        canvas.drawPoints(PointMode.points, p, paint);
        continue;
      }
      // Curves between the midpoints, so the corners at the points don't show.
      final path = Path()..moveTo(p.first.dx, p.first.dy);
      for (var i = 1; i < p.length - 1; i++) {
        final mid = (p[i] + p[i + 1]) / 2;
        path.quadraticBezierTo(p[i].dx, p[i].dy, mid.dx, mid.dy);
      }
      path.lineTo(p.last.dx, p.last.dy);
      if (!s.dotted) {
        canvas.drawPath(path, paint);
        continue;
      }
      canvas.drawPoints(
        PointMode.points,
        [
          for (final m in path.computeMetrics())
            for (var at = 0.0; at <= m.length; at += _dotGap) m.getTangentForOffset(at)!.position,
        ],
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(InkPainter old) => !listEquals(old.strokes, strokes);
}

/// Floating bar to choose the tool and, for the strokes, their color.
class InkBar extends StatelessWidget {
  final Tool tool;
  final int color;
  final void Function(Tool tool) onTool;
  final void Function(int color) onColor;
  const InkBar({super.key, required this.tool, required this.color, required this.onTool, required this.onColor});

  Widget _button(String label, bool selected, double width, VoidCallback onTap, Widget child) => Tooltip(
        message: label,
        excludeFromSemantics: true,
        waitDuration: const Duration(milliseconds: 500),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: theme.ink, borderRadius: BorderRadius.circular(6)),
        textStyle: theme.text(12, color: theme.surface),
        child: Semantics(
          selected: selected,
          child: Tap(
            label: label,
            width: width,
            height: 28,
            color: selected ? theme.accentSoft : null,
            hoverColor: selected ? theme.accentSoft : theme.hover,
            alignment: Alignment.center,
            onTap: onTap,
            child: ExcludeSemantics(child: child),
          ),
        ),
      );

  Widget _word(String word, String label, Tool t) => _button(label, tool == t, 56, () => onTool(t),
      Text(word, style: theme.text(13, color: tool == t ? theme.accent : theme.ink)));

  Widget _sample(String label, Tool t) => _button(
        label,
        tool == t,
        36,
        () => onTool(t),
        CustomPaint(
          size: const Size(22, 14),
          painter: InkPainter([
            Stroke(color, const [Offset(2, 11), Offset(8, 1), Offset(14, 13), Offset(20, 3)], dotted: t == Tool.dotted),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => MenuBox(
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 2, children: [
            _word('Texto', 'Escribir texto', Tool.text),
            _sample('Trazo sólido', Tool.solid),
            _sample('Trazo punteado', Tool.dotted),
            _word('Borrar', 'Borrar trazos', Tool.eraser),
            if (tool == Tool.solid || tool == Tool.dotted) ...[
              Container(width: 1, height: 18, margin: const EdgeInsets.symmetric(horizontal: 4), color: theme.hairline),
              for (final (i, (name, c)) in theme.tags.indexed)
                _button(
                  name,
                  i == color,
                  28,
                  () => onColor(i),
                  Container(
                    width: 18,
                    height: 18,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                    child: i == color ? Text('✓', style: theme.text(11, line: 13, color: theme.surface)) : null,
                  ),
                ),
            ],
          ]),
        ),
      );
}
