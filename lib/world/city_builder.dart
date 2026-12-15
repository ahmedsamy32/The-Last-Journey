import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'city_map_geometry.dart';
import 'city_map_loader.dart';

part 'city_streets.dart';
part 'city_navigation.dart';

const cityWaterLevel = -.3;
const deliveryOfficeName = 'مكتب التوصيل';
const deliveryStreetName = 'شارع أحمد سامي';
const citySidewalkWidth = 2.0;
const citySidewalkHeight = .08;
const cityExitName = 'نهاية حدود التل الكبير';

String _normalizeArabic(String text) =>
    text.replaceAll(RegExp('[أإآ]'), 'ا').replaceAll('ى', 'ي');

enum CityProp {
  home,
  corner,
  block,
  mosque,
  deliveryOffice,
  bench,
  shelter,
  planter,
  hydrant,
  barrel,
  boxes,
  streetLight,
  apartment,
  terrace,
  tree,
  shop;

  bool get residential => this == home || this == corner || this == block;
}

class CitySpan {
  CitySpan(this.line, this.a, this.b, this.yA, this.yB)
    : delta = b - a,
      length = (b - a).distance;

  final CityLine line;
  final Offset a, b, delta;
  final double yA, yB, length;

  double along(Offset p) =>
      (((p.dx - a.dx) * delta.dx + (p.dy - a.dy) * delta.dy) /
              (length * length))
          .clamp(0.0, 1.0);
  Offset nearest(Offset p) => a + delta * along(p);
  double distance(Offset p) => (nearest(p) - p).distance;
  double heightAt(Offset p) => yA + (yB - yA) * along(p);
  double get yaw => math.atan2(delta.dx, delta.dy);
  Rect get bounds => Rect.fromPoints(a, b).inflate(line.width / 2 + 1);
}

class CityRoadRibbon {
  const CityRoadRibbon(this.spans, this.triangles);

  final List<CitySpan> spans;
  final List<Offset> triangles;
}

/// A render tile within the 72-unit spatial index. Geometry is world-space.
class CityRenderTile {
  CityRenderTile(this.area, this.bounds, this.ground, this.spans, this.green);

  final Rect area, bounds;
  final Float32List ground;
  final List<CitySpan> spans;
  final List<MapPoint> green;
}

class CityPlacement {
  CityPlacement(
    this.kind,
    this.point,
    this.width,
    this.height,
    this.depth, {
    this.yaw = 0,
    this.solid = false,
    this.name = '',
    this.siteId,
  });

  final CityProp kind;
  final Offset point;
  final double width, height, depth, yaw;
  final bool solid;
  final String name;
  final String? siteId;

  double get radius => math.sqrt(width * width + depth * depth) / 2;

  Offset get _front => Offset(math.sin(yaw), math.cos(yaw));
  Offset get shelterWaitingPoint => point - _front * .10;
  Offset get _right => Offset(math.cos(yaw), -math.sin(yaw));
  static double _dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;

  bool _overlaps(CityPlacement other) {
    final delta = other.point - point;
    if (delta.distance >= radius + other.radius + .15) return false;
    final x = _right, z = _front, ox = other._right, oz = other._front;
    for (final axis in [x, z, ox, oz]) {
      final extent =
          width * _dot(x, axis).abs() +
          depth * _dot(z, axis).abs() +
          other.width * _dot(ox, axis).abs() +
          other.depth * _dot(oz, axis).abs();
      if (_dot(delta, axis).abs() >= extent / 2 + .15) return false;
    }
    return true;
  }

  bool _meetsRoad(CitySpan span, double margin) {
    final x = _right, z = _front;
    final start = span.a - point;
    return clipCitySegment(
          Offset(_dot(start, x), _dot(start, z)),
          Offset(_dot(span.delta, x), _dot(span.delta, z)),
          Rect.fromCenter(
            center: Offset.zero,
            width: width,
            height: depth,
          ).inflate(span.line.width / 2 + margin),
        ) !=
        null;
  }

  bool contains(Offset other, double padding) {
    final delta = other - point;
    final sin = math.sin(yaw), cos = math.cos(yaw);
    return (delta.dx * cos - delta.dy * sin).abs() < width / 2 + padding &&
        (delta.dx * sin + delta.dy * cos).abs() < depth / 2 + padding;
  }
}

typedef CityStop = ({String name, Offset point, Offset roadPoint});

enum CityDeliverySiteKind { house, shop, depot }

class CityDeliverySite {
  const CityDeliverySite(this.id, this.kind, this.stop, this.building);

  static const zoneRadius = 2.25;
  final String id;
  final CityDeliverySiteKind kind;
  final CityStop stop;
  final CityPlacement building;
}

typedef CityStart = ({Offset point, double yaw});

typedef DeliveryOffice = ({
  CityPlacement storefront,
  CityStop pickup,
  CityStart player,
  CityStart vehicle,
  Offset sign,
});

