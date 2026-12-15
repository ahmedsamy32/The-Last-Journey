part of 'drive_game.dart';

typedef _CitySurface = ({_Model ground, _Model? raised, _Model? markings});

enum _CityTerrainBand {
  horizon(_DriveProjection.far),
  details(_CityDriveScenery._detailDistance);

  const _CityTerrainBand(this.reach);
  final double reach;
}

class _CityDriveScenery {
  _CityDriveScenery(this.city, this.models);
  final CityBuilder city;
  final _WorldModels models;
  final _ground = <CityRenderTile, _Model>{};
  final _surfaces = <(CitySpan, bool), _CitySurface>{};
  final _nativeDetails = <CitySpan, _CitySurface>{};
  final _ribbonMeshes = <CityRoadRibbon, _CitySurface>{};
  late final _exits = [for (final exit in city.exits) (exit, _exitModel(exit))];
  static final _distantBuildings = {
    CityProp.apartment: _distantBuilding(const Color(0xffd3bd97)),
    CityProp.terrace: _distantBuilding(const Color(0xffba815f)),
    CityProp.home: _distantBuilding(const Color(0xffad8e74)),
    CityProp.corner: _distantBuilding(const Color(0xffa36d5b)),
    CityProp.block: _distantBuilding(const Color(0xff828270)),
    CityProp.deliveryOffice: _distantBuilding(const Color(0xffb66a4d)),
    CityProp.mosque: _distantBuilding(const Color(0xffdbbc86)),
    CityProp.shop: _distantBuilding(const Color(0xffa88a70)),
  };

  static const _detailDistance = 40.0;
  static const _localDistance = 99.0;
  static final _goldCrate = _buildGoldCrate();

  static _Model _buildGoldCrate() {
    final mesh = _MeshBuilder();
    mesh.box(const _Vec3(0, .20, 0), .64, .40, .48, const Color(0xffb77721));
    mesh.box(const _Vec3(0, .42, 0), .69, .10, .53, const Color(0xffe5b548));
    mesh.box(const _Vec3(0, .36, .25), .12, .16, .045, const Color(0xffffdb72));
    return mesh.model(const _Vec3(0, 0, 0), .52);
  }

  static bool _mainRoad(CitySpan span) => const {
    'trunk',
    'trunk_link',
    'primary',
    'primary_link',
    'motorway',
    'motorway_link',
  }.contains(span.line.type);

  static bool _landmark(CityProp kind) =>
      kind == CityProp.mosque || kind == CityProp.deliveryOffice;

  static bool _hasShell(CityProp kind) =>
      !_landmark(kind) && _distantBuildings.containsKey(kind);

  static double _propDistance(CityProp kind) => _landmark(kind)
      ? _DriveProjection.far
      : _hasShell(kind)
      ? _localDistance
      : _detailDistance;

  Iterable<(CitySpan, bool)> _visibleSpans(
    Offset eye, [
    _DriveFrustum? frustum,
  ]) sync* {
    for (final span in city.nearbySpans(
      eye,
      _DriveProjection.far,
      visibleCell: frustum?.cell,
    )) {
      final distance = _DriveProjection.far + span.line.width / 2;
      if ((span.nearest(eye) - eye).distanceSquared > distance * distance) {
        continue;
      }
      if (frustum?.cell(span.bounds.inflate(citySidewalkWidth)) == false) {
        continue;
      }
      final detailed =
          (span.nearest(eye) - eye).distanceSquared <=
          _detailDistance * _detailDistance;
      yield (span, detailed);
    }
  }

  Iterable<(CitySpan, _CitySurface)> _visibleSurfaces(
    Offset eye, [
    _DriveFrustum? cull,
  ]) sync* {
    final visible = _visibleSpans(eye, cull).toList();
    final farSpans = {
      for (final (span, detailed) in visible)
        if (!detailed) span,
    };
    final usedRibbons = <CityRoadRibbon>{};
    final usedSurfaces = <(CitySpan, bool)>{};
    for (final key in visible) {
      final (span, detailed) = key;
      final ribbon = detailed ? null : city.roadRibbon(span);
      if (ribbon != null) {
        if (usedRibbons.contains(ribbon)) continue;
        if (ribbon.spans.every(farSpans.contains)) {
          usedRibbons.add(ribbon);
          yield (
            span,
            _ribbonMeshes.putIfAbsent(ribbon, () => _ribbonModel(ribbon)),
          );
          continue;
        }
      }
      usedSurfaces.add(key);
      yield (
        span,
        _surfaces.putIfAbsent(key, () => _spanModel(span, detailed)),
      );
    }
    if (_surfaces.length > 1120) {
      _surfaces.removeWhere((key, _) => !usedSurfaces.contains(key));
    }
    if (_ribbonMeshes.length > 512) {
      _ribbonMeshes.removeWhere((key, _) => !usedRibbons.contains(key));
    }
  }

