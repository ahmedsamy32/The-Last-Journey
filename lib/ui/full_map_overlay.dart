import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../game/drive_game.dart';
import '../game/drive_world.dart';
import '../world/city_builder.dart';
import '../world/city_map_geometry.dart' show cityMapScale;
import '../world/city_map_loader.dart' show CityLayer, CityMapZone;
import 'drive_theme.dart';

const waypointColor = Color(0xffd2a5ff);
const _pickup = Color(0xff79e9c8);
const _dropOff = Color(0xffffc46c);
const _vehicle = Color(0xff78bfff);
const _shop = Color(0xffe895aa);
const _hub = Color(0xfff5d27e);

class FullMapOverlay extends StatefulWidget {
  const FullMapOverlay({super.key, required this.game});
  final DrivingGame game;

  @override
  State<FullMapOverlay> createState() => _FullMapOverlayState();
}

class _FullMapOverlayState extends State<FullMapOverlay> {
  final _transform = TransformationController();
  late final _paths = _loadMap();
  static Future<List<Path>>? _overview;
  late final _city = widget.game.city!;
  late final _shops = _city.data.shops.isEmpty
      ? [
          for (final site in _city.deliverySites)
            if (site.kind == CityDeliverySiteKind.shop) site.stop.point,
        ]
      : [
          for (final shop in _city.data.shops)
            _city.deliverySite(shop.id)?.building.point ?? shop.point,
        ];
  late final _hubs = {
    for (final hub in _city.data.hubs)
      _city.deliverySite(hub.id)?.stop.point ?? hub.point,
  };
  late final _parks = _outlinePath(_city.data.parks)
    ..addPath(_roundaboutPath(), Offset.zero);
  late final _buildings = _outlinePath(
    _city.data.buildings.map((building) => building.outline),
  );

  static Path _outlinePath(Iterable<List<Offset>> outlines) {
    final path = Path();
    for (final outline in outlines) {
      path.addPolygon(outline, true);
    }
    return path;
  }

  Path _roundaboutPath() {
    final path = Path();
    for (final circle in _city.data.roundabouts) {
      path.addOval(
        Rect.fromCircle(center: circle.point, radius: circle.innerRadius),
      );
    }
    return path;
  }

  static Future<List<Path>> _readOverview() async {
    final source = await rootBundle.loadString(
      'assets/maps/el_tal_el_kebir.overview.json',
    );
    return [
      for (final layer in jsonDecode(source) as List) _layerPath(layer as List),
    ];
  }

  static Path _layerPath(List lines) {
    final path = Path();
    for (final line in lines.cast<List>()) {
      if (line.isEmpty) continue;
      final points = line.cast<List>();
      path.moveTo(
        (points.first[0] as num) * cityMapScale,
        (points.first[1] as num) * cityMapScale,
      );
      for (final point in points.skip(1)) {
        path.lineTo(
          (point[0] as num) * cityMapScale,
          (point[1] as num) * cityMapScale,
        );
      }
    }
    return path;
  }