class CityBuilder {
  CityBuilder(this.data) {
    for (final line in data.lines) {
      final prepared =
          line.preparedSegments ??
          splitMapLine(
            [for (final point in line.points) MapPoint(point.dx, point.dy)],
            (
              left: data.bounds.left,
              top: data.bounds.top,
              right: data.bounds.right,
              bottom: data.bounds.bottom,
            ),
            data.coordinateScale,
            bridge: line.bridge,
          );
      final lineSpans = <CitySpan>[];
      for (final segment in prepared) {
        final span = CitySpan(
          line,
          Offset(segment.a.x, segment.a.y),
          Offset(segment.b.x, segment.b.y),
          segment.yA,
          segment.yB,
        );
        lineSpans.add(span);
        spans.add(span);
        _network.add(span, span.bounds);
        if (line.layer == CityLayer.road) {
          _roads.add(span);
          if (line.bridge) _bridges.add(span, span.bounds);
        }
      }
      for (final ribbon in line.preparedRibbons) {
        final members = lineSpans.sublist(
          ribbon.start,
          ribbon.start + ribbon.count,
        );
        final mesh = CityRoadRibbon(members, ribbon.triangles);
        for (final span in members) {
          _ribbons[span] = mesh;
        }
      }
    }
    if (_roads.isEmpty) {
      throw const FormatException('No roads inside city bounds');
    }

    _streets = _CityStreets(this);
    for (final place in data.landmarks.where(
      (p) => p.type == 'traffic_signals',
    )) {
      _signals.add(place.point);
    }
    final centerStation = data.landmarks
        .where(
          (site) => site.type == 'station' && data.bounds.contains(site.point),
        )
        .firstOrNull;
    final station = centerStation?.point ?? Offset.zero;
    final main = _roads
        .where(
          (road) =>
              !road.line.bridge &&
              const {'trunk', 'primary', 'secondary'}.contains(road.line.type),
        )
        .toList();
    final stationRoad = _closest(station, main.isEmpty ? _roads : main);
    _connected = _connectedRoads(stationRoad, _streets.nodes);
    // Keep delivery indices tied to the station route for existing saves.
    stops = List.unmodifiable(_buildStops(stationRoad.nearest(station)));

    final namedSpans = _roads
        .where(
          (road) =>
              !road.line.bridge &&
              _normalizeArabic(road.line.name).contains('احمد سامي'),
        )
        .toList();
    final namedLine = namedSpans.firstOrNull?.line;
    final origin = namedLine == null
        ? station
        : _streetMidpoint(namedSpans.where((span) => span.line == namedLine));
    final road = namedSpans.isEmpty
        ? stationRoad
        : _closest(origin, namedSpans);
    final point = road.nearest(origin);
    final side = Offset(-road.delta.dy, road.delta.dx) / road.length;
    garage = (point: point + side * (road.line.width * .22), yaw: road.yaw);
    deliveryOffice = _placeDeliveryOffice(origin, namedSpans);
    start = deliveryOffice?.player ?? (point: point, yaw: road.yaw);
    _populate();
    _renderTiles = _buildRenderTiles();
    navigation = CityNavigation._(this);
  }

  late final CityNavigation navigation;
  static const chunkSize = 72.0;
  static const renderTileSize = chunkSize / 3;
  final CityMapData data;
  final spans = <CitySpan>[];
  final _ribbons = <CitySpan, CityRoadRibbon>{};
  final _roads = <CitySpan>[];
  final _network = _CityGrid<CitySpan>();
  final _bridges = _CityGrid<CitySpan>();
  final _placements = _CityGrid<CityPlacement>();
  late final _CityGrid<CityRenderTile> _renderTiles;
  final _renderChunks = <(int, int), List<CityRenderTile>>{};
  final _deliverySites = <String, CityDeliverySite>{};
  final _deliveryGrid = _CityGrid<CityDeliverySite>();
  late final Set<CitySpan> _connected;
  late final _CityStreets _streets;
  final _signals = <Offset>[];

  double redSignalDistance(Offset point, Offset forward, double seconds) {
    var closest = double.infinity;
    for (final signal in _signals) {
      final delta = signal - point;
      if (delta.distanceSquared > 22 * 22) continue;
      final along = delta.dx * forward.dx + delta.dy * forward.dy;
      final across = (delta.dx * forward.dy - delta.dy * forward.dx).abs();
      if (along <= 0 || across > 4.5) continue;
      final eastWest = forward.dx.abs() > forward.dy.abs();
      final eastWestGreen = (seconds ~/ 12).isEven;
      if (eastWest != eastWestGreen) closest = math.min(closest, along);
    }
    return closest;
  }

  late final CityStart start, garage;
  late final DeliveryOffice? deliveryOffice;
  late final List<CityStop> stops;

  Iterable<CitySpan> nearbySpans(
    Offset point,
    double distance, {
    bool Function(Rect)? visibleCell,
  }) => _network.query(
    Rect.fromCircle(center: point, radius: distance),
    visibleCell: visibleCell,
  );

  Iterable<CityPlacement> nearbyProps(
    Offset point,
    double distance, {
    bool Function(Rect)? visibleCell,
  }) => _placements.query(
    Rect.fromCircle(center: point, radius: distance),
    visibleCell: visibleCell,
  );

  Iterable<CityRenderTile> nearbyRenderTiles(
    Offset point,
    double distance, {
    bool Function(Rect)? visibleCell,
  }) => _renderTiles.query(
    Rect.fromCircle(center: point, radius: distance),
    visibleCell: visibleCell,
  );

  List<CityRenderTile> renderChunk(CityRenderTile tile) {
    final center = tile.area.center;
    return _renderChunks[(
      (center.dx / chunkSize).floor(),
      (center.dy / chunkSize).floor(),
    )]!;
  }

  _CityGrid<CityRenderTile> _buildRenderTiles() {
    const tile = renderTileSize;
    final members = <(int, int), List<CitySpan>>{};
    for (final span in spans) {
      if (span.line.layer == CityLayer.road &&
          !span.line.bridge &&
          !_ribbons.containsKey(span)) {
        final width = span.line.width / 2;
        final inside = data.bounds.deflate(width);
        if (inside.contains(span.a) && inside.contains(span.b)) {
          final side =
              Offset(-span.delta.dy, span.delta.dx) * (width / span.length);
          final a = span.a + side, b = span.b + side;
          final c = span.b - side, d = span.a - side;
          _ribbons[span] = CityRoadRibbon([span], [a, b, c, a, c, d]);
        }
      }
      final middle = (span.a + span.b) / 2;
      (members[((middle.dx / tile).floor(), (middle.dy / tile).floor())] ??= [])
          .add(span);
    }
    final bounds = data.bounds;
    final index = _CityGrid<CityRenderTile>();
    final green = _greenGround();
    final samples = <Offset, double>{};
    for (
      var x = (bounds.left / tile).floor();
      x < (bounds.right / tile).ceil();
      x++
    ) {
      for (
        var z = (bounds.top / tile).floor();
        z < (bounds.bottom / tile).ceil();
        z++
      ) {
        final area = Rect.fromLTWH(
          x * tile,
          z * tile,
          tile,
          tile,
        ).intersect(bounds);
        final surfaces = members[(x, z)] ?? const <CitySpan>[];
        var extent = area;
        for (final span in surfaces) {
          extent = extent.expandToInclude(
            span.bounds.inflate(citySidewalkWidth),
          );
        }
        final water = nearbySpans(area.center, tile + 18).any(
          (span) =>
              span.line.layer == CityLayer.water &&
              span.distance(area.center) < span.line.width / 2 + tile,
        );
        final divisions = water ? 6 : 2;
        final ground = Float32List(divisions * divisions * 18);
        var write = 0;
        void vertex(Offset at) {
          ground[write++] = at.dx;
          ground[write++] = water
              ? samples.putIfAbsent(at, () => terrainHeight(at))
              : -.035;
          ground[write++] = at.dy;
        }

        for (var row = 0; row < divisions; row++) {
          final t = area.top + area.height * row / divisions;
          final b = area.top + area.height * (row + 1) / divisions;
          for (var col = 0; col < divisions; col++) {
            final l = area.left + area.width * col / divisions;
            final r = area.left + area.width * (col + 1) / divisions;
            final nw = Offset(l, t), ne = Offset(r, t);
            final sw = Offset(l, b), se = Offset(r, b);
            vertex(nw);
            vertex(sw);
            vertex(se);
            vertex(nw);
            vertex(se);
            vertex(ne);
          }
        }
        final tileBounds = (
          left: area.left,
          top: area.top,
          right: area.right,
          bottom: area.bottom,
        );
        final greening = <MapPoint>[];
        for (final triangle in green.query(area)) {
          final clipped = clipMapPolygon(triangle, tileBounds);
          for (var j = 1; j + 1 < clipped.length; j++) {
            greening.addAll([clipped.first, clipped[j], clipped[j + 1]]);
          }
        }
        final renderTile = CityRenderTile(
          area,
          extent,
          ground,
          surfaces,
          greening,
        );
        index.add(renderTile, extent);
        final center = area.center;
        final key = (
          (center.dx / chunkSize).floor(),
          (center.dy / chunkSize).floor(),
        );
        (_renderChunks[key] ??= []).add(renderTile);
      }
    }
    return index;
  }

