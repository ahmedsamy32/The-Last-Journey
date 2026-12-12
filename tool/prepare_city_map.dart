import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:last_delivery/world/city_map_geometry.dart';

const _sourcePath = 'assets/maps/el_tal_el_kebir.json';
const _gamePath = 'assets/maps/el_tal_el_kebir.game.json';
const _overviewPath = 'assets/maps/el_tal_el_kebir.overview.json';
const _tolerance = 2.0;

typedef _Line = ({
  Map<String, dynamic> source,
  List<MapSegment> segments,
  bool bridge,
});

void main(List<String> args) {
  if (args.length == 1 && args.single == '--overview') {
    final source = jsonDecode(
      File(_sourcePath).readAsStringSync(),
    ) as Map<String, dynamic>;
    final layers = [
      for (final key in ['waterways', 'roads', 'railways'])
        [for (final line in _objects(source[key])) line['points']],
    ];
    File(_overviewPath).writeAsStringSync('${jsonEncode(layers)}\n');
    return;
  }
  if (args.length > 2) {
    stderr.writeln('Usage: dart tool/prepare_city_map.dart [source] [output]');
    exitCode = 64;
    return;
  }
  final input = File(args.isEmpty ? _sourcePath : args[0]);
  final output = File(args.length < 2 ? _gamePath : args[1]);
  if (output.existsSync() &&
      input.resolveSymbolicLinksSync() == output.resolveSymbolicLinksSync()) {
    throw ArgumentError('The game map must have a separate output file.');
  }
  final source = jsonDecode(input.readAsStringSync()) as Map<String, dynamic>;
  final size = source['bounds_meters'] as Map<String, dynamic>;
  final halfWidth = (size['width'] as num) * cityMapScale / 2;
  final halfDepth = (size['depth'] as num) * cityMapScale / 2;
  final bounds = (
    left: math.max(-halfWidth, cityMapWest * cityMapScale),
    top: math.max(-halfDepth, cityMapNorth * cityMapScale),
    right: math.min(halfWidth, cityMapEast * cityMapScale),
    bottom: math.min(halfDepth, cityMapSouth * cityMapScale),
  );

  const layers = ['roads', 'waterways', 'railways'];
  final lines = {
    for (final key in layers) key: _lines(source[key], bounds, key),
  };
  final nodes = <(int, int), int>{};
  for (final line in lines['roads']!) {
    for (final span in line.segments) {
      for (final point in [span.a, span.b]) {
        nodes.update(_node(point), (degree) => degree + 1, ifAbsent: () => 1);
      }
    }
  }

  final map = <String, dynamic>{...source};
  for (final key in layers) {
    map[key] = [
      for (final line in lines[key]!)
        {
          ...line.source,
          'points': [
            for (final value in line.source['points'] as List)
              if (_contains(bounds, _point(value))) value,
          ],
          'segments': _packSegments(line),
          if (key == 'roads' && !line.bridge)
            'ribbons': _roadRibbons(line, bounds, nodes),
        },
    ];
  }
  for (final key in ['neighborhoods', 'landmarks']) {
    map[key] = [
      for (final site in _objects(source[key]))
        if (_contains(bounds, _point(site['pos']))) site,
    ];
  }
  map['buildings'] = [
    for (final building in _objects(source['buildings']))
      if (_touchesBounds([
        for (final value in building['points'] as List) _point(value),
      ], bounds))
        building,
  ];

  output.parent.createSync(recursive: true);
  final temporary = File('${output.path}.tmp');
  temporary.writeAsStringSync('${jsonEncode(map)}\n', flush: true);
  temporary.renameSync(output.path);
  stdout.writeln('${input.lengthSync()} → ${output.lengthSync()} bytes');
}

Iterable<Map<String, dynamic>> _objects(Object? raw) =>
    raw is List ? raw.whereType<Map<String, dynamic>>() : const [];

MapPoint _point(Object? value) {
  final pair = value as List;
  return MapPoint(
    (pair[0] as num) * cityMapScale,
    (pair[1] as num) * cityMapScale,
  );
}

bool _contains(MapBounds b, MapPoint p) =>
    p.x >= b.left && p.x < b.right && p.y >= b.top && p.y < b.bottom;

(int, int) _node(MapPoint p) => cityRoadNode(p.x, p.y);

