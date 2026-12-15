part of 'city_builder.dart';

// Nodes belong to a span, so two decks at the same X/Z remain independent.
class _RoadVertex {
  _RoadVertex(this.point, this.id);
  final Offset point;
  final int id;
  final edges = <_RoadVertex, double>{};
  void connect(_RoadVertex other) {
    if (identical(this, other)) return;
    final d = (other.point - point).distance;
    edges[other] = d;
    other.edges[this] = d;
  }
}

class CityNavigation {
  CityNavigation._(this._city) {
    for (final road in _city._roads) {
      _vertices[road] = [];
      _node(road, road.a);
      _node(road, road.b);
      for (final other in _city._network.query(road.bounds)) {
        if (other == road ||
            !_vertices.containsKey(other) ||
            !road.bounds.overlaps(other.bounds)) {
          continue;
        }
        _join(road, other);
      }
      // The street graph is undirected. Sort after all intersections are known.
    }
    for (final MapEntry(key: road, value: nodes) in _vertices.entries) {
      nodes.sort((a, b) => road.along(a.point).compareTo(road.along(b.point)));
      for (var i = 1; i < nodes.length; i++) {
        nodes[i - 1].connect(nodes[i]);
      }
    }
  }

  final CityBuilder _city;
  final _vertices = <CitySpan, List<_RoadVertex>>{};
  int _serial = 0;
  Offset? _destination;
  CitySpan? _endRoad;
  final _distance = <_RoadVertex, double>{};
  final _next = <_RoadVertex, _RoadVertex>{};

  _RoadVertex _node(CitySpan road, Offset p) {
    final nodes = _vertices[road]!;
    for (final n in nodes) {
      if ((n.point - p).distanceSquared < 1e-8) return n;
    }
    final node = _RoadVertex(p, _serial++);
    nodes.add(node);
    return node;
  }

  void _join(CitySpan a, CitySpan b) {
    double cross(Offset u, Offset v) => u.dx * v.dy - u.dy * v.dx;
    final turn = cross(a.delta, b.delta);
    if (turn.abs() > 1e-8) {
      final gap = b.a - a.a;
      final t = cross(gap, b.delta) / turn;
      final u = cross(gap, a.delta) / turn;
      if (t >= 0 && t <= 1 && u >= 0 && u <= 1) {
        final p = a.a + a.delta * t;
        if ((a.heightAt(p) - b.heightAt(p)).abs() < .15 &&
            !_city.blocked(p, .32, currentY: a.heightAt(p))) {
          _node(a, p).connect(_node(b, p));
        }
        return;
      }
    }
    // Some T junctions end inside the lane without crossing its centerline.
    for (final (from, to) in [(a, b), (b, a)]) {
      for (final p in [from.a, from.b]) {
        final q = to.nearest(p);
        if ((p - q).distance > to.line.width / 2 - .5 ||
            (from.heightAt(p) - to.heightAt(q)).abs() >= .15) {
          continue;
        }
        if (!_city.blocked((p + q) / 2, .32, currentY: from.heightAt(p))) {
          _node(from, p).connect(_node(to, q));
        }
      }
    }
  }

  // Reverse Dijkstra once per destination, not once per frame.
  void _prepare(Offset target) {
    _destination = target;
    _distance.clear();
    _next.clear();
    final road = _endRoad = _city.roadAt(target, currentY: 0);
    if (road == null) return;
    final queue = SplayTreeSet<(double, _RoadVertex)>((a, b) {
      final order = a.$1.compareTo(b.$1);
      return order != 0 ? order : a.$2.id.compareTo(b.$2.id);
    });
    for (final node in _vertices[road]!) {
      final d = (node.point - target).distance;
      _distance[node] = d;
      queue.add((d, node));
    }
    while (queue.isNotEmpty) {
      final entry = queue.first;
      queue.remove(entry);
      final (d, node) = entry;
      if (_distance[node] != d) continue;
      for (final MapEntry(key: neighbor, value: cost) in node.edges.entries) {
        final candidate = d + cost;
        if (candidate >= (_distance[neighbor] ?? double.infinity)) continue;
        _distance[neighbor] = candidate;
        _next[neighbor] = node;
        queue.add((candidate, neighbor));
      }
    }
  }

  /// Returns only the road portion. An empty route keeps the destination
  /// marker visible without inventing a shortcut across a canal.
  List<Offset> route(Offset position, Offset target, {double currentY = 0}) {
    if (_destination != target) _prepare(target);
    if (_endRoad == null) return const [];
    final road =
        _city.roadAt(position, currentY: currentY) ??
        _city.roadAt(position, margin: 16, currentY: currentY);
    if (road == null || (road.heightAt(position) - currentY).abs() > .65) {
      return const [];
    }
    final start = road.nearest(position);
    if (road == _endRoad) return [start, target];
    var best = double.infinity;
    _RoadVertex? first;
    for (final n in _vertices[road]!) {
      final d = (start - n.point).distance + (_distance[n] ?? double.infinity);
      if (d < best) {
        best = d;
        first = n;
      }
    }
    if (first == null) return const [];
    final points = [start];
    for (_RoadVertex? n = first; n != null; n = _next[n]) {
      if ((points.last - n.point).distanceSquared > .0001) points.add(n.point);
    }
    return points..add(target);
  }
}