  _CityGrid<List<MapPoint>> _greenGround() {
    final index = _CityGrid<List<MapPoint>>();
    final outlines = [
      ...data.parks,
      for (final circle in data.roundabouts)
        [
          for (var i = 0; i < 16; i++)
            circle.point +
                Offset.fromDirection(i * math.pi / 8, circle.innerRadius),
        ],
    ];
    for (final outline in outlines) {
      final polygon = [for (final p in outline) MapPoint(p.dx, p.dy)];
      for (final triangle in triangulateMapPolygon(polygon)) {
        index.add(
          triangle,
          _outlineBounds([for (final p in triangle) Offset(p.x, p.y)]),
        );
      }
    }
    return index;
  }

  Iterable<CityDeliverySite> get deliverySites => _deliverySites.values;
  CityDeliverySite? deliverySite(String id) => _deliverySites[id];
  Iterable<CityDeliverySite> nearbyDeliverySites(
    Offset point,
    double distance,
  ) => _deliveryGrid.query(Rect.fromCircle(center: point, radius: distance));
  CityRoadRibbon? roadRibbon(CitySpan span) => _ribbons[span];

  List<CityExit> get exits => _streets.exits;
  CityJunction? junctionAt(Offset p, {double currentY = 0}) =>
      currentY > .03 ? null : _streets.junctions[_roadNode(p)];
  List<CitySidewalk> sidewalks(CitySpan span) =>
      _streets.sidewalks[span] ?? const [];

  CitySpan? roadAt(Offset p, {double margin = 0, double? currentY}) {
    CitySpan? ground, deck;
    var groundDistance = double.infinity, deckDistance = double.infinity;
    for (final span in nearbySpans(p, 12 + margin.abs())) {
      if (span.line.layer != CityLayer.road) continue;
      final distance = span.distance(p);
      if (distance > span.line.width / 2 + margin) continue;
      if (span.line.bridge) {
        if (distance < deckDistance) {
          deck = span;
          deckDistance = distance;
        }
      } else if (distance < groundDistance) {
        ground = span;
        groundDistance = distance;
      }
    }
    if (deck == null || ground == null) return ground ?? deck;
    // At the ramp seam the adjacent ground span's rounded end also covers
    // the ramp. Follow its interior before comparing stacked carriageways.
    final t = ground.along(p);
    if ((t == 0 || t == 1) &&
        deckDistance + .05 < groundDistance &&
        _sharesRampEnd(ground, deck)) {
      return deck;
    }
    final y = currentY ?? 0;
    final deckGap = (deck.heightAt(p) - y).abs();
    final groundGap = (ground.heightAt(p) - y).abs();
    if ((deckGap - groundGap).abs() > .01) {
      return deckGap < groundGap ? deck : ground;
    }
    return deckDistance < groundDistance ? deck : ground;
  }

  static bool _sharesRampEnd(CitySpan ground, CitySpan deck) =>
      [ground.a, ground.b].any(
        (p) =>
            (_roadNode(p) == _roadNode(deck.a) && deck.yA < .05) ||
            (_roadNode(p) == _roadNode(deck.b) && deck.yB < .05),
      );

  bool nearWater(Offset p) => nearbySpans(p, 40).any(
    (span) =>
        span.line.layer == CityLayer.water &&
        span.distance(p) < span.line.width / 2 + 25,
  );

  String streetName(Offset p, {double? currentY}) {
    final street = roadAt(p, currentY: currentY)?.line.name;
    if (street != null && street.isNotEmpty) return street;
    CitySpan? best;
    var distance = 55.0;
    for (final span in nearbySpans(p, distance)) {
      if (span.line.layer != CityLayer.road || span.line.name.isEmpty) continue;
      final d = span.distance(p);
      if (d < distance) {
        best = span;
        distance = d;
      }
    }
    return best?.line.name ?? '';
  }

  String districtName(Offset p) {
    CityPlace? nearest;
    var best = 650.0;
    for (final place in data.neighborhoods) {
      final distance = (place.point - p).distance;
      if (distance < best) {
        nearest = place;
        best = distance;
      }
    }
    return nearest?.name ?? data.name;
  }

  double elevation(Offset p, {bool driving = false, double? currentY}) {
    final road = roadAt(p, currentY: currentY);
    if (road != null &&
        !(road.line.bridge &&
            currentY != null &&
            road.heightAt(p) > currentY + .65)) {
      return road.heightAt(p);
    }
    for (final span in nearbySpans(p, 16)) {
      if (sidewalks(span).any((walk) => walk.contains(span, p))) {
        return citySidewalkHeight;
      }
    }
    return terrainHeight(p);
  }

  Offset clampPosition(Offset p, double radius) {
    // Rect.contains excludes the right and bottom edges. Keep the collider
    // slightly inside on all four sides.
    final safe = data.bounds.deflate(radius + .02);
    return Offset(
      p.dx.clamp(safe.left, safe.right),
      p.dy.clamp(safe.top, safe.bottom),
    );
  }

