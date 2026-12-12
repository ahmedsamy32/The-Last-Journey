import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';

import 'city_map_geometry.dart';

enum CityLayer { road, water, rail }

class CityLine {
  const CityLine({
    required this.layer,
    required this.points,
    required this.width,
    this.name = '',
    this.type = '',
    this.bridge = false,
    this.preparedSegments,
    this.preparedRibbons = const [],
  });

  final CityLayer layer;
  final List<Offset> points;
  final double width;
  final String name, type;
  final bool bridge;
  final List<MapSegment>? preparedSegments;
  final List<({int start, int count, List<Offset> triangles})> preparedRibbons;
}

typedef CityPlace = ({
  String name,
  String type,
  String religion,
  Offset point,
  bool approximate,
});
typedef CityFootprint = ({List<Offset> outline, int levels});
typedef CityMapSite = ({
  String id,
  String name,
  Offset point,
  String anchorShopId,
});
typedef CityMapZone = ({String name, Offset point, int color});
typedef CityRoundabout = ({
  Offset point,
  double innerRadius,
  double outerRadius,
});

class CityMapData {
  const CityMapData({
    required this.name,
    required this.bounds,
    required this.lines,
    required this.neighborhoods,
    required this.landmarks,
    required this.buildings,
    this.shops = const [],
    this.hubs = const [],
    this.parks = const [],
    this.zones = const [],
    this.roundabouts = const [],
    this.authoredBuildings = false,
    this.coordinateScale = 1,
    String? attribution, // Accepted for callers using the previous constructor.
    Rect? sourceBounds,
  }) : sourceBounds = sourceBounds ?? bounds;

  final String name;
  final double coordinateScale;
  final Rect bounds, sourceBounds;
  final List<CityLine> lines;
  final List<CityPlace> neighborhoods, landmarks;
  final List<CityFootprint> buildings;
  final List<CityMapSite> shops, hubs;
  final List<List<Offset>> parks;
  final List<CityMapZone> zones;
  final List<CityRoundabout> roundabouts;
  final bool authoredBuildings;
}

(double, double)? clipCitySegment(Offset start, Offset ray, Rect bounds) =>
    clipMapSegment(MapPoint(start.dx, start.dy), MapPoint(ray.dx, ray.dy), (
      left: bounds.left,
      top: bounds.top,
      right: bounds.right,
      bottom: bounds.bottom,
    ));

class CityMapLoader {
  static const asset = 'assets/maps/el_tal_el_kebir.game.json';
  static const urbanScale = cityMapScale;
  static const townBounds = Rect.fromLTRB(
    cityMapWest * urbanScale,
    cityMapNorth * urbanScale,
    cityMapEast * urbanScale,
    cityMapSouth * urbanScale,
  );

  static Future<CityMapData> load({AssetBundle? bundle}) async {
    final source = await (bundle ?? rootBundle).loadString(asset);
    return compute(parse, source, debugLabel: 'El Tal map JSON');
  }

  static CityMapData parse(String source) {
    final data = jsonDecode(source) as Map<String, dynamic>;
    final dimensions = data['bounds_meters'] as Map<String, dynamic>;
    final width = _number(dimensions['width']);
    final depth = _number(dimensions['depth']);
    if (width <= 0 || depth <= 0 || width > 20000 || depth > 20000) {
      throw const FormatException('Invalid city map bounds');
    }

    final lines = [
      ..._lines(data['roads'], CityLayer.road, 7),
      ..._lines(data['waterways'], CityLayer.water, 12),
      ..._lines(data['railways'], CityLayer.rail, 3.6),
    ];
    if (!lines.any((line) => line.layer == CityLayer.road)) {
      throw const FormatException('City map has no roads');
    }
    final sourceBounds = Rect.fromCenter(
      center: Offset.zero,
      width: width * urbanScale,
      height: depth * urbanScale,
    );
    final bounds = sourceBounds.intersect(townBounds);
    if (bounds.isEmpty) {
      throw const FormatException('No map data inside El Tal town bounds');
    }
    Iterable<CityPlace> inTown(Object? raw) =>
        _places(raw).where((place) => bounds.contains(place.point));

    return CityMapData(
      name: _text(data['city']),
      coordinateScale: urbanScale,
      bounds: bounds,
      sourceBounds: sourceBounds,
      lines: List.unmodifiable(lines),
      neighborhoods: List.unmodifiable(inTown(data['neighborhoods'])),
      landmarks: List.unmodifiable(inTown(data['landmarks'])),
      buildings: List.unmodifiable(_buildings(data['buildings'], bounds)),
      shops: List.unmodifiable(_sites(data['shops'], bounds, 'shop')),
      hubs: List.unmodifiable(_sites(data['delivery_hubs'], bounds, 'hub')),
      parks: List.unmodifiable([
        for (final park in _objects(data['parks']))
          if (List<Offset>.unmodifiable(_points(park['points']))
              case final outline when outline.length >= 3)
            outline,
      ]),
      zones: List.unmodifiable(_zones(data['game_zones'], bounds)),
      roundabouts: List.unmodifiable(_roundabouts(data['roundabouts'], bounds)),
      authoredBuildings: data['schema_version'] == 4,
    );
  }

  static Iterable<CityMapSite> _sites(
    Object? raw,
    Rect bounds,
    String kind,
  ) sync* {
    for (final item in _objects(raw)) {
      final id = _text(item['id']), name = _text(item['name']);
      final point = _point(item['pos']);
      if (name.isEmpty || !bounds.contains(point)) continue;
      yield (
        id: id.isEmpty ? '$kind:${point.dx}:${point.dy}' : id,
        name: name,
        point: point,
        anchorShopId: _text(item['anchor_shop_id']),
      );
    }
  }

