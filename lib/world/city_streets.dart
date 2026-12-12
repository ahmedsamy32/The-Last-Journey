part of 'city_builder.dart';

(int, int) _roadNode(Offset p) => cityRoadNode(p.dx, p.dy);

typedef _StreetStep = ({CitySpan span, bool reversed});

extension on _StreetStep {
  Offset get start => reversed ? span.b : span.a;
  Offset get end => reversed ? span.a : span.b;
}

Offset _awayFrom(CitySpan span, Offset at) =>
    span.delta * ((_roadNode(span.a) == _roadNode(at) ? 1 : -1) / span.length);

typedef CityJunction = ({
  CitySpan owner,
  Offset point,
  double radius,
  bool intersection,
});

typedef CitySidewalk = ({double side, double start, double end});

extension CitySidewalkGeometry on CitySidewalk {
  bool contains(CitySpan road, Offset point, {double wheelClearance = 0}) {
    final direction = road.delta / road.length;
    final normal = Offset(-direction.dy, direction.dx);
    final relative = point - road.a;
    final along = relative.dx * direction.dx + relative.dy * direction.dy;
    final across = (relative.dx * normal.dx + relative.dy * normal.dy) * side;
    final curb = road.line.width / 2;
    return along >= start &&
        along <= end &&
        across >= curb - wheelClearance &&
        across <= curb + citySidewalkWidth - wheelClearance;
  }
}

class CityExit {
  const CityExit(this.edge, this.point, this.outward, this.width);

  final Offset edge, point, outward;
  final double width;
  double get yaw => math.atan2(outward.dx, outward.dy);

  bool blocks(Offset p, double radius) {
    final delta = p - point;
    return (delta.dx * outward.dx + delta.dy * outward.dy) > -(.34 + radius) &&
        (delta.dx * outward.dy - delta.dy * outward.dx).abs() <
            width / 2 + radius;
  }
}

class _CityStreets {
  _CityStreets(CityBuilder city) {
    for (final road in city._roads) {
      for (final point in [road.a, road.b]) {
        nodes.putIfAbsent(_roadNode(point), () => []).add(road);
      }
    }
    for (final MapEntry(:key, value: spans) in nodes.entries) {
      final anchor = spans.first;
      final point = _roadNode(anchor.a) == key ? anchor.a : anchor.b;
      final spokes = spans
          .where((span) => span.heightAt(point) <= .03)
          .toList();
      if (spokes.length < 2) continue;
      final owner = spokes.first;
      Offset out(CitySpan span) =>
          (_roadNode(span.a) == key ? span.delta : -span.delta) / span.length;
      final straight =
          spokes.length == 2 &&
          (out(spokes.first) + out(spokes.last)).distance < .10;
      if (straight &&
          (spokes.first.line.width - spokes.last.line.width).abs() < .15) {
        continue;
      }
      final junction = (
        owner: owner,
        point: point,
        radius: spokes.map((road) => road.line.width / 2).reduce(math.max),
        intersection: spokes.length > 2,
      );
      junctions[key] = junction;
      if (junction.intersection) {
        intersections.add(
          junction,
          Rect.fromCircle(center: point, radius: junction.radius),
        );
      }
    }
    for (final road in city._roads) {
      _addExit(city.data.bounds, road, road.a);
      _addExit(city.data.bounds, road, road.b);
      if (road.line.bridge || road.length < .35) continue;
      final walks = _sidewalks(city, road).toList(growable: false);
      if (walks.isNotEmpty) sidewalks[road] = walks;
    }
  }

  final nodes = <(int, int), List<CitySpan>>{};
  final intersections = _CityGrid<CityJunction>();
  final junctions = <(int, int), CityJunction>{};
  final sidewalks = <CitySpan, List<CitySidewalk>>{};
  final exits = <CityExit>[];