  double terrainHeight(Offset p) {
    var height = -.035;
    for (final span in nearbySpans(p, 18)) {
      if (span.line.layer != CityLayer.water) continue;
      final distance = span.distance(p);
      final bank = (span.line.width / 2 + 1.5 - distance).clamp(0.0, 2.0);
      height = math.min(height, -.035 - bank * .34);
    }
    return height;
  }

  bool blocked(Offset p, double radius, {double? currentY}) {
    if (!data.bounds.deflate(radius).contains(p) ||
        exits.any((exit) => exit.blocks(p, radius))) {
      return true;
    }
    if (nearbyProps(
      p,
      radius + 1,
    ).any((prop) => prop.solid && prop.contains(p, radius))) {
      return true;
    }
    final road = roadAt(p, currentY: currentY);
    final onBridge =
        road != null &&
        road.line.bridge &&
        (currentY == null || road.heightAt(p) <= currentY + .65);
    return nearbySpans(p, radius + 12).any((span) {
      final distance = span.distance(p);
      return distance < span.line.width / 2 + radius &&
          (span.line.layer == CityLayer.water && !onBridge ||
              span.line.layer == CityLayer.rail &&
                  (road == null || road.line.bridge && !onBridge));
    });
  }

  bool supportsCurb(Offset p, double clearance) => nearbySpans(p, 16).any(
    (span) =>
        sidewalks(span)
            .any((walk) => walk.contains(span, p, wheelClearance: clearance)),
  );

  bool cameraBlocked(Offset p, double y) {
    if (_placements.anyIn(
      Rect.fromCircle(center: p, radius: 1),
      (prop) => prop.solid && y < prop.height + .15 && prop.contains(p, .15),
    )) {
      return true;
    }
    if (y < .5 || y > 2.65) return false;
    return _bridges.anyIn(
      Rect.fromCircle(center: p, radius: .22),
      (span) =>
          (span.heightAt(p) - y).abs() < .22 &&
          span.distance(p) < span.line.width / 2,
    );
  }

  CityStop stopAt(int index) =>
      (index == 0 ? deliveryOffice?.pickup : null) ??
      stops[index % stops.length];

  static Offset _streetMidpoint(Iterable<CitySpan> spans) {
    var remaining = spans.fold(0.0, (total, span) => total + span.length) / 2;
    for (final span in spans) {
      if (remaining <= span.length) {
        return span.a + span.delta * (remaining / span.length);
      }
      remaining -= span.length;
    }
    return spans.last.b;
  }

  DeliveryOffice? _placeDeliveryOffice(
    Offset origin,
    List<CitySpan> namedSpans,
  ) {
    final candidates =
        (namedSpans.isEmpty ? _connected : namedSpans)
            .where(
              (span) =>
                  !span.line.bridge &&
                  span.line.width >= 5 &&
                  span.length >= 12,
            )
            .toList()
          ..sort((a, b) {
            int roadPriority(CitySpan span) =>
                const {'trunk', 'primary', 'secondary'}.contains(span.line.type)
                ? 0
                : 1;
            final priority = namedSpans.isEmpty
                ? roadPriority(a).compareTo(roadPriority(b))
                : 0;
            return priority == 0
                ? a.distance(origin).compareTo(b.distance(origin))
                : priority;
          });

    for (final road in candidates) {
      final forward = road.delta / road.length;
      final rightLane = Offset(-forward.dy, forward.dx);
      final edge = road.line.width / 2;
      final projected = road.along(origin) * road.length;
      final anchors = {
        for (final shift in [0.0, 6.0, -6.0, 12.0, -12.0])
          (projected + shift).clamp(5.0, road.length - 5),
      };
      for (final along in anchors) {
        final center = road.a + forward * along;
        for (final side in [1.0, -1.0]) {
          final away = rightLane * side;
          final heading = forward * side;
          final storefront = CityPlacement(
            CityProp.deliveryOffice,
            center + away * (edge + 7.0),
            8.4,
            5.2,
            5.6,
            // The storefront mesh has its doors on local -Z.
            yaw: math.atan2(away.dx, away.dy),
            solid: true,
            name: deliveryOfficeName,
          );
          final pickup = center + away * (edge + citySidewalkWidth + .85);
          final player = pickup - heading * 3.1;
          final vehicle = center + away * (edge * .52);
          final crates = CityPlacement(
            CityProp.boxes,
            pickup + heading * 5.2 + away * .75,
            .91,
            .62,
            .72,
            yaw: storefront.yaw,
          );
          final lane = roadAt(vehicle, margin: -.55);
          if (_inIntersection(pickup, .8) ||
              _inIntersection(player, .42) ||
              _inIntersection(crates.point, crates.radius) ||
              _inIntersection(vehicle, .55) ||
              !_clearSite(storefront.point, storefront.radius) ||
              !_clearSite(pickup, .80) ||
              !_clearSite(player, .42) ||
              !_clearSite(crates.point, crates.radius) ||
              lane == null ||
              lane.line.bridge ||
              (namedSpans.isNotEmpty && lane.line != road.line) ||
              nearbySpans(vehicle, 13).any(
                (span) =>
                    span.line.layer != CityLayer.road &&
                    span.distance(vehicle) < span.line.width / 2 + 1.4,
              )) {
            continue;
          }
          if (!_addProp(storefront)) continue;
          _addProp(crates);
          final yaw = math.atan2(heading.dx, heading.dy);
          final approach = heading + away * .72;
          return (
            storefront: storefront,
            pickup: (
              name: deliveryOfficeName,
              point: pickup,
              roadPoint: pickup,
            ),
            player: (point: player, yaw: math.atan2(approach.dx, approach.dy)),
            vehicle: (point: vehicle, yaw: yaw),
            sign: storefront.point - away * (storefront.depth / 2 + .24),
          );
        }
      }
    }
    return null;
  }