bool _touchesBounds(List<MapPoint> points, MapBounds bounds) {
  if (points.length < 3) return false;
  if (points.any((point) => _contains(bounds, point))) return true;
  final x = (bounds.left + bounds.right) / 2;
  final y = (bounds.top + bounds.bottom) / 2;
  var enclosesBounds = false;
  var previous = points.last;
  for (final next in points) {
    if (clipMapSegment(previous, next - previous, bounds) != null) return true;
    if ((previous.y > y) != (next.y > y) &&
        x <
            previous.x +
                (next.x - previous.x) *
                    (y - previous.y) /
                    (next.y - previous.y)) {
      enclosesBounds = !enclosesBounds;
    }
    previous = next;
  }
  return enclosesBounds;
}

List<_Line> _lines(Object? raw, MapBounds bounds, String layer) {
  final output = <_Line>[];
  for (final item in _objects(raw)) {
    final points = [for (final value in item['points'] as List) _point(value)];
    final bridge = layer == 'roads' && item['bridge'] == true;
    final segments = splitMapLine(
      points,
      bounds,
      cityMapScale,
      bridge: bridge,
    ).toList(growable: false);
    if (segments.isNotEmpty) {
      output.add((source: item, segments: segments, bridge: bridge));
    }
  }
  return output;
}

String _packSegments(_Line line) {
  final bytes = ByteData(line.segments.length * (line.bridge ? 48 : 32));
  var at = 0;
  for (final span in line.segments) {
    for (final value in [
      span.a.x,
      span.a.y,
      span.b.x,
      span.b.y,
      if (line.bridge) ...[span.yA, span.yB],
    ]) {
      bytes.setFloat64(at, value, Endian.little);
      at += 8;
    }
  }
  return base64Encode(bytes.buffer.asUint8List());
}

List<List<num>> _roadRibbons(
  _Line line,
  MapBounds bounds,
  Map<(int, int), int> nodes,
) {
  final spans = line.segments;
  final width =
      (line.source['width'] as num?)?.toDouble().clamp(1.0, 150.0) ?? 7.0;
  final ribbons = <List<num>>[];
  var first = 0;
  while (first < spans.length) {
    // Short ribbons can switch to the detailed surface near the player.
    final points = [spans[first].a, spans[first].b];
    var end = first + 1;
    var length = points.first.distanceTo(points.last);
    while (end < spans.length) {
      final next = spans[end];
      final join = points.last;
      final nextLength = next.a.distanceTo(next.b);
      if (join.distanceTo(next.a) > 1e-8 ||
          (nodes[_node(join)] ?? 0) > 2 ||
          length + nextLength > 42) {
        break;
      }
      points.add(next.b);
      length += nextLength;
      end++;
    }

    final simplified = _simplify(points);
    final ribbon = <num>[first, end - first];
    for (var i = 1; i < simplified.length; i++) {
      final a = simplified[i - 1], b = simplified[i];
      final distance = a.distanceTo(b);
      if (distance < .04) continue;
      final normal =
          MapPoint(-(b.y - a.y), b.x - a.x) * (width / (2 * distance));
      final polygon = clipMapPolygon([
        a + normal,
        b + normal,
        b - normal,
        a - normal,
      ], bounds);
      for (var j = 1; j + 1 < polygon.length; j++) {
        for (final point in [polygon.first, polygon[j], polygon[j + 1]]) {
          ribbon.add(double.parse(point.x.toStringAsFixed(3)));
          ribbon.add(double.parse(point.y.toStringAsFixed(3)));
        }
      }
    }
    if (ribbon.length > 2) ribbons.add(ribbon);
    first = end;
  }
  return ribbons;
}

// Ramer–Douglas–Peucker operates within an uninterrupted road ribbon.
List<MapPoint> _simplify(List<MapPoint> points) {
  final retained = <int>[0];
  void visit(int first, int last) {
    final a = points[first], direction = points[last] - a;
    final lengthSquared = direction.x * direction.x + direction.y * direction.y;
    var farthest = first;
    var distance = _tolerance;
    for (var i = first + 1; i < last; i++) {
      final local = points[i] - a;
      final along = lengthSquared == 0
          ? 0.0
          : ((local.x * direction.x + local.y * direction.y) / lengthSquared)
                .clamp(0.0, 1.0);
      final error = local.distanceTo(direction * along);
      if (error > distance) {
        distance = error;
        farthest = i;
      }
    }
    if (farthest == first) {
      retained.add(last);
    } else {
      visit(first, farthest);
      visit(farthest, last);
    }
  }

  visit(0, points.length - 1);
  return [for (final index in retained) points[index]];
}