  static _Model _distantBuilding(Color wall) {
    final mesh = _MeshBuilder();
    mesh.box(_modelOrigin, .96, .93, .96, wall, openTop: true);
    mesh.box(const _Vec3(0, .93, 0), 1, .07, 1, const Color(0xff8a8074));
    // Inset bands on all sides keep distant facades legible at low cost.
    for (final y in [.15, .44, .73]) {
      for (final side in [-.482, .482]) {
        for (final x in [-.28, 0.0, .28]) {
          const glass = Color(0xff465962);
          mesh.face(
            [
              _Vec3(x - .075, y, side),
              _Vec3(x + .075, y, side),
              _Vec3(x + .075, y + .13, side),
              _Vec3(x - .075, y + .13, side),
            ],
            glass,
            bothSides: true,
          );
          mesh.face(
            [
              _Vec3(side, y, x - .075),
              _Vec3(side, y, x + .075),
              _Vec3(side, y + .13, x + .075),
              _Vec3(side, y + .13, x - .075),
            ],
            glass,
            bothSides: true,
          );
        }
      }
    }
    return mesh.model(_modelOrigin, 1.25);
  }

  Future<void> prepareTerrain(Offset eye) async {
    var count = 0;
    for (final tile in city.nearbyRenderTiles(eye, _DriveProjection.far)) {
      _ground.putIfAbsent(tile, () => _land(tile));
      if (++count % 18 == 0) {
        await Future<void>.delayed(Duration.zero);
        if (models.game._closed) return;
      }
    }
    for (final _ in _visibleSurfaces(eye)) {
      if (++count % 32 == 0) {
        await Future<void>.delayed(Duration.zero);
        if (models.game._closed) return;
      }
    }
  }

  void drawTerrain(_DriveRenderer renderer, Canvas canvas) {
    final eye = renderer.camera.eye.ground;
    final frustum = renderer.frustum!;
    final cells = city.nearbyRenderTiles(
      eye,
      _DriveProjection.far,
      visibleCell: frustum.cell,
    );
    renderer.beginFlat(canvas);
    for (final tile in cells) {
      if (frustum.cell(tile.area)) {
        renderer.add(_ground.putIfAbsent(tile, () => _land(tile)));
      }
    }
    if (_ground.length > 260) {
      _ground.removeWhere((key, _) => !cells.contains(key));
    }
    renderer.endFlat();

    final water = <_CitySurface>[];
    final minorRoads = <_CitySurface>[];
    final mainRoads = <_CitySurface>[];
    final rail = <_CitySurface>[];
    final bridges = <_CitySurface>[];
    for (final (span, mesh) in _visibleSurfaces(eye, frustum)) {
      final layer = switch (span.line.layer) {
        CityLayer.water => water,
        CityLayer.rail => rail,
        CityLayer.road when span.line.bridge => bridges,
        CityLayer.road when _mainRoad(span) => mainRoads,
        CityLayer.road => minorRoads,
      };
      layer.add(mesh);
    }

    renderer.streetShader = renderer.roadTexture?.onStreet(renderer.camera);
    for (final layer in [water, minorRoads, mainRoads]) {
      renderer.beginFlat(canvas);
      for (final mesh in layer) {
        renderer.add(mesh.ground);
      }
      renderer.endFlat();
    }
    renderer.streetShader?.dispose();
    renderer.streetShader = null;
    for (final layer in [minorRoads, mainRoads]) {
      for (final mesh in layer) {
        if (mesh.raised case final detail?) renderer.add(detail);
      }
    }
    renderer.draw(canvas);
    renderer.beginFlat(canvas);
    for (final layer in [minorRoads, mainRoads]) {
      for (final mesh in layer) {
        if (mesh.markings case final paint?) renderer.add(paint);
      }
    }
    renderer.endFlat();

    for (final layer in [rail, bridges]) {
      for (final mesh in layer) {
        renderer.add(mesh.ground);
      }
      renderer.draw(canvas);
      for (final mesh in layer) {
        if (mesh.markings case final paint?) renderer.add(paint);
      }
      renderer.draw(canvas);
    }
  }