  Iterable<List<Offset>> trafficPaths() sync* {
    final eligible = _connected.where(
      (s) => !s.line.bridge && s.line.width >= 7,
    );
    for (final chain in _streetChains(eligible)) {
      if (!chain.any((step) => step.span.distance(start.point) < 280)) continue;
      final centerline = [
        chain.first.start,
        for (final step in chain) step.end,
      ];
      final widths = {
        for (final step in chain) _roadNode(step.start): step.span.line.width,
      };
      for (final points in _clippedPaths(centerline, data.bounds.deflate(24))) {
        final circuit = _roadNode(points.first) == _roadNode(points.last);
        if (circuit) points.removeLast();
        if (points.length < 2) continue;
        var length = 0.0;
        final right = <Offset>[], left = <Offset>[];
        for (var i = 0; i < points.length; i++) {
          final before =
              points[i > 0
                  ? i - 1
                  : circuit
                  ? points.length - 1
                  : i];
          final after =
              points[i + 1 < points.length
                  ? i + 1
                  : circuit
                  ? 0
                  : i];
          length += (points[i] - before).distance;
          final forward = after - before;
          if (forward.distance < .04) continue;
          final width =
              widths[_roadNode(points[i])] ??
              roadAt(points[i])?.line.width ??
              7;
          final bias =
              Offset(-forward.dy, forward.dx) /
              forward.distance *
              (width * .21);
          right.add(points[i] + bias);
          left.add(points[i] - bias);
        }
        if (right.length < 2 || length < 27) continue;
        if (circuit) {
          yield right;
          yield left.reversed.toList();
        } else {
          yield [...right, ...left.reversed];
        }
      }
    }
  }

  Iterable<List<_StreetStep>> _streetChains(Iterable<CitySpan> roads) sync* {
    final eligible = roads.toSet();
    final used = <CitySpan>{};
    CitySpan? continuation(CitySpan from, Offset at) {
      final spokes = _streets.nodes[_roadNode(at)]!;
      final incoming = -_awayFrom(from, at);
      CitySpan? best;
      var bestScore = -.4;
      for (final next in spokes) {
        if (next == from || !eligible.contains(next)) continue;
        final sameWay = next.line == from.line;
        final sameName =
            from.line.name.isNotEmpty && next.line.name == from.line.name;
        final direction = _awayFrom(next, at);
        final straight =
            incoming.dx * direction.dx + incoming.dy * direction.dy;
        final unsignedContinuation =
            from.line.type == next.line.type &&
            (from.line.name.isEmpty || next.line.name.isEmpty) &&
            (spokes.length == 2 || straight > .88);
        if (!sameWay && !sameName && !unsignedContinuation) continue;
        final score =
            straight +
            (sameWay
                ? 4
                : sameName
                ? 2
                : 0);
        if (score > bestScore) {
          bestScore = score;
          best = next;
        }
      }
      return best;
    }

    for (final seed in eligible) {
      if (!used.add(seed)) continue;
      List<_StreetStep> extend(Offset at) {
        final steps = <_StreetStep>[];
        var last = seed;
        while (true) {
          final next = continuation(last, at);
          if (next == null ||
              used.contains(next) ||
              continuation(next, at) != last) {
            break;
          }
          used.add(next);
          final reversed = _roadNode(next.b) == _roadNode(at);
          final step = (span: next, reversed: reversed);
          steps.add(step);
          at = step.end;
          last = next;
        }
        return steps;
      }

      final before = extend(seed.a);
      yield [
        for (final step in before.reversed)
          (span: step.span, reversed: !step.reversed),
        (span: seed, reversed: false),
        ...extend(seed.b),
      ];
    }
  }

  Set<CitySpan> _connectedRoads(
    CitySpan origin,
    Map<(int, int), List<CitySpan>> links,
  ) {
    final connected = <CitySpan>{origin};
    final queue = <CitySpan>[origin];
    for (var i = 0; i < queue.length; i++) {
      final road = queue[i];
      for (final point in [road.a, road.b]) {
        for (final other in links[_roadNode(point)] ?? const <CitySpan>[]) {
          if ((road.heightAt(point) - other.heightAt(point)).abs() < .15 &&
              connected.add(other)) {
            queue.add(other);
          }
        }
      }
      // Authored road ends can meet a lane between its prepared vertices.
      for (final other in _network.query(road.bounds)) {
        if (other.line.layer == CityLayer.road &&
            !connected.contains(other) &&
            road.bounds.overlaps(other.bounds) &&
            _sameGradeJunction(road, other)) {
          connected.add(other);
          queue.add(other);
        }
      }
    }
    return connected;
  }

  bool _sameGradeJunction(CitySpan a, CitySpan b) {
    bool passable(Offset p) {
      final height = a.heightAt(p);
      return (height - b.heightAt(p)).abs() < .15 &&
          !blocked(p, .32, currentY: height);
    }

    double cross(Offset u, Offset v) => u.dx * v.dy - u.dy * v.dx;
    final turn = cross(a.delta, b.delta);
    if (turn.abs() > 1e-8) {
      final gap = b.a - a.a;
      final alongA = cross(gap, b.delta) / turn;
      final alongB = cross(gap, a.delta) / turn;
      if (alongA >= 0 &&
          alongA <= 1 &&
          alongB >= 0 &&
          alongB <= 1 &&
          passable(a.a + a.delta * alongA)) {
        return true;
      }
    }
    for (final (from, to) in [(a, b), (b, a)]) {
      for (final p in [from.a, from.b]) {
        if (to.distance(p) < to.line.width / 2 - .5 && passable(p)) {
          return true;
        }
      }
    }
    return false;
  }

