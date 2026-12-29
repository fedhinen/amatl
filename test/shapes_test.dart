import 'dart:math';
import 'dart:ui';

import 'package:amatl/model.dart';
import 'package:amatl/shapes.dart';
import 'package:flutter_test/flutter_test.dart';

/// `corners` as drawn by hand: a point every few pixels, off by up to 3, starting `skip` of the way around.
Stroke byHand(List<Offset> corners, {int seed = 1, double skip = 0}) {
  final random = Random(seed);
  var points = <Offset>[];
  for (var i = 1; i < corners.length; i++) {
    final side = corners[i] - corners[i - 1];
    final steps = (side.distance / 6).ceil();
    for (var k = 0; k < steps; k++) {
      points.add(corners[i - 1] + side * (k / steps));
    }
  }
  points.add(corners.last);
  final from = (points.length * skip).floor();
  points = [...points.skip(from), ...points.take(from)];
  return Stroke(3, [for (final p in points) p + Offset(random.nextDouble() * 6 - 3, random.nextDouble() * 6 - 3)], dotted: true);
}

void main() {
  const a = Offset(100, 100), b = Offset(260, 220);

  test('hand-drawn figures are recognized wherever they start', () {
    const corners = {Shape.rect: 5, Shape.triangle: 4, Shape.diamond: 5, Shape.ellipse: 65};
    for (final MapEntry(key: shape, value: count) in corners.entries) {
      for (final skip in [0.0, 0.1, 0.4, 0.7]) {
        for (var seed = 0; seed < 20; seed++) {
          final got = tidy(byHand(shape.stroke(3, a, b).points, seed: seed, skip: skip));
          final why = '$shape $skip $seed';
          expect(got?.points.length, count, reason: why);
          expect((got!.color, got.dotted, got.sharp), (3, true, shape != Shape.ellipse), reason: why);
          expect((got.bounds.center - const Offset(180, 160)).distance, lessThan(8), reason: why);
          if (shape == Shape.rect) expect(got.points[0].dy, got.points[1].dy, reason: why);
        }
      }
    }
  });

  test('an almost round ellipse becomes a circle', () {
    final got = tidy(byHand(Shape.ellipse.stroke(3, a, const Offset(200, 210)).points))!;
    expect(got.bounds.width, closeTo(got.bounds.height, 0.01));
  });

  test('lines are straightened, and leveled when nearly so', () {
    expect(tidy(byHand(const [a, b]))!.points.length, 2);
    final level = tidy(byHand(const [a, Offset(300, 104)]))!.points;
    expect(level[0].dy, level[1].dy);
    final upright = tidy(byHand(const [a, Offset(104, 300)]))!.points;
    expect(upright[0].dx, upright[1].dx);
  });

  test('anything else is left alone', () {
    final s = [for (var i = 0; i <= 60; i++) Offset(100 + 40 * sin(i / 60 * 2 * pi), 100 + i * 2)];
    expect(tidy(Stroke(0, s)), null);
    final scribble = [for (var i = 0; i <= 60; i++) Offset(100 + i * 2, i.isEven ? 100 : 160)];
    expect(tidy(Stroke(0, scribble)), null);
    expect(tidy(Shape.star.stroke(0, a, b)), null);
    expect(tidy(Stroke(0, const [Offset(0, 0), Offset(10, 0)])), null);
    expect(tidy(Stroke(0, const [a])), null);
  });

  test('every figure of the catalog fits where it is drawn', () {
    final area = Rect.fromPoints(a, b).inflate(0.01);
    for (final shape in Shape.values) {
      final r = shape.stroke(0, b, a).bounds;
      expect(area.contains(r.topLeft) && area.contains(r.bottomRight), true, reason: '$shape');
    }
  });
}
