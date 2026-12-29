import 'dart:ui' show PointMode;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'shapes.dart';
import 'theme.dart' as theme;
import 'widgets.dart';

/// What the pointer does on the page.
enum Tool { text, solid, dotted, eraser, shape, select }

/// The tool in use; every page shares it.
class Pen {
  Tool tool = Tool.text;

  /// The last stroke chosen: figures use it, and a stylus that touches the page while the tool is the text.
  Tool stroke = Tool.solid;
  Shape shape = Shape.rect;
  int color = graphite;

  /// Whether fingers draw too. Not once a stylus is used: its palm rests on the page.
  bool fingers = true;
}

/// Paints strokes at their own coordinates. Give it a new list when they change.
class InkPainter extends CustomPainter {
  final List<Stroke> strokes;
  const InkPainter(this.strokes);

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
      s.dotted ? canvas.drawPoints(PointMode.points, s.dots, paint) : canvas.drawPath(s.path, paint);
    }
  }

  @override
  bool shouldRepaint(InkPainter old) => !listEquals(old.strokes, strokes);
}

/// The frame of the selected stroke, with the handles to resize it.
class SelectionPainter extends CustomPainter {
  final Stroke stroke;
  const SelectionPainter(this.stroke);

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = theme.accent
      ..style = PaintingStyle.stroke;
    // A line is framed by its two ends.
    if (stroke.points.length != 2) canvas.drawRect(stroke.bounds.inflate(stroke.handles.isEmpty ? 5 : 0), line);
    for (final p in stroke.handles) {
      final handle = Rect.fromCircle(center: p, radius: 4);
      canvas
        ..drawRect(handle, Paint()..color = theme.surface)
        ..drawRect(handle, line);
    }
  }

  @override
  bool shouldRepaint(SelectionPainter old) => old.stroke != stroke;
}

/// Floating bar to undo and to choose the tool and, for what is drawn, the figure and the color.
class InkBar extends StatelessWidget {
  final Tool tool;
  final Shape shape;
  final int color;
  final void Function(Tool tool) onTool;
  final void Function(Shape shape) onShape;
  final void Function(int color) onColor;
  final VoidCallback onFiles;

  /// Null when there is nothing to undo or redo.
  final VoidCallback? onUndo, onRedo;
  const InkBar({
    super.key,
    required this.tool,
    required this.shape,
    required this.color,
    required this.onTool,
    required this.onShape,
    required this.onColor,
    required this.onFiles,
    required this.onUndo,
    required this.onRedo,
  });

  Widget _button(String label, bool selected, double width, VoidCallback? onTap, Widget child) => Tooltip(
        message: label,
        excludeFromSemantics: true,
        waitDuration: const Duration(milliseconds: 500),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: theme.ink, borderRadius: BorderRadius.circular(6)),
        textStyle: theme.text(12, color: theme.surface),
        child: Semantics(
          selected: selected,
          enabled: onTap != null,
          child: Tap(
            label: label,
            width: width,
            height: 28,
            color: selected ? theme.accentSoft : null,
            hoverColor: selected ? theme.accentSoft : (onTap == null ? Colors.transparent : theme.hover),
            alignment: Alignment.center,
            onTap: onTap ?? () {},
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

  Widget _icon(String label, IconData icon, Tool t) => _button(label, tool == t, 28, () => onTool(t),
      Icon(icon, size: 16, color: tool == t ? theme.accent : theme.secondary));

  Widget _shapes() => MenuBox(
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 2, children: [
            for (final s in Shape.values)
              _button(
                s.label,
                s == shape,
                36,
                () => onShape(s),
                CustomPaint(
                  size: const Size(20, 20),
                  painter: InkPainter([s.stroke(color, const Offset(2, 2), Offset(18, s.isLine ? 14 : 18))]),
                ),
              ),
          ]),
        ),
      );

  Widget _step(String label, IconData icon, VoidCallback? onTap) => _button(
      label, false, 28, onTap, Icon(icon, size: 16, color: onTap == null ? theme.border : theme.secondary));

  static final _divider =
      Container(width: 1, height: 18, margin: const EdgeInsets.symmetric(horizontal: 4), color: theme.hairline);

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
        if (tool == Tool.shape) _shapes(),
        _tools(),
      ]);

  Widget _tools() => MenuBox(
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 2, children: [
            _step('Deshacer', Icons.undo, onUndo),
            _step('Rehacer', Icons.redo, onRedo),
            _divider,
            _word('Texto', 'Escribir texto', Tool.text),
            _sample('Trazo sólido', Tool.solid),
            _sample('Trazo punteado', Tool.dotted),
            _icon('Figuras', Icons.category_outlined, Tool.shape),
            _word('Borrar', 'Borrar trazos', Tool.eraser),
            _icon('Seleccionar', Icons.near_me_outlined, Tool.select),
            _button('Imagen o PDF', false, 28, onFiles,
                const Icon(Icons.image_outlined, size: 16, color: theme.secondary)),
            if (const {Tool.solid, Tool.dotted, Tool.shape}.contains(tool)) ...[
              _divider,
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