  List<CityStop> _buildStops(Offset routeOrigin) {
    final roads = _connected
        .where((road) => !road.line.bridge)
        .toList(growable: false);
    final accessible = roads.isEmpty ? _roads : roads;
    final candidates = <CityStop>[];

    void add(String name, Offset point, {bool uniqueName = true}) {
      if (name.isEmpty ||
          !data.bounds.contains(point) ||
          uniqueName && candidates.any((stop) => stop.name == name)) {
        return;
      }
      final road = _closest(point, accessible);
      final roadPoint = road.nearest(point);
      if ((roadPoint - point).distance > 155 * data.coordinateScale ||
          blocked(roadPoint, .32) ||
          candidates.any(
            (stop) =>
                (stop.roadPoint - roadPoint).distance <
                32 * data.coordinateScale,
          )) {
        return;
      }
      candidates.add((name: name, point: point, roadPoint: roadPoint));
    }

    for (final place in [...data.landmarks, ...data.neighborhoods]) {
      if (place.type == 'traffic_signals') continue;
      final name = place.name.isNotEmpty
          ? place.name
          : switch (place.type) {
              'station' => 'المحطة',
              'marketplace' => 'السوق',
              _ => '',
            };
      add(name, place.point);
    }
    for (final road in accessible) {
      if (road.line.name.isNotEmpty &&
          !_normalizeArabic(road.line.name).contains('احمد سامي')) {
        add(road.line.name, (road.a + road.b) / 2);
      }
    }

    if (candidates.length < 2) {
      for (final road in accessible) {
        add('نقطة توصيل على الطريق', (road.a + road.b) / 2, uniqueName: false);
        if (candidates.length >= 2) break;
      }
    }
    if (candidates.isEmpty) {
      return [(name: data.name, point: routeOrigin, roadPoint: routeOrigin)];
    }
    final remaining = List<CityStop>.of(candidates);
    final ordered = <CityStop>[];
    var from = routeOrigin;
    while (remaining.isNotEmpty) {
      remaining.sort(
        (a, b) => (a.roadPoint - from).distanceSquared.compareTo(
          (b.roadPoint - from).distanceSquared,
        ),
      );
      final next = remaining.removeAt(0);
      ordered.add(next);
      from = next.roadPoint;
    }
    return ordered;
  }

  void _populate() {
    var i = 0;
    final frontages = <(CityPlacement, CitySpan)>[];
    final shops = <Offset>[];

    bool isShop(CitySpan road, Offset point, double depth) =>
        data.shops.isEmpty &&
        !road.line.bridge &&
        _connected.contains(road) &&
        const {'trunk', 'primary', 'secondary'}.contains(road.line.type) &&
        road.distance(point) <= road.line.width / 2 + depth / 2 + 7 &&
        !shops.any((other) => (other - point).distanceSquared < 34 * 34);

    bool addFrontage(CityPlacement building, CitySpan road) {
      if (!_addProp(building)) return false;
      frontages.add((building, road));
      if (building.kind == CityProp.shop) shops.add(building.point);
      return true;
    }

    for (final site in data.landmarks) {
      if (site.type != 'place_of_worship' || site.religion != 'muslim') {
        continue;
      }
      final road = _closest(site.point, _roads);
      final roadPoint = road.nearest(site.point);
      final side = Offset(-road.delta.dy, road.delta.dx) / road.length;
      final forward = road.delta / road.length;
      final candidates = [
        site.point,
        for (final distance in [9.0, 13.0, 17.0, 21.0])
          for (final along in [0.0, -8.0, 8.0, -15.0, 15.0])
            for (final sign in [1, -1])
              roadPoint +
                  side * (road.line.width / 2 + distance) * sign.toDouble() +
                  forward * along,
      ];
      for (final point in candidates) {
        if (_addProp(
          CityPlacement(
            CityProp.mosque,
            point,
            8.4,
            7.3,
            7.7,
            yaw: road.yaw,
            solid: true,
            name: site.name,
          ),
        )) {
          break;
        }
      }
    }
    for (final site in data.shops) {
      for (final (building, road) in _shopFrontages(site)) {
        if (addFrontage(building, road)) break;
      }
    }
    for (final site in data.buildings) {
      if (site.outline.length < 3) continue;
      final center = _outlineBounds(site.outline).center;
      final road = _closest(center, _roads);
      final yaw = road.yaw;
      final cos = math.cos(yaw), sin = math.sin(yaw);
      final rect = _outlineBounds([
        for (final p in site.outline)
          Offset(
            (p.dx - center.dx) * cos - (p.dy - center.dy) * sin,
            (p.dx - center.dx) * sin + (p.dy - center.dy) * cos,
          ),
      ]);
      if (rect.width < 3.5 || rect.height < 3.5 || rect.longestSide > 42) {
        continue;
      }
      final point =
          center +
          Offset(
            rect.center.dx * cos + rect.center.dy * sin,
            -rect.center.dx * sin + rect.center.dy * cos,
          );
      final side = Offset(-road.delta.dy, road.delta.dx) / road.length;
      final gap = point - road.nearest(point);
      final outward = (gap.dx * side.dx + gap.dy * side.dy) < 0 ? -side : side;
      final depth = rect.width * .90;
      final prop = isShop(road, point, depth)
          ? CityProp.shop
          : [CityProp.home, CityProp.corner, CityProp.block][i % 3];
      i++;
      addFrontage(
        CityPlacement(
          prop,
          point,
          rect.height * .90,
          site.levels > 0
              ? (site.levels * 2.9).clamp(3.1, 23)
              : 4.9 + (i % 4) * 1.3,
          depth,
          yaw: math.atan2(outward.dx, outward.dy),
          solid: true,
        ),
        road,
      );
    }
    i = 0;
    var lampSide = 1.0;
    for (final chain in _streetChains(
      _roads.where((road) => !road.line.bridge && road.line.width >= 5),
    )) {
      var offset = 6.5;
      for (final step in chain) {
        final span = step.span;
        final side = Offset(-span.delta.dy, span.delta.dx) / span.length;
        for (; offset < span.length; offset += 8.9) {
          final center =
              step.start + (step.end - step.start) * (offset / span.length);
          for (final sign in [-1, 1]) {
            final direction = side * sign.toDouble();
            final curb = span.line.width / 2;
            const depth = 7.0;
            final buildingPoint =
                center +
                direction * (curb + citySidewalkWidth + depth / 2 + .35);
            final facing = math.atan2(-direction.dx, -direction.dy);
            if (!data.authoredBuildings) {
              final prop = isShop(span, buildingPoint, depth)
                  ? CityProp.shop
                  : [CityProp.home, CityProp.corner, CityProp.block][i % 3];
              addFrontage(
                CityPlacement(
                  prop,
                  buildingPoint,
                  8.4,
                  5.7 + (i % 5),
                  depth,
                  // The three building meshes have their windows on local -Z.
                  yaw: facing + math.pi,
                  solid: true,
                ),
                span,
              );
            }
            var furniture = [
              (CityProp.bench, 1.9, .83, .72),
              (CityProp.planter, 1.7, .68, .58),
              (CityProp.hydrant, .35, .77, .35),
              (CityProp.barrel, .62, .92, .62),
              (CityProp.boxes, .80, .53, .65),
              (CityProp.shelter, 2.45, 2.15, 1.05),
            ][i++ % 6];
            if (furniture.$1 == CityProp.shelter &&
                nearbyProps(center, 13).any(
                  (p) =>
                      p.kind.residential &&
                      (p.point - buildingPoint).distanceSquared < 7 * 7,
                )) {
              furniture = (CityProp.bench, 1.9, .83, .72);
            }
            final point =
                center +
                direction * (curb + citySidewalkWidth - furniture.$4 / 2);
            if (!sidewalks(span).any((walk) => walk.contains(span, point))) {
              continue;
            }
            _addProp(
              CityPlacement(
                furniture.$1,
                point,
                furniture.$2,
                furniture.$3,
                furniture.$4,
                yaw:
                    furniture.$1 == CityProp.shelter ||
                        furniture.$1 == CityProp.bench
                    ? facing
                    : span.yaw,
              ),
            );
          }
        }
        offset -= span.length;
        // Alternating sides and the spacing check keep adjacent streetlights
        // apart even when a road way is split into several short spans.
        for (final walk in sidewalks(span)) {
          if (walk.side != lampSide || walk.end - walk.start < 1.4) continue;
          final center =
              span.a +
              span.delta * ((walk.start + walk.end) / (2 * span.length));
          final point =
              center +
              side *
                  (span.line.width / 2 + citySidewalkWidth - .28) *
                  walk.side;
          if (nearbyProps(point, 20).any(
            (prop) =>
                prop.kind == CityProp.streetLight &&
                (prop.point - point).distanceSquared < 20 * 20,
          )) {
            continue;
          }
          if (_addProp(
            CityPlacement(
              CityProp.streetLight,
              point,
              .78,
              4.65,
              .56,
              // The lamp head extends along local -Z in game coordinates.
              yaw: span.yaw - walk.side * math.pi / 2,
            ),
          )) {
            lampSide = -lampSide;
            break;
          }
        }
      }
    }
    _buildDeliverySites(frontages);
    if (data.authoredBuildings) _fillStreetGaps();
  }