  List<_Model> nativeTerrain(CityRenderTile tile, _CityTerrainBand band) {
    final terrain = <_Model>[if (band == _CityTerrainBand.horizon) _land(tile)];
    final ribbons = <CityRoadRibbon>{};
    final members = tile.spans.toSet();
    for (final span in tile.spans) {
      if (band == _CityTerrainBand.details) {
        if (span.line.layer != CityLayer.road) continue;
        final mesh = _nativeDetails.putIfAbsent(
          span,
          () => _spanModel(span, true),
        );
        if (mesh.raised case final raised?) terrain.add(raised);
        if (mesh.markings case final paint?) terrain.add(paint);
        continue;
      }
      final ribbon = city.roadRibbon(span);
      if (ribbon != null && ribbon.spans.every(members.contains)) {
        if (ribbons.add(ribbon)) terrain.add(_ribbonModel(ribbon).ground);
      } else {
        terrain.add(_spanModel(span, false).ground);
      }
    }
    if (_nativeDetails.length > 540) {
      _nativeDetails.removeWhere((span, _) => !members.contains(span));
    }
    return terrain;
  }

  static Color _asphaltTint(CitySpan span) => switch (span.line.type) {
    'primary' || 'secondary' => const Color(0xfff2eeee),
    'tertiary' => const Color(0xffe9e6de),
    _ => const Color(0xffe5dfd0),
  };

  _CitySurface _ribbonModel(CityRoadRibbon ribbon) {
    final mesh = _MeshBuilder();
    final center = (ribbon.spans.first.a + ribbon.spans.last.b) / 2;
    final tint = _asphaltTint(ribbon.spans.first);
    var radius = 0.0;
    for (var i = 0; i < ribbon.triangles.length; i += 3) {
      final triangle = <_Vec3>[];
      for (var j = i; j < i + 3; j++) {
        final point = ribbon.triangles[j] - center;
        radius = math.max(radius, point.distance);
        triangle.add(_at(point, .012));
      }
      if ((triangle[1] - triangle[0]).cross(triangle[2] - triangle[0]).y > 0) {
        mesh.face(triangle, tint, material: _Surface.asphalt, bothSides: true);
      }
    }
    final limits = city.data.bounds.shift(-center);
    for (final span in ribbon.spans) {
      for (final point in [span.a, span.b]) {
        final junction = city.junctionAt(point);
        if (junction == null || junction.owner != span) continue;
        final position = junction.point - center;
        radius = math.max(radius, position.distance + junction.radius);
        final cap = _clipSurface(
          _surfaceCap(_at(position, .014), junction.radius),
          limits,
        );
        if (cap.length >= 3) {
          mesh.face(cap, tint, material: _Surface.asphalt, bothSides: true);
        }
      }
    }
    return (
      ground: mesh.model(_at(center, 0), radius),
      raised: null,
      markings: null,
    );
  }

  static List<_Vec3> _surfaceCap(_Vec3 center, double radius) => [
    for (var i = 0; i < 12; i++)
      center +
          _Vec3(
            math.cos(i * math.pi / 6) * radius,
            0,
            -math.sin(i * math.pi / 6) * radius,
          ),
  ];

