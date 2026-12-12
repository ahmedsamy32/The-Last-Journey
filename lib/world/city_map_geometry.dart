import 'dart:math' as math;

const cityMapScale = .72;
const cityMapWest = -1510.0;
const cityMapNorth = -1880.0;
const cityMapEast = 590.0;
const cityMapSouth = 220.0;

typedef MapPoint = math.Point<double>;
typedef MapBounds = ({double left, double top, double right, double bottom});
typedef MapSegment = ({MapPoint a, MapPoint b, double yA, double yB});

List<MapPoint> clipMapPolygon(List<MapPoint> polygon, MapBounds bounds) {
  for (final (isX, edge, sign) in [
    (true, bounds.left, 1),
    (true, bounds.right, -1),
    (false, bounds.top, 1),
    (false, bounds.bottom, -1),
  ]) {
    if (polygon.isEmpty) break;
    double distance(MapPoint p) => ((isX ? p.x : p.y) - edge) * sign;
    final clipped = <MapPoint>[];
    var previous = polygon.last;
    var before = distance(previous);
    for (final point in polygon) {
      final after = distance(point);
      if (before * after < 0) {
        clipped.add(
          previous + (point - previous) * (before / (before - after)),
        );
      }
      if (after >= 0) clipped.add(point);
      previous = point;
      before = after;
    }
    polygon = clipped;
  }
  return polygon;
}

Iterable<List<MapPoint>> triangulateMapPolygon(List<MapPoint> outline) sync* {
  const epsilon = 1e-8;
  double cross(MapPoint a, MapPoint b, MapPoint c) =>
      (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
  final corners = <MapPoint>[];
  for (final point in outline) {
    if (corners.isEmpty || corners.last.distanceTo(point) > epsilon) {
      corners.add(point);
    }
  }
  if (corners.length > 1 && corners.first.distanceTo(corners.last) <= epsilon) {
    corners.removeLast();
  }
  if (corners.length < 3) return;
  var area = 0.0;
  for (var i = 1; i + 1 < corners.length; i++) {
    area += cross(corners.first, corners[i], corners[i + 1]);
  }
  // Clockwise winding in X/Z points up in the 3D scene.
  final points = area > 0 ? corners.reversed.toList() : corners;
  while (points.length >= 3) {
    var removed = false;
    for (var i = 0; i < points.length; i++) {
      final a = points[(i - 1) % points.length];
      final b = points[i], c = points[(i + 1) % points.length];
      final turn = cross(a, b, c);
      if (turn > epsilon) continue;
      if (turn < -epsilon) {
        final inside = points.any(
          (p) =>
              p != a &&
              p != b &&
              p != c &&
              cross(a, b, p) <= epsilon &&
              cross(b, c, p) <= epsilon &&
              cross(c, a, p) <= epsilon,
        );
        if (inside) continue;
        yield [a, b, c];
      }
      points.removeAt(i);
      removed = true;
      break;
    }
    if (!removed) return;
  }
}

(int, int) cityRoadNode(double x, double z) =>
    ((x * 5).round(), (z * 5).round());

(double, double)? clipMapSegment(MapPoint start, MapPoint ray, MapBounds box) {
  var lo = 0.0, hi = 1.0;
  for (final (p, q) in [
    (-ray.x, start.x - box.left),
    (ray.x, box.right - start.x),
    (-ray.y, start.y - box.top),
    (ray.y, box.bottom - start.y),
  ]) {
    if (p.abs() < 1e-9) {
      if (q < 0) return null;
    } else if (p < 0) {
      lo = math.max(lo, q / p);
    } else {
      hi = math.min(hi, q / p);
    }
    if (lo >= hi) return null;
  }
  return (lo, hi);
}

Iterable<MapSegment> splitMapLine(
  List<MapPoint> points,
  MapBounds bounds,
  double scale, {
  required bool bridge,
}) sync* {
  var length = 0.0;
  for (var i = 1; i < points.length; i++) {
    length += points[i].distanceTo(points[i - 1]);
  }
  final ramp = (length * .24).clamp(1.0, 11.0);
  double height(double distance) => bridge
      ? 2.4 * (math.min(distance, length - distance) / ramp).clamp(0.0, 1.0)
      : 0;

  var done = 0.0;
  for (var i = 1; i < points.length; i++) {
    final start = points[i - 1], ray = points[i] - start;
    final size = start.distanceTo(points[i]);
    if (size < .04) continue;
    if (clipMapSegment(start, ray, bounds) case (final lo, final hi)) {
      final pieces = math.max(1, ((hi - lo) * size / (31 * scale)).ceil());
      final cuts = [
        for (var j = 0; j <= pieces; j++) lo + (hi - lo) * j / pieces,
      ];
      if (bridge) {
        for (final edge in [ramp, length - ramp]) {
          final t = (edge - done) / size;
          if (t > lo && t < hi) cuts.add(t);
        }
        cuts.sort();
      }
      for (var j = 1; j < cuts.length; j++) {
        final a = cuts[j - 1], b = cuts[j];
        if ((b - a) * size < .04) continue;
        yield (
          a: start + ray * a,
          b: start + ray * b,
          yA: height(done + a * size),
          yB: height(done + b * size),
        );
      }
    }
    done += size;
  }
}