  // Build only after delivery stops and IDs have been fixed. Protect the
  // entire walk from each shop door to its street, including older saves.
  void _fillStreetGaps() {
    final protected = _CityGrid<CityStop>();
    for (final stop in [
      ...stops,
      for (final site in deliverySites) site.stop,
    ]) {
      protected.add(
        stop,
        Rect.fromPoints(stop.point, stop.roadPoint).inflate(1.3),
      );
    }
    final parks = [
      for (final p in data.parks)
        if (p.isNotEmpty) _outlineBounds(p),
    ];
    bool place(CityPlacement prop) {
      final area = Rect.fromCircle(center: prop.point, radius: prop.radius);
      if (parks.any(area.overlaps) ||
          prop.contains(start.point, 2) ||
          data.roundabouts.any(
            (r) =>
                (r.point - prop.point).distance < r.outerRadius + prop.radius,
          ) ||
          protected.anyIn(area, (stop) {
            final ray = stop.roadPoint - stop.point;
            final delta = prop.point - stop.point;
            final t = ray.distanceSquared < .0001
                ? 0.0
                : ((delta.dx * ray.dx + delta.dy * ray.dy) /
                          ray.distanceSquared)
                      .clamp(0.0, 1.0);
            return (delta - ray * t).distance < prop.radius + 1.15;
          })) {
        return false;
      }
      return _addProp(prop);
    }

    // Use the road's local axes. Try a smaller frontage on narrow lots.
    var index = 0;
    for (final chain in _streetChains(
      _roads.where((r) => !r.line.bridge && r.line.width >= 4),
    )) {
      var along = 4.2;
      for (final step in chain) {
        final road = step.span;
        final tangent = (step.end - step.start) / road.length;
        final side = Offset(-tangent.dy, tangent.dx);
        for (; along < road.length; along += 8.8) {
          final center = step.start + tangent * along;
          for (final sign in [-1.0, 1.0]) {
            final normal = side * sign;
            final edge =
                center + normal * (road.line.width / 2 + citySidewalkWidth);
            final yaw = math.atan2(normal.dx, normal.dy);
            index++;
            final tall = (index * 17 + index ~/ 3) % 5 < 2;
            final kind = tall ? CityProp.apartment : CityProp.terrace;
            final height = (tall ? 11.9 : 8.6) + (index % 7) * .27;
            bool house(double width, double depth, double gap) => place(
              CityPlacement(
                kind,
                edge + normal * (depth / 2 + gap),
                width,
                height,
                depth,
                yaw: yaw,
                solid: true,
              ),
            );
            if (index % 9 != 0 &&
                (house(8.25, 7.2, .65) || house(6.1, 5.8, 1.05))) {
              continue;
            }
            if (index % 3 == 0 || index % 7 == 0) {
              place(
                CityPlacement(
                  CityProp.tree,
                  edge + normal * 1.85,
                  3.2,
                  4.8 + index % 3 * .47,
                  3.2,
                  yaw: yaw,
                ),
              );
            }
          }
        }
        along -= road.length;
      }
    }

    // A second pass can add shade behind narrow or irregular street lots.
    // Keep building placement independent of these ornamental trees.
    for (final road in _roads) {
      if (road.line.bridge || road.length < 10) continue;
      final normal = Offset(-road.delta.dy, road.delta.dx) / road.length;
      for (var along = 5.0; along < road.length; along += 16) {
        final point = road.a + road.delta * (along / road.length);
        for (final sign in [-1.0, 1.0]) {
          final pos = point + normal * (sign * (road.line.width / 2 + 6.1));
          if (nearbyProps(pos, 8).any(
            (p) => p.kind == CityProp.tree && (p.point - pos).distance < 7,
          )) {
            continue;
          }
          place(
            CityPlacement(CityProp.tree, pos, 3.9, 5.65, 3.9, yaw: road.yaw),
          );
        }
      }
    }
  }