  static Iterable<CityMapZone> _zones(Object? raw, Rect bounds) sync* {
    for (final item in _objects(raw)) {
      final point = _point(item['pos']);
      final name = _text(item['name']);
      if (name.isEmpty || !bounds.contains(point)) continue;
      final hex = _text(item['color']).replaceFirst('#', '');
      final rgb = hex.length == 6 ? int.tryParse(hex, radix: 16) : null;
      yield (name: name, point: point, color: 0xff000000 | (rgb ?? 0xf6be64));
    }
  }

  static Iterable<CityRoundabout> _roundabouts(Object? raw, Rect bounds) sync* {
    for (final item in _objects(raw)) {
      final point = _point(item['pos']);
      final outer = _number(item['outerRadius']) * urbanScale;
      final inner = _number(item['innerRadius']) * urbanScale;
      if (!bounds.contains(point) || inner <= 0 || outer <= inner) continue;
      yield (point: point, innerRadius: inner, outerRadius: outer);
    }
  }

  static Iterable<CityFootprint> _buildings(Object? raw, Rect bounds) sync* {
    // A footprint may cross the town boundary without a vertex inside it.
    for (final item in _objects(raw)) {
      final outline = _points(item['points']).toList(growable: false);
      if (outline.length < 3) continue;
      if (!outline.any(bounds.contains)) {
        var coversCenter = false, crossesEdge = false;
        var a = outline.last;
        final center = bounds.center;
        for (final b in outline) {
          if (clipCitySegment(a, b - a, bounds) != null) {
            crossesEdge = true;
            break;
          }
          if ((a.dy > center.dy) != (b.dy > center.dy) &&
              center.dx <
                  a.dx + (center.dy - a.dy) * (b.dx - a.dx) / (b.dy - a.dy)) {
            coversCenter = !coversCenter;
          }
          a = b;
        }
        if (!crossesEdge && !coversCenter) continue;
      }
      yield (
        outline: List<Offset>.unmodifiable(outline),
        levels: (item['levels'] as num?)?.toInt() ?? 0,
      );
    }
  }

  static Iterable<CityLine> _lines(
    Object? raw,
    CityLayer layer,
    double defaultWidth,
  ) sync* {
    for (final item in _objects(raw)) {
      final points = _points(item['points']).toList(growable: false);
      final bridge = layer == CityLayer.road && item['bridge'] == true;
      final segments = switch (item['segments']) {
        final String encoded => _segments(encoded, bridge),
        _ => null,
      };
      if (segments == null && points.length < 2) continue;
      yield CityLine(
        layer: layer,
        points: points,
        width:
            (item['width'] as num?)?.toDouble().clamp(1, 150) ?? defaultWidth,
        name: _text(item['name']),
        type: _text(item['type']),
        bridge: bridge,
        preparedSegments: segments,
        preparedRibbons: _ribbons(item['ribbons'], segments?.length ?? 0),
      );
    }
  }

  static List<MapSegment> _segments(String encoded, bool bridge) {
    final bytes = ByteData.sublistView(base64Decode(encoded));
    final stride = bridge ? 48 : 32;
    if (bytes.lengthInBytes == 0 || bytes.lengthInBytes % stride != 0) {
      throw const FormatException('Invalid prepared city segments');
    }
    double at(int offset) => _number(bytes.getFloat64(offset, Endian.little));
    return [
      for (var i = 0; i < bytes.lengthInBytes; i += stride)
        (
          a: MapPoint(at(i), at(i + 8)),
          b: MapPoint(at(i + 16), at(i + 24)),
          yA: bridge ? at(i + 32) : 0.0,
          yB: bridge ? at(i + 40) : 0.0,
        ),
    ];
  }

  static List<({int start, int count, List<Offset> triangles})> _ribbons(
    Object? raw,
    int spanCount,
  ) {
    if (raw is! List) return const [];
    return [for (final row in raw) _ribbon(row, spanCount)];
  }

  static ({int start, int count, List<Offset> triangles}) _ribbon(
    Object? row,
    int spanCount,
  ) {
    if (row is! List ||
        row.length < 8 ||
        (row.length - 2) % 6 != 0 ||
        row[0] is! int ||
        row[1] is! int) {
      throw const FormatException('Invalid prepared road triangles');
    }
    final start = row[0] as int, count = row[1] as int;
    if (start < 0 || count < 1 || start + count > spanCount) {
      throw const FormatException('Invalid road triangle span range');
    }
    return (
      start: start,
      count: count,
      triangles: [
        for (var i = 2; i < row.length; i += 2)
          Offset(_number(row[i]), _number(row[i + 1])),
      ],
    );
  }

  static Iterable<CityPlace> _places(Object? raw) sync* {
    for (final item in _objects(raw)) {
      final type = _text(item['type']);
      yield (
        name: _text(item['name']),
        type: type == 'mosque' ? 'place_of_worship' : type,
        religion: type == 'mosque' ? 'muslim' : _text(item['religion']),
        point: _point(item['pos']),
        approximate: item['approximate'] == true,
      );
    }
  }

  static Iterable<Map<String, dynamic>> _objects(Object? raw) =>
      raw is List ? raw.whereType<Map<String, dynamic>>() : const [];

  static Iterable<Offset> _points(Object? raw) =>
      raw is List ? raw.map(_point) : const [];

  static Offset _point(Object? value) {
    if (value is! List || value.length != 2) {
      throw const FormatException('Expected an x/z coordinate pair');
    }
    return Offset(_number(value[0]), _number(value[1])) * urbanScale;
  }

  static double _number(Object? value) {
    if (value is! num || !value.isFinite) {
      throw const FormatException('Expected a finite map coordinate');
    }
    return value.toDouble();
  }

  static String _text(Object? value) => value is String ? value.trim() : '';
}