  _Model _land(CityRenderTile tile) {
    final b = _MeshBuilder();
    final area = tile.area;
    final center = area.center;
    final points = tile.ground;
    for (var i = 0; i < points.length; i += 9) {
      b.face(
        [
          for (var j = i; j < i + 9; j += 3)
            _Vec3(
              points[j] - center.dx,
              points[j + 1],
              points[j + 2] - center.dy,
            ),
        ],
        const Color(0xffae9f89),
        bothSides: true,
      );
    }
    for (var i = 0; i < tile.green.length; i += 3) {
      b.face(
        [
          for (var j = i; j < i + 3; j++)
            _Vec3(
              tile.green[j].x - center.dx,
              -.024,
              tile.green[j].y - center.dy,
            ),
        ],
        const Color(0xff658458),
        bothSides: true,
      );
    }
    // Paved loading apron. Keep the pavement beneath the raised curb and
    // clip each slab to its tile to avoid cracks or duplicate geometry.
    if (city.deliveryOffice case final office?) {
      final entry = office.storefront;
      final out = Offset(math.sin(entry.yaw), math.cos(entry.yaw));
      final right = Offset(out.dy, -out.dx);
      if (area.inflate(13).contains(entry.point)) {
        _Vec3 corner(double u, double v) =>
            _at(entry.point + right * u + out * v - center, -.016);
        for (var ix = -6; ix < 6; ix++) {
          for (var iz = -6; iz < 3; iz++) {
            final x = ix * 1.25, z = iz * 1.15;
            final slab = _clipSurface([
              corner(x, z),
              corner(x, z + 1.13),
              corner(x + 1.23, z + 1.13),
              corner(x + 1.23, z),
            ], area.shift(-center));
            if (slab.length >= 3) {
              b.face(
                slab,
                (ix + iz) % 3 == 0
                    ? const Color(0xffbeae98)
                    : const Color(0xffc6b7a3),
                bothSides: true,
              );
            }
          }
        }
      }
    }
    return b.model(_at(center, 0), area.size.center(Offset.zero).distance + 1);
  }