  Iterable<(CityPlacement, CitySpan)> _shopFrontages(CityMapSite site) sync* {
    const radius = 52.0;
    const width = 5.8, depth = 4.4;
    final roads =
        nearbySpans(site.point, radius)
            .where(
              (span) =>
                  span.line.layer == CityLayer.road &&
                  !span.line.bridge &&
                  span.distance(site.point) <= radius,
            )
            .toList()
          ..sort(
            (a, b) => a.distance(site.point).compareTo(b.distance(site.point)),
          );
    for (final road in roads) {
      final forward = road.delta / road.length;
      final side = Offset(-forward.dy, forward.dx);
      final along = road.along(site.point) * road.length;
      final across = site.point - road.nearest(site.point);
      final preferred = across.dx * side.dx + across.dy * side.dy < 0 ? -1 : 1;
      final setback = road.line.width / 2 + citySidewalkWidth + depth / 2 + .8;
      for (final shift in [0.0, -4.0, 4.0, -8.0, 8.0]) {
        final base = road.a + forward * (along + shift).clamp(0.0, road.length);
        for (final sign in [preferred, -preferred]) {
          final outward = side * sign.toDouble();
          final point = base + outward * setback;
          if ((point - site.point).distanceSquared > radius * radius) continue;
          yield (
            CityPlacement(
              CityProp.shop,
              point,
              width,
              4.2,
              depth,
              yaw: math.atan2(outward.dx, outward.dy),
              solid: true,
              name: site.name,
              siteId: site.id,
            ),
            road,
          );
        }
      }
    }
  }

  void _buildDeliverySites(List<(CityPlacement, CitySpan)> frontages) {
    void add(CityDeliverySite site) {
      if (_deliverySites.containsKey(site.id)) return;
      _deliverySites[site.id] = site;
      _deliveryGrid.add(
        site,
        Rect.fromCircle(center: site.stop.point, radius: .01),
      );
    }

    if (deliveryOffice case final office?) {
      add(
        CityDeliverySite(
          'depot',
          CityDeliverySiteKind.depot,
          office.pickup,
          office.storefront,
        ),
      );
    }
    var houses = 0, shops = 0;
    for (final (building, road) in frontages) {
      if (road.line.bridge || !_connected.contains(road)) continue;
      final shop = building.kind == CityProp.shop;
      final outward = Offset(math.sin(building.yaw), math.cos(building.yaw));
      final across = Offset(outward.dy, -outward.dx);
      final entrance = building.point - outward * (building.depth / 2 + .65);
      final step = math.min(1.6, building.width * .24);
      for (final side in [0.0, -step, step]) {
        final point = entrance + across * side;
        final roadPoint = road.nearest(point);
        if (!data.bounds.deflate(.5).contains(point) ||
            (roadPoint - point).distanceSquared > 24 * 24 ||
            [0.0, .25, .50, .75, 1.0].any(
              (t) =>
                  blocked(Offset.lerp(point, roadPoint, t)!, .32, currentY: 0),
            )) {
          continue;
        }
        final number = shop ? ++shops : ++houses;
        final label = shop
            ? ['بقالة', 'مخبز', 'متجر'][(number - 1) % 3]
            : 'منزل';
        final name = building.name.isEmpty ? '$label $number' : building.name;
        add(
          CityDeliverySite(
            building.siteId ??
                '${building.kind.name}:${(building.point.dx * 1000).round()}:${(building.point.dy * 1000).round()}',
            shop ? CityDeliverySiteKind.shop : CityDeliverySiteKind.house,
            (name: name, point: point, roadPoint: roadPoint),
            building,
          ),
        );
        break;
      }
    }
    for (final hub in data.hubs) {
      if (_deliverySites[hub.anchorShopId] case final shop?) {
        add(
          CityDeliverySite(hub.id, CityDeliverySiteKind.depot, (
            name: hub.name,
            point: shop.stop.point,
            roadPoint: shop.stop.roadPoint,
          ), shop.building),
        );
      }
    }
  }

  bool _inIntersection(Offset point, double radius) => _streets.intersections
      .query(Rect.fromCircle(center: point, radius: radius))
      .any(
        (junction) =>
            (junction.point - point).distance <= junction.radius + radius,
      );

  bool _clearSite(Offset point, double radius) =>
      data.bounds.deflate(radius).contains(point) &&
      !nearbySpans(point, radius + 14).any(
        (span) => span.distance(point) < span.line.width / 2 + radius + .12,
      );

  bool _addProp(CityPlacement prop) {
    final radius = prop.radius;
    final p = prop.point;
    if (!_clearSite(p, radius) ||
        prop.solid &&
            prop.kind != CityProp.deliveryOffice &&
            nearbySpans(p, radius + citySidewalkWidth + 14).any(
              (span) =>
                  span.line.layer == CityLayer.road &&
                  prop._meetsRoad(span, citySidewalkWidth + .12),
            ) ||
        exits.any((exit) => exit.blocks(p, radius + 1)) ||
        nearbyProps(p, radius + .2).any(prop._overlaps)) {
      return false;
    }
    _placements.add(prop, Rect.fromCircle(center: p, radius: radius));
    return true;
  }

  static Rect _outlineBounds(List<Offset> outline) {
    var left = outline.first.dx,
        right = left,
        top = outline.first.dy,
        bottom = top;
    for (final point in outline.skip(1)) {
      left = math.min(left, point.dx);
      right = math.max(right, point.dx);
      top = math.min(top, point.dy);
      bottom = math.max(bottom, point.dy);
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  static CitySpan _closest(Offset point, Iterable<CitySpan> roads) =>
      roads.reduce((a, b) => a.distance(point) <= b.distance(point) ? a : b);
}

class _CityGrid<T> {
  final _cells = <(int, int), List<T>>{};

  Iterable<(int, int)> _keys(Rect bounds) sync* {
    const size = CityBuilder.chunkSize;
    for (
      var x = (bounds.left / size).floor();
      x <= (bounds.right / size).floor();
      x++
    ) {
      for (
        var z = (bounds.top / size).floor();
        z <= (bounds.bottom / size).floor();
        z++
      ) {
        yield (x, z);
      }
    }
  }

  void add(T item, Rect bounds) {
    for (final key in _keys(bounds)) {
      _cells.putIfAbsent(key, () => []).add(item);
    }
  }

  Set<T> query(Rect bounds, {bool Function(Rect)? visibleCell}) => {
    for (final key in _keys(bounds))
      if (_cells[key] case final items?
          when visibleCell == null ||
              visibleCell(
                Rect.fromLTWH(
                  key.$1 * CityBuilder.chunkSize,
                  key.$2 * CityBuilder.chunkSize,
                  CityBuilder.chunkSize,
                  CityBuilder.chunkSize,
                ),
              ))
        ...items,
  };

  bool anyIn(Rect bounds, bool Function(T) matches) {
    for (final key in _keys(bounds)) {
      if (_cells[key]?.any(matches) ?? false) return true;
    }
    return false;
  }
}