  void _addExit(Rect bounds, CitySpan road, Offset edge) {
    if (road.line.bridge || bounds.deflate(.05).contains(edge)) return;
    if (exits.any((exit) => (exit.edge - edge).distance < 2)) return;
    final safe = bounds.deflate(.55);
    final width = road.line.width + 2.8;
    var span = road;
    var start = edge;
    var travelled = 0.0;
    final visited = <CitySpan>{};
    while (travelled < 26 && visited.add(span)) {
      final end = span.a == start ? span.b : span.a;
      final inward = (end - start) / (end - start).distance;
      final across = Offset(-inward.dy, inward.dx) * (width / 2);
      for (
        var along = math.max(.25, 4 - travelled);
        along < span.length && travelled + along < 26;
        along += .8
      ) {
        final point = start + inward * along;
        if (safe.contains(point + across) && safe.contains(point - across)) {
          exits.add(CityExit(edge, point, -inward, width));
          return;
        }
      }
      final next = nodes[_roadNode(end)]
          ?.where(
            (other) => other.line == road.line && !visited.contains(other),
          )
          .firstOrNull;
      if (next == null) break;
      travelled += span.length;
      span = next;
      start = _roadNode(next.a) == _roadNode(end) ? next.a : next.b;
    }

    // Grazing roads can be too close to the border for a perpendicular gate.
    // Use a gate parallel to that edge, long enough to close the oblique cut.
    final vertical =
        edge.dx < bounds.left + .05 || edge.dx > bounds.right - .05;
    final outward = vertical
        ? Offset(edge.dx < bounds.center.dx ? -1 : 1, 0)
        : Offset(0, edge.dy < bounds.center.dy ? -1 : 1);
    final direction = road.delta / road.length * (edge == road.a ? 1 : -1);
    final incidence = -(direction.dx * outward.dx + direction.dy * outward.dy);
    final gateWidth = math.min(
      width / math.max(.32, incidence),
      math.max(width, 32.0),
    );
    final crossing =
        edge + direction * math.min(4, 1.1 / math.max(.01, incidence));
    final inset = edge - outward * 1.1;
    final gate = vertical
        ? Offset(
            inset.dx,
            crossing.dy.clamp(
              safe.top + gateWidth / 2,
              safe.bottom - gateWidth / 2,
            ),
          )
        : Offset(
            crossing.dx.clamp(
              safe.left + gateWidth / 2,
              safe.right - gateWidth / 2,
            ),
            inset.dy,
          );
    exits.add(CityExit(edge, gate, outward, gateWidth));
  }

  Iterable<CitySidewalk> _sidewalks(CityBuilder city, CitySpan road) sync* {
    final startJunction = junctions[_roadNode(road.a)];
    final endJunction = junctions[_roadNode(road.b)];
    double setback(CityJunction? junction) =>
        junction?.intersection == true ? junction!.radius + .65 : 0;
    final start = setback(startJunction);
    final end = road.length - setback(endJunction);
    if (end - start < .35) return;

    final half = road.line.width / 2;
    final center = (road.a + road.b) / 2;
    final direction = road.delta / road.length;
    final normal = Offset(-direction.dy, direction.dx);
    final area = road.bounds.inflate(citySidewalkWidth + 1.5);
    final crossing = city._network
        .query(area)
        .where((other) {
          if (other == road || !other.bounds.overlaps(area)) return false;
          if (other.line.bridge && math.min(other.yA, other.yB) > 1.1) {
            return false;
          }
          return other.distance(center) <
              road.length / 2 +
                  half +
                  citySidewalkWidth +
                  other.line.width / 2 +
                  1.5;
        })
        .toList(growable: false);

    final sections = ((end - start) / 1.3).ceil();
    for (final side in [-1.0, 1.0]) {
      bool clear(double along) {
        final curb = road.a + direction * along + normal * (side * half);
        final edge = curb + normal * (side * citySidewalkWidth);
        if (!city.data.bounds.deflate(.10).contains(curb) ||
            !city.data.bounds.deflate(.10).contains(edge)) {
          return false;
        }
        return !crossing.any((other) {
          final clearance =
              other.line.width / 2 +
              (other.line.layer == CityLayer.road ? .06 : .48);
          return other.distance(curb) < clearance ||
              other.distance((curb + edge) / 2) < clearance ||
              other.distance(edge) < clearance;
        });
      }

      var from = start;
      var previousClear = clear(start);
      double? open;
      for (var index = 1; index <= sections; index++) {
        final to = start + (end - start) * index / sections;
        final nextClear = clear(to);
        if (previousClear && nextClear && clear((from + to) / 2)) {
          open ??= from;
        } else if (open != null) {
          yield (side: side, start: open, end: from);
          open = null;
        }
        previousClear = nextClear;
        from = to;
      }
      if (open != null) yield (side: side, start: open, end: end);
    }
  }
}

Iterable<List<Offset>> _clippedPaths(List<Offset> points, Rect bounds) sync* {
  var path = <Offset>[];
  for (var i = 1; i < points.length; i++) {
    final start = points[i - 1];
    final ray = points[i] - start;
    if (ray.distanceSquared < .0016) continue;
    final clip = clipCitySegment(start, ray, bounds);
    if (clip == null) {
      if (path.length > 1) yield path;
      path = [];
      continue;
    }
    final (lo, hi) = clip;
    final a = start + ray * lo, b = start + ray * hi;
    if (path.isEmpty || (path.last - a).distanceSquared > .0016) {
      if (path.length > 1) yield path;
      path = [a];
    }
    path.add(b);
  }
  if (path.length > 1) yield path;
}