  _CitySurface _spanModel(CitySpan span, bool detailed) {
    final b = _MeshBuilder();
    final raised = _MeshBuilder();
    final paint = _MeshBuilder();
    final center = (span.a + span.b) / 2;
    final normal = Offset(-span.delta.dy, span.delta.dx) / span.length;
    _Vec3 at(double t, double side, double y) =>
        _at(span.a + span.delta * t + normal * side - center, y);
    final limits = city.data.bounds.shift(-center);
    final nearEdge =
        !city.data.bounds
            .deflate(span.line.width / 2 + citySidewalkWidth + 1)
            .contains(span.a) ||
        !city.data.bounds
            .deflate(span.line.width / 2 + citySidewalkWidth + 1)
            .contains(span.b);

    void face(
      _MeshBuilder mesh,
      List<_Vec3> points,
      Color color, {
      _Surface? material,
    }) {
      final clipped = nearEdge ? _clipSurface(points, limits) : points;
      if (clipped.length >= 3) {
        mesh.face(clipped, color, material: material, bothSides: true);
      }
    }

    void strip(
      double width,
      double side,
      Color color,
      double yA,
      double yB, {
      double start = 0,
      double end = 1,
      _Surface? material,
      bool marking = false,
      bool elevated = false,
    }) {
      final l = side - width / 2, r = side + width / 2;
      face(
        marking ? paint : (elevated ? raised : b),
        [at(start, r, yA), at(end, r, yB), at(end, l, yB), at(start, l, yA)],
        color,
        material: material,
      );
    }

    void cap(
      Offset anchor,
      double radius,
      Color color,
      double height, {
      _Surface? material,
    }) {
      face(
        b,
        _surfaceCap(_at(anchor - center, height), radius),
        color,
        material: material,
      );
    }

    final width = span.line.width;
    switch (span.line.layer) {
      case CityLayer.water:
        strip(
          width,
          0,
          const Color(0xff375d65),
          cityWaterLevel,
          cityWaterLevel,
        );
        if (span.line.points.contains(span.b)) {
          cap(span.b, width / 2, const Color(0xff375d65), cityWaterLevel);
        }
        for (final offset in [-.27, .12, .36]) {
          strip(
            .065,
            width * offset,
            const Color(0xff587c7f),
            cityWaterLevel + .008,
            cityWaterLevel + .008,
          );
        }
      case CityLayer.road:
        final a = span.yA + .012, d = span.yB + .012;
        // No uncut shoulder strips here. They used to paint a band of
        // dirt across the intersecting lane on the software renderer.
        final asphaltTint = _asphaltTint(span);
        final startJoin = city.junctionAt(span.a, currentY: span.yA);
        final endJoin = city.junctionAt(span.b, currentY: span.yB);
        double markingSetback(CityJunction? junction) =>
            junction?.intersection == true ? junction!.radius + 2 : 0;
        final firstPaint = markingSetback(startJoin);
        final lastPaint = span.length - markingSetback(endJoin);
        // Paint lane edges in world space on both backends. A stretched
        // texture would bend the line at camera-facing triangle seams.
        // Short panels keep the aggregate from stretching across long
        // perspective triangles. The native pass uses one depth-tested strip.
        final segments = detailed ? (span.length / 3.5).ceil() : 1;
        for (var i = 0; i < segments; i++) {
          final from = i / segments, to = (i + 1) / segments;
          strip(
            width,
            0,
            asphaltTint,
            _ease(a, d, from),
            _ease(a, d, to),
            start: from,
            end: to,
            material: _Surface.asphalt,
          );
        }
        for (final junction in [startJoin, endJoin]) {
          if (junction != null && junction.owner == span) {
            cap(
              junction.point,
              junction.radius,
              asphaltTint,
              span.heightAt(junction.point) + .014,
              material: _Surface.asphalt,
            );
          }
        }

        for (final walk
            in detailed ? city.sidewalks(span) : const <CitySidewalk>[]) {
          final from = walk.start / span.length, to = walk.end / span.length;
          final inner = walk.side * width / 2;
          final outer = walk.side * (width / 2 + citySidewalkWidth);
          final panels = ((walk.end - walk.start) / 2.4).ceil();
          const sidewalkTint = Color(0xffbcb6a9);
          const curbTint = Color(0xffe2d8c2);
          for (var i = 0; i < panels; i++) {
            final l = _ease(from, to, i / panels);
            final r = _ease(from, to, (i + 1) / panels);
            strip(
              citySidewalkWidth - .16,
              (inner + outer + walk.side * .16) / 2,
              sidewalkTint,
              citySidewalkHeight,
              citySidewalkHeight,
              start: l,
              end: r,
              material: _Surface.pavers,
              elevated: true,
            );
          }
          final bands = ((walk.end - walk.start) / 3.5).ceil();
          for (var i = 0; i < bands; i++) {
            final l = _ease(from, to, i / bands);
            final r = _ease(from, to, (i + 1) / bands);
            final color = i.isEven ? curbTint : const Color(0xff49494a);
            strip(
              .16,
              inner + walk.side * .08,
              color,
              citySidewalkHeight + .002,
              citySidewalkHeight + .002,
              start: l,
              end: r,
              elevated: true,
            );
          }
          face(raised, [
            at(from, inner, -.035),
            at(to, inner, -.035),
            at(to, inner, citySidewalkHeight),
            at(from, inner, citySidewalkHeight),
          ], curbTint);
          face(raised, [
            at(from, outer, -.035),
            at(to, outer, -.035),
            at(to, outer, citySidewalkHeight),
            at(from, outer, citySidewalkHeight),
          ], curbTint);
          for (final tip in [from, to]) {
            face(raised, [
              at(tip, inner, -.035),
              at(tip, outer, -.035),
              at(tip, outer, citySidewalkHeight),
              at(tip, inner, citySidewalkHeight),
            ], curbTint);
          }
        }

        if (detailed &&
            lastPaint - firstPaint > .5 &&
            (width >= 7 || (span.line.bridge && width >= 5))) {
          final from = firstPaint / span.length;
          final to = lastPaint / span.length;
          for (final side in [-1.0, 1.0]) {
            strip(
              .085,
              side * (width / 2 - .22),
              const Color(0xffede8d9),
              _ease(a, d, from) + .018,
              _ease(a, d, to) + .018,
              start: from,
              end: to,
              marking: true,
            );
          }
        }
        if (detailed && width >= 7) {
          for (
            var meter = firstPaint + .65;
            meter < lastPaint - .8;
            meter += 6.2
          ) {
            final from = meter / span.length;
            final to = math.min(lastPaint - .25, meter + 2.5) / span.length;
            strip(
              .11,
              0,
              const Color(0xfff1dfaf),
              _ease(a, d, from) + .023,
              _ease(a, d, to) + .023,
              start: from,
              end: to,
              marking: true,
            );
          }
        }
        if (span.line.bridge) {
          for (final side in [-width / 2, width / 2]) {
            b.tube(
              at(0, side, a + .83),
              at(1, side, d + .83),
              .067,
              const Color(0xffa2a1a0),
              sides: 5,
            );
            for (var meter = 0.0; meter < span.length; meter += 3.1) {
              final t = meter / span.length;
              final y = _ease(a, d, t);
              b.tube(
                at(t, side, y),
                at(t, side, y + .83),
                .055,
                const Color(0xffa2a1a0),
                sides: 4,
              );
            }
          }
        }
      case CityLayer.rail:
        strip(
          width,
          0,
          const Color(0xff6f655a),
          .034,
          .034,
          material: _Surface.plaster,
        );
        for (var meter = .25; meter < span.length - .2; meter += 1.25) {
          final a = meter / span.length, z = (meter + .19) / span.length;
          strip(2.36, 0, const Color(0xff544234), .062, .062, start: a, end: z);
        }
        for (final side in [-.72, .72]) {
          strip(.10, side, const Color(0xffa2a2a4), .088, .088);
        }
    }
    final anchor = _at(center, 0);
    final radius = span.length * .55 + width + citySidewalkWidth;
    return (
      ground: b.model(anchor, radius),
      raised: raised.faces.isEmpty ? null : raised.model(anchor, radius),
      markings: paint.faces.isEmpty ? null : paint.model(anchor, radius),
    );
  }

