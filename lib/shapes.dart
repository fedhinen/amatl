import 'dart:math';
import 'dart:ui' show Offset, Rect;

import 'model.dart';

/// Points of the ellipse inside `r`, from the top and clockwise, closed. With few, a polygon; with
/// `inner`, every other one is that much closer to the center.
List<Offset> _ring(Rect r, int n, {double inner = 1}) => [
      for (var i = 0; i <= n; i++)
        r.center +
            Offset.fromDirection(2 * pi * (i % n) / n - pi / 2, i.isOdd ? inner : 1).scale(r.width / 2, r.height / 2),
    ];

const _ellipsePoints = 64;

List<Offset> _corners(Rect r) => [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft, r.topLeft];

/// The catalog of figures.
enum Shape {
  line('Línea'),
  arrow('Flecha'),
  rect('Rectángulo'),
  ellipse('Elipse'),
  triangle('Triángulo'),
  diamond('Rombo'),
  pentagon('Pentágono'),
  hexagon('Hexágono'),
  star('Estrella'),
  axes('Ejes de coordenadas');

  final String label;
  const Shape(this.label);

  /// Goes from one point to the other, instead of filling the rectangle between them.
  bool get isLine => this == line || this == arrow;

  Stroke stroke(int color, Offset a, Offset b, {bool dotted = false}) {
    final r = Rect.fromPoints(a, b);
    return Stroke(
      color,
      switch (this) {
        line || arrow => [a, b],
        rect => _corners(r),
        ellipse => _ring(r, _ellipsePoints),
        triangle => [r.topCenter, r.bottomRight, r.bottomLeft, r.topCenter],
        diamond => _ring(r, 4),
        pentagon => _ring(r, 5),
        hexagon => _ring(r, 6),
        star => _ring(r, 10, inner: 0.4),
        axes => [r.topLeft, r.bottomLeft, r.bottomRight],
      },
      dotted: dotted,
      sharp: this != ellipse,
      arrows: switch (this) { arrow => 1, axes => 2, _ => 0 },
    );
  }
}

/// `points` without those closer than `slack` to the line through the rest (Douglas-Peucker).
List<Offset> _simplify(List<Offset> points, double slack) {
  var (far, at) = (0.0, 0);
  for (var i = 1; i < points.length - 1; i++) {
    final d = segmentDistance(points[i], points.first, points.last);
    if (d > far) (far, at) = (d, i);
  }
  if (far <= slack) return [points.first, points.last];
  return [..._simplify(points.sublist(0, at + 1), slack), ..._simplify(points.sublist(at), slack).skip(1)];
}

/// The straight line, ellipse, triangle or quadrilateral that a freehand stroke resembles, or null.
// shortcut: ellipses only upright; fit their axes if tilted ones matter.
Stroke? tidy(Stroke s) {
  final (p, r) = (s.points, s.bounds);
  final size = r.longestSide;
  if (size < 20) return null;
  Stroke sharp(List<Offset> points) => Stroke(s.color, points, dotted: s.dotted, sharp: true);

  var length = 0.0;
  for (var i = 1; i < p.length; i++) {
    length += (p[i] - p[i - 1]).distance;
  }
  final (a, b) = (p.first, p.last);
  final chord = (b - a).distance;
  // The length tells a line from one drawn back and forth.
  if (length < chord * 1.3 && p.every((q) => segmentDistance(q, a, b) <= chord * 0.08)) {
    final by = b - a;
    final level = tan(5 * pi / 180);
    if (by.dy.abs() < by.dx.abs() * level) return sharp([a, Offset(b.dx, a.dy)]);
    if (by.dx.abs() < by.dy.abs() * level) return sharp([a, Offset(a.dx, b.dy)]);
    return sharp([a, b]);
  }

  // Closed, around once and not flat.
  if (chord > length * 0.15 || length > (r.width + r.height) * 2.4 || r.shortestSide < size * 0.1) return null;

  final c = r.center;
  final off = p.fold(0.0, (sum, q) => sum + ((q - c).scale(2 / r.width, 2 / r.height).distance - 1).abs()) / p.length;
  if (off < 0.09) {
    final round = r.shortestSide > size * 0.85;
    final side = (r.width + r.height) / 2;
    return Shape.ellipse.stroke(s.color, round ? c - Offset(side, side) / 2 : r.topLeft,
        round ? c + Offset(side, side) / 2 : r.bottomRight,
        dotted: s.dotted);
  }

  // From the point farthest from the middle, which is a corner.
  var start = 0;
  for (var i = 1; i < p.length; i++) {
    if ((p[i] - c).distance > (p[start] - c).distance) start = i;
  }
  final corners = _simplify([...p.skip(start), ...p.take(start + 1)], size * 0.1)..removeLast();
  if (corners.length == 3) return sharp([...corners, corners.first]);
  if (corners.length != 4) return null;
  // Upright if every corner is near its place.
  for (final shape in [_corners(r), _ring(r, 4)]) {
    if (shape.every((q) => corners.any((k) => (k - q).distance < size * 0.15))) return sharp(shape);
  }
  return sharp([...corners, corners.first]);
}