  Future<List<Path>> _loadMap() async {
    try {
      return await (_overview ??= _readOverview());
    } catch (error) {
      _overview = null;
      debugPrint('Could not load the city overview: $error');
      const layers = [CityLayer.water, CityLayer.road, CityLayer.rail];
      final paths = [for (final _ in layers) Path()];
      for (final span in widget.game.city!.spans) {
        paths[layers.indexOf(span.line.layer)]
          ..moveTo(span.a.dx, span.a.dy)
          ..lineTo(span.b.dx, span.b.dy);
      }
      return paths;
    }
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final city = game.city!;
    return Material(
      color: const Color(0xff111824),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final projection = _MapProjection(
            city.data.zones.isEmpty ? city.data.sourceBounds : city.data.bounds,
            constraints.biggest,
          );
          void center(Offset point, double zoom) {
            final focus = projection.project(point);
            final shift = projection.size.center(Offset.zero) - focus * zoom;
            _transform.value = Matrix4.identity()
              ..setEntry(0, 0, zoom)
              ..setEntry(1, 1, zoom)
              ..setEntry(0, 3, shift.dx)
              ..setEntry(1, 3, shift.dy);
          }

          void zoomBy(double factor) {
            final point = _transform.toScene(
              projection.size.center(Offset.zero),
            );
            center(
              projection.unproject(point),
              (_transform.value.getMaxScaleOnAxis() * factor).clamp(1.0, 90.0),
            );
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (event) => game.setWaypoint(
                  projection.unproject(_transform.toScene(event.localPosition)),
                ),
                child: InteractiveViewer(
                  transformationController: _transform,
                  boundaryMargin: const EdgeInsets.all(double.infinity),
                  maxScale: 90,
                  trackpadScrollCausesScale: true,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      FutureBuilder<List<Path>>(
                        future: _paths,
                        builder: (context, snapshot) => RepaintBoundary(
                          child: CustomPaint(
                            painter: _RoadPainter(
                              projection,
                              city.data.bounds,
                              snapshot.data,
                              _parks,
                              _buildings,
                            ),
                          ),
                        ),
                      ),
                      RepaintBoundary(
                        child: CustomPaint(
                          painter: _MapMarkers(
                            game,
                            projection,
                            _transform,
                            _shops,
                            _hubs,
                            city.data.zones,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SafeArea(
                minimum: const EdgeInsets.all(10),
                child: Align(
                  alignment: Alignment.topRight,
                  child: Directionality(
                    textDirection: TextDirection.rtl,
                    child: Material(
                      borderRadius: BorderRadius.circular(12),
                      color: nightPanel,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'إغلاق الخريطة',
                            onPressed: game.resume,
                            icon: const Icon(Icons.close),
                          ),
                          const Text(
                            'خريطة التل الكبير',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          TextButton.icon(
                            onPressed: () => center(
                              game.position,
                              math.max(
                                _transform.value.getMaxScaleOnAxis(),
                                (projection.size.shortestSide /
                                        (city.data.bounds.shortestSide *
                                            projection.scale))
                                    .clamp(1.0, 90.0),
                              ),
                            ),
                            icon: const Icon(Icons.my_location, size: 18),
                            label: const Text('موقعي'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                minimum: const EdgeInsets.all(10),
                child: Align(
                  alignment: Alignment.bottomRight,
                  child: Material(
                    borderRadius: BorderRadius.circular(12),
                    color: nightPanel,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'تكبير',
                          onPressed: () => zoomBy(1.5),
                          icon: const Icon(Icons.add),
                        ),
                        IconButton(
                          tooltip: 'تصغير',
                          onPressed: () => zoomBy(1 / 1.5),
                          icon: const Icon(Icons.remove),
                        ),
                        ValueListenableBuilder<Offset?>(
                          valueListenable: game.waypoint,
                          builder: (context, point, _) => IconButton(
                            tooltip: 'مسح علامة GPS',
                            onPressed: point == null
                                ? null
                                : () => game.setWaypoint(null),
                            icon: const Icon(
                              Icons.location_off_outlined,
                              color: waypointColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SafeArea(
                minimum: EdgeInsets.fromLTRB(11, 0, 70, 10),
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: _MapLegend(),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MapLegend extends StatelessWidget {
  const _MapLegend();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: nightPanel,
      borderRadius: BorderRadius.circular(11),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 9,
            children: [
              for (final (color, label) in const [
                (_pickup, 'استلام'),
                (_dropOff, 'تسليم'),
                (_shop, 'متجر'),
                (_hub, 'مركز توصيل'),
                (warmPaper, 'معلم'),
                (_vehicle, 'مركباتك'),
                (waypointColor, 'GPS'),
              ])
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      switch (color) {
                        _hub => Icons.diamond,
                        warmPaper => Icons.change_history,
                        _ => Icons.circle,
                      },
                      size: 6,
                      color: color,
                    ),
                    const SizedBox(width: 4),
                    Text(label, style: TextStyle(color: color, fontSize: 11)),
                  ],
                ),
            ],
          ),
          const Text(
            '© OpenStreetMap contributors · ODbL',
            style: TextStyle(color: nightMuted, fontSize: 9),
          ),
        ],
      ),
    ),
  );
}

class _MapProjection {
  _MapProjection(this.bounds, this.size);
  final Rect bounds;
  final Size size;
  late final scale = math.max(
    .00001,
    math.min(
      (size.width - 24) / bounds.width,
      (size.height - 24) / bounds.height,
    ),
  );
  Offset project(Offset point) =>
      size.center(Offset.zero) + (point - bounds.center) * scale;
  Offset unproject(Offset point) =>
      bounds.center + (point - size.center(Offset.zero)) / scale;
}

class _RoadPainter extends CustomPainter {
  _RoadPainter(
    this.projection,
    this.playableBounds,
    this.paths,
    this.parks,
    this.buildings,
  );
  final _MapProjection projection;
  final Rect playableBounds;
  final List<Path>? paths;
  final Path parks, buildings;

  @override
  void paint(Canvas canvas, Size size) {
    final projected = Rect.fromPoints(
      projection.project(playableBounds.topLeft),
      projection.project(playableBounds.bottomRight),
    );
    canvas.drawRect(projected, Paint()..color = const Color(0xff233346));
    final paths = this.paths;
    if (paths == null) return;
    final origin = projection.project(Offset.zero);
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.scale(projection.scale);
    canvas.drawPath(parks, Paint()..color = const Color(0xff345b50));
    canvas.drawPath(buildings, Paint()..color = const Color(0xff415360));
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    const colors = [Color(0xff437b9e), Color(0xff8996a7), Color(0xffa88d76)];
    for (final (index, path) in paths.indexed) {
      canvas.drawPath(
        path,
        line
          ..color = colors[index]
          ..strokeWidth = index == 1 ? 9 : 12,
      );
    }
    canvas.restore();
    canvas.drawRect(
      projected,
      line
        ..color = const Color(0xff55728c)
        ..strokeWidth = .65,
    );
  }

  @override
  bool shouldRepaint(_RoadPainter oldDelegate) =>
      oldDelegate.paths != paths ||
      oldDelegate.parks != parks ||
      oldDelegate.buildings != buildings ||
      oldDelegate.playableBounds != playableBounds ||
      oldDelegate.projection.size != projection.size;
}

void paintDeliveryRoute(
  Canvas canvas,
  DrivingGame game,
  Offset Function(Offset) project,
  double width,
) {
  final points = game.deliveryRoadPath;
  if (points.length < 2) return;
  final path = Path()..addPolygon(points.map(project).toList(), false);
  final ink = Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round
    ..strokeWidth = width * 1.85
    ..color = const Color(0xdd101327);
  canvas.drawPath(path, ink);
  ink
    ..strokeWidth = width
    ..color = game.mission == DriveMission.carrying ? _dropOff : _pickup;
  canvas.drawPath(path, ink);
}

class _MapMarkers extends CustomPainter {
  _MapMarkers(
    this.game,
    this.projection,
    this.transform,
    this.shops,
    this.hubs,
    this.zones,
  ) : super(
        repaint: Listenable.merge([
          game.mapPose,
          game.waypoint,
          game.view,
          transform,
        ]),
      );
  final DrivingGame game;
  final _MapProjection projection;
  final TransformationController transform;
  final List<Offset> shops;
  final Set<Offset> hubs;
  final List<CityMapZone> zones;

  @override
  void paint(Canvas canvas, Size size) {
    final zoom = transform.value.getMaxScaleOnAxis();
    final paint = Paint();
    final player = projection.project(game.mapPose.value.position);
    void dot(Offset point, double radius, Color color) {
      final at = projection.project(point);
      canvas.drawCircle(
        at,
        (radius + 1.3) / zoom,
        paint..color = const Color(0xff152030),
      );
      canvas.drawCircle(at, radius / zoom, paint..color = color);
    }

    paintDeliveryRoute(canvas, game, projection.project, 2.8 / zoom);
    for (final shop in shops) {
      dot(shop, zoom >= 3 ? 2.5 : 1.7, _shop);
    }
    for (final place in game.city!.data.landmarks) {
      if (place.type == 'traffic_signals') continue;
      final at = projection.project(place.point);
      final radius = 3 / zoom;
      canvas.drawPath(
        Path()..addPolygon([
          at - Offset(0, radius),
          at + Offset(radius, radius),
          at + Offset(-radius, radius),
        ], true),
        paint..color = warmPaper,
      );
    }
    for (final hub in hubs) {
      final at = projection.project(hub);
      final d = 4 / zoom;
      canvas.drawPath(
        Path()..addPolygon([
          at - Offset(0, d),
          at + Offset(d, 0),
          at + Offset(0, d),
          at - Offset(d, 0),
        ], true),
        paint..color = _hub,
      );
    }
    for (final zone in zones) {
      final color = Color(zone.color);
      dot(zone.point, 4.5, color);
      final label = TextPainter(
        text: TextSpan(
          text: zone.name,
          style: TextStyle(
            color: color,
            fontFamily: 'Noto Sans Arabic',
            backgroundColor: const Color(0xdf101327),
            fontSize: 13 / zoom,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.rtl,
      )..layout();
      label.paint(
        canvas,
        projection.project(zone.point) + Offset(7, -12) / zoom,
      );
      label.dispose();
    }
    if (game.waypoint.value case final pin?) {
      canvas.drawLine(
        player,
        projection.project(pin),
        paint
          ..color = waypointColor
          ..strokeWidth = 2 / zoom,
      );
      dot(pin, 5, waypointColor);
    }
    if (game.cityDelivery case final plan?) {
      final pickup = game.city!.deliverySite(plan.pickupId)?.stop.point;
      final dropOff = game.city!.deliverySite(plan.dropOffId)?.stop.point;
      final carrying = game.mission == DriveMission.carrying;
      if (pickup != null) dot(pickup, carrying ? 3 : 6, _pickup);
      if (dropOff != null) dot(dropOff, carrying ? 6 : 3, _dropOff);
    } else if (game.cityDestination case final stop?) {
      dot(
        stop.point,
        6,
        game.mission == DriveMission.carrying ? _dropOff : _pickup,
      );
    }
    if (game.vehicle case final vehicle?) dot(vehicle.position, 4, _vehicle);
    final stored =
        game.inventory.vehicles.length - (game.vehicle == null ? 0 : 1);
    if (stored > 0) {
      final garage = game.map.vehicleSpawn;
      dot(garage, 6, _vehicle);
      final label = TextPainter(
        text: TextSpan(
          text: arabicDigits(stored),
          style: TextStyle(
            fontFamily: 'Noto Sans Arabic',
            fontSize: 9 / zoom,
            color: nightInk,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.rtl,
      )..layout();
      label.paint(
        canvas,
        projection.project(garage) - Offset(label.width / 2, label.height / 2),
      );
      label.dispose();
    }
    paintMapArrow(canvas, player, game.mapPose.value.yaw, 8 / zoom);
  }

  @override
  bool shouldRepaint(_MapMarkers oldDelegate) =>
      oldDelegate.game != game || oldDelegate.projection != projection;
}

void paintMapArrow(Canvas canvas, Offset center, double yaw, double radius) {
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.rotate(math.pi - yaw);
  final point = Path()
    ..moveTo(0, -radius)
    ..lineTo(radius * .58, radius * .70)
    ..lineTo(0, radius * .36)
    ..lineTo(-radius * .58, radius * .70)
    ..close();
  canvas.drawPath(
    point,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * .30
      ..color = nightInk,
  );
  canvas.drawPath(point, Paint()..color = warmPaper);
  canvas.restore();
}