  static List<_Vec3> _clipSurface(List<_Vec3> points, Rect bounds) {
    for (final (axis, edge, sign) in [
      (true, bounds.left, 1),
      (true, bounds.right, -1),
      (false, bounds.top, 1),
      (false, bounds.bottom, -1),
    ]) {
      if (points.isEmpty) break;
      double distance(_Vec3 p) => ((axis ? p.x : p.z) - edge) * sign;
      final result = <_Vec3>[];
      var last = points.last;
      var before = distance(last);
      for (final point in points) {
        final after = distance(point);
        if (before * after < 0) {
          result.add(last + (point - last) * (before / (before - after)));
        }
        if (after >= 0) result.add(point);
        last = point;
        before = after;
      }
      points = result;
    }
    return points;
  }

  _Model _exitModel(CityExit exit) {
    final mesh = _MeshBuilder();
    const concrete = Color(0xff8d8983);
    const white = Color(0xffe4daca);
    const red = Color(0xffa14f43);
    final side = exit.width / 2 - .32;
    for (final x in [-side, side]) {
      mesh.box(_Vec3(x, 0, 0), .52, .23, .61, concrete);
      mesh.box(_Vec3(x, .23, 0), .19, .73, .24, white);
    }
    final bands = (exit.width / .62).ceil();
    final width = exit.width / bands;
    for (var i = 0; i < bands; i++) {
      mesh.box(
        _Vec3(-exit.width / 2 + (i + .5) * width, .71, 0),
        width,
        .19,
        .16,
        i.isEven ? white : red,
      );
    }
    mesh.box(const _Vec3(0, .90, 0), .085, .47, .12, concrete);
    mesh.box(const _Vec3(0, 1.27, 0), 1.65, .39, .13, const Color(0xff3c505a));
    return mesh.model(_at(exit.point, 0), exit.width);
  }

  void drawProps(_DriveRenderer renderer, _ThermionDriveScene? native) {
    final activeNative = native?.ready == true ? native : null;
    final eye = renderer.camera.eye.ground;
    for (final crate in models.game.goldCrates) {
      if ((crate.point - eye).distanceSquared > 35 * 35 ||
          models.game.inventory.collectedCrates.contains(crate.id)) {
        continue;
      }
      renderer.add(
        _goldCrate,
        position: _at(crate.point, city.elevation(crate.point)),
      );
    }
    final cull = renderer.frustum!;
    for (final (exit, model) in _exits) {
      if (cull.object(exit.point, exit.width, _detailDistance)) {
        renderer.add(model, yaw: exit.yaw);
      }
    }
    for (final prop in city.nearbyProps(
      eye,
      _DriveProjection.far,
      visibleCell: cull.cell,
    )) {
      final distanceSquared = (prop.point - eye).distanceSquared;
      final reach = _propDistance(prop.kind);
      if (distanceSquared > reach * reach ||
          !cull.object(prop.point, prop.radius) ||
          (activeNative?.hasCityProp(prop) ?? false)) {
        continue;
      }
      final point = _at(prop.point, models.game.map.propElevation(prop));
      final dimensions = _Vec3(prop.width, prop.height, prop.depth);
      final spec = _cityMeshes[prop.kind]!.$1;
      final distantBuilding =
          !models._meshes.containsKey(spec) ||
              (_hasShell(prop.kind) &&
                  distanceSquared > _detailDistance * _detailDistance)
          ? _distantBuildings[prop.kind]
          : null;
      if (distantBuilding != null) {
        renderer.add(
          distantBuilding,
          position: point,
          yaw: prop.yaw,
          dimensions: dimensions,
        );
      } else {
        models.draw(renderer, spec, point, prop.yaw, dimensions: dimensions);
      }
    }
  }
}
