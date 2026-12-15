part of 'drive_game.dart';

class _DriveScenery {
  _DriveScenery(this.game, {bool preload = false}) {
    _renderer.atlas = _SurfaceAtlas.create();
    if (game.city case final city?) {
      _city = _CityDriveScenery(city, game._worldModels);
      _renderer.cityLighting = true;
      for (final exit in city.exits) {
        _signs.add((
          name: cityExitName,
          point: _at(exit.point - exit.outward * .12, 1.48),
          directional: false,
        ));
      }
      for (final site in city.deliverySites) {
        if (site.kind != CityDeliverySiteKind.shop ||
            site.building.name.isEmpty) {
          continue;
        }
        final shop = site.building;
        final facing = Offset(math.sin(shop.yaw), math.cos(shop.yaw));
        _signs.add((
          name: shop.name,
          point: _at(
            shop.point - facing * (shop.depth / 2 + .15),
            shop.height * .73,
          ),
          directional: false,
        ));
      }
      if (city.deliveryOffice case final office?) {
        _signs.add((
          name: deliveryOfficeName,
          point: _at(office.sign, city.terrainHeight(office.sign) + 2.85),
          directional: false,
        ));
      }
    } else if (!preload) {
      _terrain.addAll(_buildGround());
      _buildStoryFixtures();
    }
    if (!preload) {
      unawaited(game.prepareCharacterModels());
      unawaited(game.prepareWorldModels());
    }
  }

  Future<void> prepareTerrain() async {
    await game._worldModels.roadLoaded;
    if (game._closed) return;
    if (_city case final city?) {
      await city.prepareTerrain(game._camera.eye.ground);
      return;
    }
    var count = 0;
    for (final tile in _buildGround()) {
      _terrain.add(tile);
      if (++count % 150 == 0) {
        await Future<void>.delayed(Duration.zero);
        if (game._closed) return;
      }
    }
    _buildStoryFixtures();
  }

  void _buildStoryFixtures() {
    _buildStreet();
    _connectors = _DriveConnectors(this);
  }

  void _refreshRoads() {
    _city?._surfaces.clear();
    if (_city == null && _terrain.isNotEmpty) {
      _terrain.clear();
      _terrain.addAll(_buildGround());
    }
  }

  final DrivingGame game;
  final _renderer = _DriveRenderer();
  late final _previewRenderer = _DriveRenderer();
  _RoadTexture? _fallbackRoadTexture;
  late final _DriveConnectors _connectors;
  _CityDriveScenery? _city;
  final _terrain = <_Model>[];
  final _fixtures = <_Model>[];
  final _nearFixtures = <_Model>[];
  final _streetPools = <Offset>[];
  final _mosquePools = <Offset>[];
  final _lampLights = <_LightCone>[];
  final _vehicleLights = List.generate(5, _VehicleLights.new);

  final _signs = <({String name, _Vec3 point, bool directional})>[];
  final _labels = <String, TextPainter>{};
  final _paint = Paint();
  final _cockpitHands = <(_PackActor, int, int), Picture?>{};
  static const _charcoal = Color(0xff21273a);
  static const _road = Color(0xffeae6e3);
  static const _pedestrian = Color(0xff97857c);
  static const _lampGlass = Color(0xffffdb89);
  static const _mosqueDoorway = -.88;

  late final _Model _gate = _buildGate();
  late final _Model _liveWorkshop = _buildWorkshopLight();
  late final _Model _mosqueExterior;

  void draw(Canvas canvas, Size size) {
    final models = game._models;
    final frame = models?.presentedFrame;
    final camera = frame?.camera;
    final projection = _DriveProjection(
      size,
      camera?.eye ?? game._camera.eye,
      camera?.focus ?? game._camera.focus,
    );
    final rect = Offset.zero & size;
    final horizon = projection.screen(
      projection.view(
        projection.eye + _at(projection.forward.ground, 0).unit * 100,
      ),
    );
    final shift = (horizon.dy / size.height).clamp(.10, .76).toDouble();
    _paint.color = const Color(0xffffffff);
    _paint.shader = Gradient.linear(
      rect.topCenter,
      rect.bottomCenter,
      const [
        Color(0xff222944),
        Color(0xff535372),
        Color(0xffb88b78),
        Color(0xff655c72),
      ],
      [0, shift * .70, shift, 1],
    );
    canvas.drawRect(rect, _paint);
    _paint.shader = null;

    // The transparent native texture supplies depth-tested city geometry.
    if (models?.hasTerrain ?? false) return;
    final cull = _city == null
        ? null
        : _DriveFrustum(projection, game.position);
    final traffic = frame?.traffic ?? _trafficFrame(game, cull);
    final vehicle = frame == null ? game.vehicle : frame.vehicle;

    final lights = <_LightCone>[
      for (final lamp in _lampLights)
        if ((lamp.from.ground - game.position).distance <
            (game.highGraphics ? 25 : 12))
          lamp,
    ];
    if (!game.isDriving && game.flashlightOn) {
      final point = _worldPoint(
        _at(game.position, game.groundY),
        game.yaw,
        const _Vec3(.18, 1.15, .38),
      );
      lights.add((
        from: point,
        along: (_forward(game.yaw) + const _Vec3(0, -.14, 0)).unit,
        range: 15,
        strength: 1.25,
      ));
    }
    if (vehicle case final parked? when parked.headlights) {
      final aim = _forward(parked.yaw);
      final ground = game.map.elevation(
        parked.position,
        driving: true,
        currentY: parked.surfaceY,
      );
      for (final lens in _VehicleLights.emitters(_vehicleStyle(parked.kind))) {
        lights.add((
          from: _worldPoint(_at(parked.position, ground), parked.yaw, lens),
          along: (aim + const _Vec3(0, -.12, 0)).unit,
          range: parked.kind == DriveVehicle.tukTuk ? 24 : 20,
          strength: 1.24,
        ));
      }
    }
    for (final MapEntry(key: car, value: pose) in traffic.entries) {
      if (car.style != 2 && (pose.point - game.position).distance < 28) {
        final anchor = _at(
          pose.point,
          game.map.elevation(
            pose.point,
            driving: true,
            currentY: pose.surfaceY,
          ),
        );
        final lenses = _VehicleLights.emitters(car.style);
        for (final lens in lenses) {
          lights.add((
            from: _worldPoint(anchor, pose.yaw, lens),
            along: (_forward(pose.yaw) + const _Vec3(0, -.10, 0)).unit,
            range: 13,
            strength:
                (pose.braking && (game.elapsed * 6).floor().isEven
                    ? .84
                    : .48) /
                lenses.length,
          ));
        }
      }
    }

    if (game.mission == DriveMission.delivered &&
        (game.position - DrivePlace.delivery.point).distance < 24) {
      lights.add((
        from: const _Vec3(423.22, 2.72, -24.27),
        along: const _Vec3(0, -.56, .83).unit,
        range: 9.2,
        strength: 1.15,
      ));
    }
    _renderer.roadTexture =
        game._worldModels.roadTexture ??
        (_fallbackRoadTexture ??= _RoadTexture.create());
    _renderer.begin(
      projection,
      size,
      lights,
      player: _city == null ? null : game.position,
    );
    if (_city case final city?) {
      city.drawTerrain(_renderer, canvas);
    } else {
      _connectors.drawWater(canvas);
      for (final tile in _terrain) {
        _renderer.add(tile);
      }
      _renderer.draw(canvas);
    }
    _beamSpots(lights);
    final actorFrames =
        frame?.actors ?? game._actors.frames(projection.eye, cull);
    _contactShadows(actorFrames, vehicle, traffic);
    if (!game.freeDrive) _drawPickupMarker();
    _renderer.drawGroundEffects(canvas);

    if (_city case final city?) {
      city.drawProps(_renderer, models);
    } else {
      if (!(models?.hasMosque ?? false)) _renderer.add(_mosqueExterior);
      final maxDistance = switch (game._graphicsQuality) {
        GraphicsQuality.low => 34,
        GraphicsQuality.medium => 48,
        GraphicsQuality.high => 62,
      };
      for (final prop in game._worldModels.story) {
        if (models?.hasStoryProp(prop) ?? false) continue;
        if (prop.spec == _shovelModel && game._hamadaHelped) continue;
        if ((prop.point.ground - projection.eye.ground).distanceSquared >
            maxDistance * maxDistance) {
          continue;
        }
        game._worldModels.draw(
          _renderer,
          prop.spec,
          prop.point,
          prop.yaw,
          dimensions: prop.dimensions,
        );
      }
    }
    for (final building in _fixtures) {
      _renderer.add(building);
    }
    for (final detail in _nearFixtures) {
      if ((detail.anchor.ground - projection.eye.ground).distance <
          (game.highGraphics ? 30 : 22)) {
        _renderer.add(detail);
      }
    }
    if (_city == null) {
      if (!game.breakerOn) _renderer.add(_gate);
      if (game.mission == DriveMission.delivered) _renderer.add(_liveWorkshop);
      _connectors.drawCrossing();
    }
    for (final (style, point) in game.map.streetVehicles) {
      final nativeVisible = models?.parkedVisibility(point);
      if (nativeVisible == false) continue;
      _vehicle(style, point, math.pi / 2, nativeBody: nativeVisible == true);
    }

    for (final MapEntry(key: car, value: pose) in traffic.entries) {
      final nativeVisible = models?.trafficVisibility(car);
      if (nativeVisible != false &&
          _renderer.visible(_at(pose.point, pose.surfaceY), 2.8)) {
        _vehicle(
          car.style,
          pose.point,
          pose.yaw,
          nativeBody: nativeVisible == true,
          currentY: pose.surfaceY,
          steadyLight: car.style != 2,
          braking: pose.braking,
        );
      }
    }
    if (vehicle case final parked?) {
      final nativeVisible = models?.playerVisibility(parked.kind);
      if (nativeVisible != false &&
          (frame?.showVehicle ??
              (!game.isDriving ||
                  game.cameraMode != DriveCamera.firstPerson))) {
        final style = _vehicleStyle(parked.kind);
        _vehicle(
          style,
          parked.position,
          parked.yaw,
          nativeBody: nativeVisible == true,
          currentY: parked.surfaceY,
          steadyLight: parked.headlights,
          braking: frame?.braking ?? game._braking,
        );
      }
    }
    game._actors.draw(_renderer, actorFrames, models);
    final drawsOverlays = !(models?.ready ?? false);
    _renderer.draw(canvas);
    if (drawsOverlays) _drawOverlays(canvas, projection, size);
  }

  void drawOverlays(
    Canvas canvas,
    Size size,
    _DriveSceneFrame frame,
    _ThermionDriveScene models,
  ) {
    final camera = frame.camera;
    final projection = _DriveProjection(size, camera.eye, camera.focus);
    if (_city case final city? when models.hasTerrain) {
      _renderer.begin(projection, size, const [], player: game.position);
      if (!game.freeDrive) _drawPickupMarker();
      _renderer.drawGroundEffects(canvas);
      city.drawProps(_renderer, models);
      game._actors.draw(_renderer, frame.actors, models);
      _renderer.draw(canvas);
    }
    _drawOverlays(canvas, projection, size);
  }

  void _drawOverlays(Canvas canvas, _DriveProjection projection, Size size) {
    _drawSigns(canvas, projection, size);
    if (game.isDriving && game.cameraMode == DriveCamera.firstPerson) {
      _cockpit(canvas, size, game.vehicle!.kind);
    }
  }

  Iterable<_Model> _buildGround() sync* {
    const bounds = DriveMap.bounds;
    final xCuts = <double>{
      bounds.left - 4,
      bounds.right + 4,
      for (var x = 0.0; x < 468; x += 8) x,
      DriveMap.bridgeStart,
      DriveMap.bridgeEnd,
      DriveMap.canalLeft,
      DriveMap.canalRight,
      for (final road in [
        ...DriveMap.roads,
        DriveMap.trench,
        DriveMap.roadworks,
        DriveMap.finishWalk,
      ]) ...[road.left, road.right],
    }.toList()..sort();
    final zCuts = <double>{
      -41,
      -DriveMap.bridgeHalfWidth,
      DriveMap.bridgeHalfWidth,
      -33,
      -27,
      -22,
      -19,
      -15,
      -13,
      -9,
      0,
      9,
      13,
      17,
      24,
      32,
      42,
      for (final road in [
        ...DriveMap.roads,
        DriveMap.trench,
        DriveMap.roadworks,
        DriveMap.finishWalk,
      ]) ...[road.top, road.bottom],
    }.toList()..sort();
    for (var i = 0; i < xCuts.length - 1; i++) {
      for (var j = 0; j < zCuts.length - 1; j++) {
        final r = Rect.fromLTRB(xCuts[i], zCuts[j], xCuts[i + 1], zCuts[j + 1]);
        final center = r.center;
        final onDeck = center.dy.abs() < DriveMap.bridgeHalfWidth;
        if (!onDeck &&
            center.dx >= DriveMap.canalLeft &&
            center.dx < DriveMap.canalRight) {
          continue;
        }
        final onRoad = game.map.onRoad(center);
        final dug =
            DriveMap.trench.contains(center) ||
            DriveMap.roadworks.contains(center);
        final closure =
            center.dx > DriveMap.closure.left &&
            center.dx < DriveMap.closure.right;
        final noise = ((i * 17 + j * 33) % 7) / 180;
        final base = dug
            ? const Color(0xff40333e)
            : onRoad
            ? _road
            : closure && center.dy < -14
            ? const Color(0xff685d67)
            : _pedestrian;
        final color = Color.lerp(base, const Color(0xffe7bf9e), noise)!;
        final y = dug
            ? -.74
            : onRoad
            ? 0.0
            : DriveMap.curbHeight;
        final builder = _MeshBuilder();
        double height(double x, double z) {
          if (!onRoad && !dug && DriveMap.finishWalk.contains(center)) {
            return game.map.elevation(Offset(x, z));
          }
          return y + (onDeck ? DriveMap.bridgeHeight(x) : 0);
        }

        final l = r.left - center.dx, rr = r.right - center.dx;
        final t = r.top - center.dy, b = r.bottom - center.dy;
        final deck = game._worldModels.roadTexture?.deck;
        if (onRoad && !dug && deck != null) {
          final road = DriveMap.roads.firstWhere(
            (road) => road.contains(center),
          );
          final eastWest = road.width >= road.height;
          final lo = eastWest ? r.left : r.top;
          final hi = eastWest ? r.right : r.bottom;
          final slope =
              (height(r.right, center.dy) - height(r.left, center.dy)) /
              r.width;
          final across = eastWest
              ? _Vec3(0, 0, road.height)
              : _Vec3(road.width, 0, 0);
          final along = eastWest
              ? _Vec3(10, 10 * slope, 0)
              : const _Vec3(0, 0, 10);
          for (var meter = (lo / 10).floor() * 10.0; meter < hi; meter += 10) {
            final x = eastWest ? meter : road.left;
            final z = eastWest ? road.top : meter;
            deck.tile(
              builder,
              _Vec3(
                x - center.dx,
                height(r.left, center.dy) + (x - r.left) * slope,
                z - center.dy,
              ),
              across,
              along,
              color,
              clip: r.shift(-center),
              painted:
                  road != DriveMap.garageParking &&
                  !DriveMap.railBed.contains(center) &&
                  !(closure && road == DriveMap.mainRoad),
            );
          }
        } else {
          builder.face(
            [
              _Vec3(l, height(r.left, r.top), t),
              _Vec3(l, height(r.left, r.bottom), b),
              _Vec3(rr, height(r.right, r.bottom), b),
              _Vec3(rr, height(r.right, r.top), t),
            ],
            color,
            bothSides: true,
            material: dug
                ? _Surface.plaster
                : onRoad
                ? _Surface.asphalt
                : _Surface.pavers,
          );
        }
        if (!onRoad &&
            !dug &&
            (r.top == -6.4 ||
                r.top == 6.4 ||
                r.bottom == -6.4 ||
                r.bottom == 6.4)) {
          final curb = center.dy > 0 ? t : b;
          builder.face(
            [
              _Vec3(l, onDeck ? DriveMap.bridgeHeight(r.left) : 0, curb),
              _Vec3(rr, onDeck ? DriveMap.bridgeHeight(r.right) : 0, curb),
              _Vec3(rr, height(r.right, r.top) - .005, curb),
              _Vec3(l, height(r.left, r.top) - .005, curb),
            ],
            const Color(0xffae9c86),
            bothSides: true,
          );
        }
        final canPaint =
            deck == null &&
            onRoad &&
            !dug &&
            (center.dx < 204 || center.dx > 268) &&
            !DriveMap.railBed.contains(center);
        if (canPaint) {
          for (final side in [-1.0, 1.0]) {
            final edge = side * 6.08;
            if (!r.contains(Offset(center.dx, edge)) ||
                game.map.onRoad(Offset(center.dx, side * 6.5))) {
              continue;
            }
            final leftY = height(r.left, edge) + .017;
            final rightY = height(r.right, edge) + .017;
            final z = edge - center.dy;
            builder.face(
              [
                _Vec3(l, leftY, z - .045),
                _Vec3(l, leftY, z + .045),
                _Vec3(rr, rightY, z + .045),
                _Vec3(rr, rightY, z - .045),
              ],
              const Color(0xffb6aea0),
              bothSides: true,
            );
          }
        }
        if (canPaint &&
            r.contains(Offset(center.dx, .004)) &&
            r.width > 1.0 &&
            i % 2 == 0) {
          final dashLeft = height(r.left + .35, 0) + .019;
          final dashRight = height(r.right - .28, 0) + .019;
          builder.face(
            [
              _Vec3(l + .35, dashLeft, .014),
              _Vec3(l + .35, dashLeft, .105),
              _Vec3(rr - .28, dashRight, .105),
              _Vec3(rr - .28, dashRight, .014),
            ],
            const Color(0xffad9f87),
            bothSides: true,
          );
        }
        yield builder.model(_at(center, 0), r.size.longestSide * .76 + 1);
      }
    }

    for (final x in const <double>[46, 150, 182, 278, 318, 392]) {
      final builder = _MeshBuilder();
      for (var i = 0; i < 8; i++) {
        final z = -5.6 + i * 1.5;
        builder.ground(
          Rect.fromLTWH(-1.4, z, 2.8, .53),
          .019,
          const Color(0xffada39b),
        );
      }
      yield builder.model(_Vec3(x, 0, 0), 6.5);
    }

    if (game._worldModels.roadTexture?.deck != null) return;
    for (var x = 190.0; x < 275; x += 8) {
      final builder = _MeshBuilder();
      builder.ground(
        const Rect.fromLTWH(-2, -.06, 4, .12),
        .018,
        const Color(0xffaa9b7e),
      );
      yield builder.model(_Vec3(x, 0, 22), 2.5);
    }
  }

  void _buildStreet() {
    for (final building in game.map.buildings) {
      _addBuilding(building);
    }
    for (final point in _storyLamps) {
      _addLampLight(point);
    }

    _streetSign(const Offset(148, -8.4), 'شارع أحمد عرابي');
    _streetSign(const Offset(12.2, -8.4), 'حي السلام');
    _streetSign(const Offset(183, -8.6), 'تل البلد');
    _streetSign(DrivePlace.fork.point, 'تحويلة تل البلد');
    _streetSign(const Offset(201, -16), 'الممر المختصر');
    _streetSign(const Offset(200, 24), 'الشارع الجانبي المنوّر');
    _streetSign(DrivePlace.sign.point, '١٨ • ورشة النور');

    for (final x in [208.0, 264.0]) {
      final builder = _MeshBuilder();
      for (var i = 0; i < 4; i++) {
        final z = -5.1 + i * 3.3;
        builder.box(_Vec3(0, .04, z), .42, .89, .27, const Color(0xffc08056));
        builder.box(_Vec3(0, .76, z), .49, .13, .38, _lampGlass, glow: true);
      }
      builder.box(
        const _Vec3(0, .42, 0),
        .16,
        .26,
        11.4,
        const Color(0xffd59b67),
      );
      _fixtures.add(builder.model(_Vec3(x, 0, 0), 6));
    }

    final roadworks = _MeshBuilder();
    for (final side in [-4.84, 4.84]) {
      roadworks.box(
        _Vec3(0, -.74, side),
        28,
        .77,
        .18,
        const Color(0xff6c5554),
      );
    }
    for (final side in [-14.03, 14.03]) {
      roadworks.box(
        _Vec3(side, -.74, 0),
        .15,
        .77,
        9.62,
        const Color(0xff725b59),
      );
    }
    for (final x in [-10.0, -3.5, 4.0, 9.3]) {
      roadworks.box(
        _Vec3(x, -.72, 2.7),
        2.5,
        .29,
        .42,
        const Color(0xff9a745c),
      );
    }
    _fixtures.add(roadworks.model(const _Vec3(237, 0, 0), 14.9));

    final excavation = _MeshBuilder();
    excavation.box(
      const _Vec3(0, -.72, -3.8),
      8.3,
      .84,
      .41,
      const Color(0xff76605d),
    );
    excavation.box(
      const _Vec3(0, -.72, 3.6),
      8.3,
      .84,
      .41,
      const Color(0xff76605d),
    );
    excavation.box(
      const _Vec3(-4.05, -.72, 0),
      .28,
      .84,
      7,
      const Color(0xff76605d),
    );
    excavation.box(
      const _Vec3(4.05, -.72, 0),
      .28,
      .84,
      7,
      const Color(0xff76605d),
    );
    for (var i = 0; i < 17; i++) {
      excavation.box(
        _Vec3(-4.8 + i * .60, .095, -.69),
        .57,
        .095,
        1.55,
        i.isEven ? const Color(0xffa37a55) : const Color(0xff876746),
        material: _Surface.wood,
      );
    }
    _fixtures.add(excavation.model(const _Vec3(229, 0, -18.5), 6));
  }

  void _addBuilding(DriveBuilding building) {
    final r = building.area;
    final center = r.center;
    final front = center.dy > 0 ? -1.0 : 1.0;
    final face = r.height / 2 * front;
    final oldMosque = building == DriveMap.hamadaOldMosque;
    if (building.sign case final name?) {
      _signs.add((
        name: name,
        point: _Vec3(
          center.dx + (oldMosque ? _mosqueDoorway : 0),
          oldMosque ? 3.85 : 2.91,
          center.dy + face + front * .22,
        ),
        directional: false,
      ));
    }
    if (_hasPackBuilding(building)) return;

    final b = _MeshBuilder();
    const colors = [
      Color(0xff978275),
      Color(0xffae9480),
      Color(0xff887d83),
      Color(0xffb4967f),
      Color(0xffa19b90),
      Color(0xffd2c5aa),
    ];
    final color = colors[building.style];
    final w = r.width, d = r.height, h = building.height;
    final wallMaterial = building.style == 2 || building.style == 3
        ? _Surface.brick
        : _Surface.plaster;
    // The facade supplies its own front wall around the window and door openings.
    b.box(
      const _Vec3(0, .17, 0),
      w,
      h,
      d,
      color,
      material: wallMaterial,
      openZ: front.toInt(),
    );
    b.box(
      _Vec3(0, h + .07, 0),
      w + .24,
      .27,
      d + .24,
      Color.lerp(color, _charcoal, .15)!,
      material: _Surface.plaster,
    );
    if (oldMosque) {
      _oldHamadaMosque(b, building, front);
    } else {
      _facade(b, building, front, face, color, wallMaterial);
    }

    final model = b.model(_at(center, 0), math.max(w, d) + 7);
    if (oldMosque) {
      _mosqueExterior = model;
    } else {
      _fixtures.add(model);
    }
  }

  void _facade(
    _MeshBuilder b,
    DriveBuilding building,
    double front,
    double z,
    Color wall,
    _Surface surface,
  ) {
    final w = building.area.width,
        d = building.area.height,
        h = building.height;
    final trim = Color.lerp(wall, const Color(0xffdbcaad), .32)!;
    final details = _MeshBuilder();
    void fill(
      double l,
      double r,
      double low,
      double top, {
      Color? color,
      double inset = 0,
      _Surface? material,
      bool glow = false,
    }) {
      if (r - l < .005 || top - low < .005) return;
      final depth = z - front * inset;
      final points = [
        _Vec3(l, low, depth),
        _Vec3(r, low, depth),
        _Vec3(r, top, depth),
        _Vec3(l, top, depth),
      ];
      b.face(
        front > 0 ? points : points.reversed.toList(),
        color ?? wall,
        material: material,
        glow: glow,
      );
    }

    final bays = math.max(1, (w / 2.45).floor());
    final bay = w / bays;
    final shop = building.sign != null;
    var top = .17;
    for (var floor = 0; top + .25 < h; floor++) {
      final base = floor == 0 ? .23 : (floor - 1) * 2.10 + 3.24;
      if (base + .22 > h) break;
      final crown = math.min(h, base + (floor == 0 ? 1.96 : 1.03));
      fill(-w / 2, w / 2, top, base, material: surface);
      for (var i = 0; i < bays; i++) {
        final left = -w / 2 + i * bay;
        final x = left + bay * .5;
        final brick = floor == 0;
        final framed = !brick || shop;
        final width = brick ? (shop ? 1.54 : .91) : 1.12;
        final l = x - width / 2, r = x + width / 2;
        fill(left, l, base, crown, material: surface);
        fill(r, left + bay, base, crown, material: surface);
        final lit = !brick && (i * 3 + floor + building.style) % 6 <= 1;
        fill(
          l,
          r,
          base,
          crown,
          inset: .22,
          color: brick
              ? (shop ? const Color(0xff747274) : const Color(0xff5e493d))
              : (lit ? const Color(0xffd99f60) : const Color(0xff40515b)),
          material: brick ? (shop ? _Surface.shutter : _Surface.wood) : null,
          glow: lit,
        );
        final reveal = Color.lerp(trim, const Color(0xff25252c), .28)!;
        for (final side in [l, r]) {
          b.face(
            [
              _Vec3(side, base, z),
              _Vec3(side, base, z - front * .23),
              _Vec3(side, crown, z - front * .23),
              _Vec3(side, crown, z),
            ],
            reveal,
            bothSides: true,
          );
        }
        if (framed) {
          b.box(_Vec3(x, crown - .033, z), width + .15, .087, .16, trim);
        }
        if (!brick) {
          b.box(
            _Vec3(x, base - .041, z - front * .021),
            width + .18,
            .093,
            .34,
            trim,
          );
          b.box(
            _Vec3(x, base, z - front * .149),
            .052,
            crown - base,
            .043,
            const Color(0xff544c43),
          );
          details.face(
            [
              _Vec3(l + .11, base + .22, z - front * .20),
              _Vec3(l + .27, base + .19, z - front * .20),
              _Vec3(r - .08, crown - .22, z - front * .20),
              _Vec3(r - .08, crown - .13, z - front * .20),
            ],
            const Color(0x445fb3c2),
            bothSides: true,
          );
          if ((i + floor) % 4 == 0 && h > 4.7) {
            final rail = z + front * .58;
            b.box(_Vec3(x, base - .15, z + front * .24), 1.58, .13, .72, trim);
            b.tube(
              _Vec3(x - .73, base + .43, rail),
              _Vec3(x + .73, base + .43, rail),
              .028,
              _darkSteel,
              sides: 5,
            );
            for (var spindle = 0; spindle < 6; spindle++) {
              final sx = x - .70 + spindle * .28;
              details.tube(
                _Vec3(sx, base - .02, rail),
                _Vec3(sx, base + .43, rail),
                .017,
                _darkSteel,
                sides: 5,
                caps: false,
              );
            }
          } else if ((i * 2 + floor) % 4 == 1) {
            final unit = _Vec3(x + .58, base - .49, z + front * .11);
            details.box(unit, .61, .34, .29, const Color(0xffb9b2a3));
            details.ellipsoid(
              unit + _Vec3(0, .17, front * .15),
              .121,
              .122,
              .012,
              _darkSteel,
            );
            for (var fin = 0; fin < 4; fin++) {
              final y = unit.y + .070 + fin * .061;
              details.tube(
                _Vec3(unit.x - .12, y, z + front * .282),
                _Vec3(unit.x + .12, y, z + front * .282),
                .008,
                _steel,
                sides: 4,
              );
            }
          }
        }
      }
      top = crown;
    }
    fill(-w / 2, w / 2, top, h + .17, material: surface);
    if (shop) {
      final awning = math.min(w / 2 - .28, 3.85);
      final tint = building.style.isEven
          ? const Color(0xff656c53)
          : const Color(0xff845649);
      for (var i = 0; i < 10; i++) {
        final l = -awning + i * awning / 5, r = l + awning / 5;
        final fabric = i.isEven
            ? tint
            : Color.lerp(tint, const Color(0xffd3b79b), .44)!;
        b.face(
          [
            _Vec3(l, 2.51, z + front * .041),
            _Vec3(r, 2.51, z + front * .041),
            _Vec3(r, 2.22, z + front * .92),
            _Vec3(l, 2.22, z + front * .92),
          ],
          fabric,
          bothSides: true,
        );
        details.face(
          [
            _Vec3(l, 2.22, z + front * .92),
            _Vec3(r, 2.22, z + front * .92),
            _Vec3(r, 2.10, z + front * .92),
            _Vec3(l, 2.10, z + front * .92),
          ],
          fabric,
          bothSides: true,
        );
      }
      b.box(
        _Vec3(0, 2.61, z + front * .09),
        math.min(w - 1, 7.8),
        .64,
        .15,
        const Color(0xff3f555a),
      );
    }
    b.box(
      _Vec3(0, h + .24, z - front * .12),
      w,
      .38,
      .23,
      trim,
      material: _Surface.plaster,
    );
    if ((building.area.left.floor() + building.style).isEven) {
      final roof = _Vec3(w * .27, h + .33, -front * d * .25);
      b.cylinder(
        roof,
        .56,
        .89,
        const Color(0xff44494b),
        sides: 10,
        topRadius: .52,
      );
      b.dome(roof + const _Vec3(0, .89, 0), .53, .20, const Color(0xff565a57));
      for (final y in [.17, .54, .84]) {
        details.cylinder(
          roof + _Vec3(0, y, 0),
          .565 - y * .036,
          .027,
          const Color(0xff626763),
          sides: 10,
        );
      }
    }
    _nearFixtures.add(
      details.model(_at(building.area.center, 0), math.max(w, d) * .83),
    );
  }

  void _oldHamadaMosque(_MeshBuilder b, DriveBuilding building, double front) {
    final bounds = building.area;
    final face = bounds.height / 2 * front;
    final roof = building.height + .17;
    final plinth = .17;
    const stucco = Color(0xffd2c5aa);
    const reveal = Color(0xffad9a7d);
    const stone = Color(0xff988974);
    const bronze = Color(0xff7c644a);
    const panelInk = Color(0xff3d5057);
    const doorway = _mosqueDoorway;

    // A fictional neighborhood exterior, pending photographs of this mosque.
    const domeX = -1.65;
    final drum = _Vec3(domeX, roof + .12, face - front * 2.87);
    b.cylinder(drum, 2.45, .42, stone, topRadius: 2.34, sides: 18);
    b.dome(
      drum + const _Vec3(0, .42, 0),
      2.31,
      1.18,
      const Color(0xffa1a69a),
      slices: 22,
      rings: 7,
    );
    b.cylinder(drum + const _Vec3(0, 1.54, 0), .043, .31, bronze, sides: 8);

    final tower = _Vec3(7.55, roof + .12, -3.3);
    b.box(tower, 1.52, .72, 1.43, reveal, material: _Surface.plaster);
    b.cylinder(
      tower + const _Vec3(0, .71, 0),
      .65,
      2.49,
      stucco,
      topRadius: .52,
      sides: 8,
    );
    b.cylinder(tower + const _Vec3(0, 3.15, 0), .68, .14, stone, sides: 8);
    b.cylinder(
      tower + const _Vec3(0, 3.29, 0),
      .42,
      .72,
      stucco,
      topRadius: .37,
      sides: 8,
    );
    b.dome(
      tower + const _Vec3(0, 4.0, 0),
      .46,
      .48,
      const Color(0xffa1a69a),
      slices: 14,
    );
    b.cylinder(tower + const _Vec3(0, 4.45, 0), .034, .23, bronze, sides: 8);

    void plaster(List<_Vec3> points) =>
        b.face(points, stucco, bothSides: true, material: _Surface.plaster);
    void panel(double left, double right, double bottom, double top) {
      plaster([
        _Vec3(left, bottom, face),
        _Vec3(right, bottom, face),
        _Vec3(right, top, face),
        _Vec3(left, top, face),
      ]);
    }

    var pier = -bounds.width / 2;
    for (final (x, half, low, spring, rise, door) in [
      (-6.25, .57, 1.35, 2.62, .48, false),
      (doorway, 1.08, .26, 2.17, .96, true),
      (5.00, .57, 1.35, 2.62, .48, false),
      (7.55, .57, 1.35, 2.62, .48, false),
    ]) {
      final inset = face - front * (door ? .29 : .17);
      panel(pier, x - half, plinth, roof);
      panel(x - half, x + half, plinth, low);
      pier = x + half;
      _Vec3 top(int i, double margin, double depth) {
        final angle = i * math.pi / 12;
        return _Vec3(
          x + math.cos(angle) * (half + margin),
          spring + math.sin(angle) * (rise + margin),
          depth,
        );
      }

      b.face(
        [
          _Vec3(x - half, low, inset),
          _Vec3(x + half, low, inset),
          for (var i = 0; i <= 12; i++) top(i, 0, inset),
        ],
        door ? const Color(0xff6e5140) : const Color(0xff465252),
        bothSides: true,
        material: door ? _Surface.wood : null,
      );
      for (var i = 0; i < 12; i++) {
        final start = top(i, 0, face), end = top(i + 1, 0, face);
        plaster([
          start,
          end,
          _Vec3(end.x, roof, face),
          _Vec3(start.x, roof, face),
        ]);
        b.face(
          [start, end, top(i + 1, 0, inset), top(i, 0, inset)],
          reveal,
          bothSides: true,
        );
        if (door) {
          final edge = face + front * .083;
          b.face(
            [
              top(i, 0, edge),
              top(i + 1, 0, edge),
              top(i + 1, .15, edge),
              top(i, .15, edge),
            ],
            reveal,
            bothSides: true,
            material: _Surface.plaster,
          );
        }
      }
      for (final side in [-1.0, 1.0]) {
        final jamb = x + side * half;
        b.face(
          [
            _Vec3(jamb, low, face),
            _Vec3(jamb, low, inset),
            _Vec3(jamb, spring, inset),
            _Vec3(jamb, spring, face),
          ],
          reveal,
          bothSides: true,
        );
        if (door) {
          b.box(
            _Vec3(jamb + side * .064, low, face),
            .155,
            spring - low,
            .17,
            reveal,
            material: _Surface.plaster,
          );
          b.ellipsoid(
            _Vec3(x + side * .14, 1.33, inset + front * .05),
            .034,
            .048,
            .025,
            bronze,
            sides: 7,
          );
        }
      }
      if (!door) {
        b.box(_Vec3(x, low - .078, face), half * 2 + .15, .10, .26, stone);
        for (final offset in [-.29, 0.0, .29]) {
          b.tube(
            _Vec3(x + offset, low, inset + front * .035),
            _Vec3(x + offset, spring + .12, inset + front * .035),
            .018,
            _darkSteel,
            sides: 5,
          );
        }
      }
    }
    panel(pier, bounds.width / 2, plinth, roof);

    b.box(_Vec3(doorway, plinth, face + front * .48), 2.85, .085, .96, stone);
    b.box(
      _Vec3(doorway, plinth + .085, face + front * .25),
      2.53,
      .073,
      .54,
      reveal,
    );
    b.box(_Vec3(doorway, 3.58, face + front * .085), 3.34, .55, .17, panelInk);

    final plaque = DrivePlace.hamadaOldMosquePlaque;
    final plaqueX = plaque.point.dx - bounds.center.dx;
    b.box(_Vec3(plaqueX, 1.02, face + front * .064), 1.72, .34, .13, bronze);
    b.box(
      _Vec3(plaqueX, 1.062, face + front * .130),
      1.62,
      .256,
      .039,
      panelInk,
    );
    _signs.add((
      name: plaque.label,
      point: _Vec3(plaque.point.dx, 1.19, bounds.bottom + .19),
      directional: true,
    ));

    for (final x in [doorway - 1.85, doorway + 1.85]) {
      final lamp = _Vec3(x, 2.44, face + front * .32);
      b.tube(
        lamp + _Vec3(0, .23, -front * .24),
        lamp + const _Vec3(0, .18, 0),
        .024,
        _darkSteel,
        sides: 6,
      );
      b.ellipsoid(lamp, .105, .145, .099, _lampGlass, glow: true);
      b.dome(lamp + const _Vec3(0, .121, 0), .128, .095, _darkSteel);
      final light = _at(bounds.center, 0) + lamp;
      _lampLights.add((
        from: light,
        along: _Vec3(0, -.94, front * .31).unit,
        range: 4.6,
        strength: .96,
      ));
      _mosquePools.add(light.ground.translate(0, front * .81));
    }
  }

  void _addLampLight(Offset point) {
    final arm = point.dy < 0 ? .77 : -.77;
    final center = _at(point, game.map.elevation(point));

    _lampLights.add((
      from: center + _Vec3(0, 4.65, arm),
      along: _Vec3(0, -1, arm * .27).unit,
      range: 7.3,
      strength: .82,
    ));
    _streetPools.add(point.translate(0, arm * 1.75));
  }

  void _streetSign(Offset point, String label) {
    final b = _MeshBuilder();
    b.cylinder(
      const _Vec3(0, .17, 0),
      .052,
      2.26,
      const Color(0xff6c646d),
      sides: 6,
    );
    b.box(const _Vec3(0, 1.87, 0), 1.66, .46, .095, const Color(0xff36545d));
    _fixtures.add(b.model(_at(point, 0), 2.7));
    _signs.add((name: label, point: _at(point, 2.13), directional: true));
  }

  _Model _buildGate() {
    final b = _MeshBuilder();
    for (var i = 0; i < 12; i++) {
      b.box(_Vec3(0, .17, -5.4 + i), .10, 1.27, .12, const Color(0xffa49b8e));
    }
    b.box(const _Vec3(0, 1.23, 0), .12, .12, 11, const Color(0xffb7ac9b));
    return b.model(const _Vec3(230, 0, 22), 6.2);
  }

  _Model _buildWorkshopLight() {
    final b = _MeshBuilder();
    for (final z in [-.47, .94]) {
      b.ellipsoid(_Vec3(0, 2.94, z), .67, .05, .11, _lampGlass, glow: true);
    }
    return b.model(const _Vec3(423.22, 0, -24.04), 3.4);
  }

  void paintVehiclePreview(Canvas canvas, Size size, DriveVehicle kind) {
    canvas.save();
    final area = Offset.zero & size;
    canvas.clipRRect(RRect.fromRectAndRadius(area, const Radius.circular(8)));
    canvas.drawRect(
      area,
      Paint()
        ..shader = Gradient.linear(area.topCenter, area.bottomCenter, const [
          Color(0xff292e4a),
          Color(0xff4f4a50),
        ]),
    );
    final isCabin = kind == DriveVehicle.tukTuk || kind == DriveVehicle.car;
    final preview = _previewRenderer;
    final camera = _DriveProjection(
      size,
      isCabin ? const _Vec3(-2.95, 1.65, 3.55) : const _Vec3(-2.58, 1.53, 2.89),
      _Vec3(0, isCabin ? .88 : .63, 0),
    );
    preview.begin(camera, size, const []);
    _vehicle(
      _vehicleStyle(kind),
      Offset.zero,
      0,
      target: preview,
      steadyLight: kind.motorized,
    );
    preview.draw(canvas);
    canvas.restore();
  }

  int _vehicleStyle(DriveVehicle kind) => _driveVehicleModels[kind]!.style;

  void _vehicle(
    int style,
    Offset point,
    double yaw, {
    double? currentY,
    bool nativeBody = false,
    bool steadyLight = false,
    bool braking = false,
    _DriveRenderer? target,
  }) {
    final renderer = target ?? _renderer;
    final ground = target == null
        ? game.map.elevation(point, driving: true, currentY: currentY)
        : 0.0;
    final anchor = _at(point, ground);
    if (!renderer.visible(anchor, 2.75)) return;
    if (!nativeBody) {
      game._worldModels.draw(
        renderer,
        _vehicleModelsByStyle[style]!,
        anchor,
        yaw,
        headlights: steadyLight,
        braking: braking,
      );
    }
  }

  static const _shadowInk = Color(0xff171820);
  static const _lampInk = Color(0xffffcc91);
  static final _disk = [
    for (var i = 0; i < 16; i++)
      Offset(math.cos(i * math.pi / 8), math.sin(i * math.pi / 8)),
  ];

  void _groundDisc(
    Offset p,
    double yaw,
    double width,
    double length, {
    bool road = false,
    bool warm = false,
    double? currentY,
  }) {
    final anchor = _at(
      p,
      game.map.elevation(p, driving: road, currentY: currentY) + .021,
    );
    if (!_renderer.visible(anchor, math.max(width, length) / 2)) return;
    final forward = _forward(yaw), right = _forward(yaw + math.pi / 2);
    final ink = warm ? _lampInk : _shadowInk;
    final center = (
      point: anchor,
      color: ink.withValues(alpha: warm ? .25 : .56),
    );
    final middle = ink.withValues(alpha: warm ? .14 : .32);
    final outside = ink.withValues(alpha: 0);
    final onBridge = warm && DriveMap.bridgeFootprint.contains(p);
    _GroundVertex tick(Offset axis, double ratio, Color color) {
      final point =
          anchor +
          right * (axis.dx * width * ratio / 2) +
          forward * (axis.dy * length * ratio / 2);
      final ground = onBridge
          ? Offset(
              point.x,
              point.z.clamp(
                -DriveMap.bridgeHalfWidth,
                DriveMap.bridgeHalfWidth,
              ),
            )
          : point.ground;
      return (
        point: warm ? _at(ground, game.map.elevation(ground) + .022) : point,
        color: ground == point.ground ? color : outside,
      );
    }

    final steps = warm || game.highGraphics ? 1 : 2;
    final inset = warm ? .50 : .41;
    for (var i = 0; i < _disk.length; i += steps) {
      final a = _disk[i], b = _disk[(i + steps) % _disk.length];
      final left = tick(a, inset, middle), right = tick(b, inset, middle);
      _renderer.groundEffect([center, left, right]);
      _renderer.groundEffect([
        left,
        tick(a, 1, outside),
        tick(b, 1, outside),
        right,
      ]);
    }
  }

  void _drawPickupMarker() {
    final city = game.city;
    final target = game.cityDestination;
    final point = city == null
        ? DrivePlace.pickup.point
        : (game._legacyCityDelivery ? target?.roadPoint : target?.point);
    final radius = city == null ? 1.02 : CityDeliverySite.zoneRadius;
    if (point == null || !_renderer.visible(_at(point, 0), radius)) return;
    final center = _at(point, game.map.elevation(point, currentY: 0) + .032);
    final droppingOff = city != null && game.mission == DriveMission.carrying;
    final edge = droppingOff
        ? const Color(0xd9ffc477)
        : const Color(0xaf78e7cc);
    final inner = droppingOff
        ? const Color(0x4bffc477)
        : const Color(0x3b78e7cc);
    for (var i = 0; i < _disk.length; i++) {
      final a = _disk[i], b = _disk[(i + 1) % _disk.length];
      _GroundVertex vertex(Offset direction, double scale, Color color) => (
        point: center + _Vec3(direction.dx * scale, 0, direction.dy * scale),
        color: color,
      );
      _renderer.groundEffect([
        vertex(a, radius, edge),
        vertex(b, radius, edge),
        vertex(b, radius * .82, inner),
        vertex(a, radius * .82, inner),
      ]);
    }
  }

  void _contactShadows(
    List<_ActorFrame> actors,
    DriveParked? vehicle,
    Map<_DriveTraffic, _DriveTrafficFrame> traffic,
  ) {
    void tires(Offset point, double yaw, int style, [double? currentY]) {
      if (!_renderer.visible(_at(point, .4), 2.7)) return;
      final size = style == 1
          ? 1.9
          : style == 0
          ? 1.65
          : 1.0;
      _groundDisc(
        point,
        yaw,
        .86 * size,
        1.54 * size,
        road: true,
        currentY: currentY,
      );
      for (final (x, z) in _vehicleLights[style].axles) {
        final tire = _worldPoint(_at(point, 0), yaw, _Vec3(x, 0, z)).ground;
        _groundDisc(
          tire,
          yaw,
          style == 2 ? .19 : .37,
          .53,
          road: true,
          currentY: currentY,
        );
      }
    }

    if (game.city case final city?) {
      for (final prop in city.nearbyProps(game.position, 29)) {
        final building =
            prop.kind.residential ||
            prop.kind == CityProp.apartment ||
            prop.kind == CityProp.terrace ||
            prop.kind == CityProp.tree ||
            prop.kind == CityProp.shop ||
            prop.kind == CityProp.deliveryOffice ||
            prop.kind == CityProp.mosque;
        if (!building &&
            prop.kind != CityProp.boxes &&
            prop.kind != CityProp.barrel &&
            prop.kind != CityProp.planter &&
            prop.kind != CityProp.bench) {
          continue;
        }
        if ((prop.point - game.position).distanceSquared > 29 * 29) continue;
        _groundDisc(prop.point, prop.yaw, prop.width * 1.42, prop.depth * 1.42);
      }
    }
    for (final point in _streetPools) {
      if ((point - game.position).distance < (game.highGraphics ? 48 : 31)) {
        _groundDisc(point, 0, 7.4, 8.6, warm: true);
      }
    }
    for (final point in _mosquePools) {
      _groundDisc(point, 0, 2.55, 2.45, warm: true);
    }
    if (_city == null) {
      final mosque = DriveMap.hamadaOldMosque.area;
      _groundDisc(
        Offset(mosque.center.dx + _mosqueDoorway, mosque.bottom + .45),
        0,
        3.2,
        1.15,
      );
    }
    for (final actor in actors) {
      if (_packedActors[actor.kind]!.clips.isNotEmpty &&
          actor.motion != _ActorMotion.seated) {
        _groundDisc(
          actor.point.ground,
          actor.yaw,
          .35,
          .43,
          currentY: actor.point.y,
        );
      }
    }
    if (vehicle case final parked?) {
      tires(
        parked.position,
        parked.yaw,
        _vehicleStyle(parked.kind),
        parked.surfaceY,
      );
    }
    for (final MapEntry(key: car, value: pose) in traffic.entries) {
      tires(pose.point, pose.yaw, car.style, pose.surfaceY);
    }
    for (final (style, point) in game.map.streetVehicles) {
      tires(point, math.pi / 2, style);
    }
    if (_city != null) {
      if (game.cityDestination case final target?) {
        _groundDisc(target.roadPoint, 0, 2.2, 2.2, warm: true, road: true);
      }
      return;
    }
    if (game.mission == DriveMission.delivered) {
      _groundDisc(const Offset(423.22, -23.70), 0, 5.4, 8.2, warm: true);
    }
    if (!game._hamadaHelped) {
      _groundDisc(DrivePlace.hamadaTools.point, 0, .56, .42);
    }
    for (final (x, z, _) in _DriveConnectors._posts) {
      _groundDisc(Offset(x, z), 0, .68, .66);
    }

    for (final place in [DrivePlace.tools, DrivePlace.plankSwitch]) {
      _groundDisc(place.point, 0, .93, .81);
    }
    for (final x in [208.0, 264.0]) {
      if ((x - game.position.dx).abs() < 30) {
        for (var i = 0; i < 4; i++) {
          _groundDisc(Offset(x, -5.1 + i * 3.3), 0, .81, .62);
        }
      }
    }
    if (!game.breakerOn) _groundDisc(DrivePlace.breaker.point, 0, .68, .90);
  }

  void _beamSpots(List<_LightCone> lights) {
    final strips = switch (game._graphicsQuality) {
      GraphicsQuality.low => 3,
      GraphicsQuality.medium => 5,
      GraphicsQuality.high => 8,
    };
    for (final light in lights) {
      final walk = light.along.ground;
      if (walk.distance < .001 || light.along.y < -.70) continue;
      final direction = walk / walk.distance;
      final side = Offset(-direction.dy, direction.dx);
      final center = light.from.ground;
      if (!_renderer.visible(
        _at(center + direction * (light.range / 2), 0),
        light.range / 2,
      )) {
        continue;
      }
      _GroundVertex point(int strip, double lane) {
        final fraction = strip / strips;
        final d = 1.15 + light.range * .91 * fraction;
        final width = d * .27 + .13;
        final ground = center + direction * d + side * (width * lane);
        final strength =
            (1 - lane * lane) *
            math.sin(math.pi * fraction).toDouble() *
            (1 - fraction * .68) *
            light.strength;
        final color = const Color(0xffffd78a)
            .withValues(alpha: (.52 * strength).clamp(0.0, .62));
        return (
          point: _at(ground, game.map.elevation(ground) + .023),
          color: color,
        );
      }

      const lanes = [-1.0, -.56, 0.0, .56, 1.0];
      var prev = [for (final lane in lanes) point(0, lane)];
      for (var i = 1; i <= strips; i++) {
        final next = [for (final lane in lanes) point(i, lane)];
        for (var band = 1; band < lanes.length; band++) {
          _renderer.groundEffect([
            prev[band - 1],
            next[band - 1],
            next[band],
            prev[band],
          ]);
        }
        prev = next;
      }
    }
  }

  void _drawSigns(Canvas c, _DriveProjection projection, Size size) {
    final visible =
        <({String name, double depth, Offset at, bool stand, bool plaque})>[];
    for (final sign in _signs) {
      final point = projection.view(sign.point);
      final plaque = sign.directional && sign.name == hamadaOldMosqueName;
      final range = plaque
          ? 12.0
          : (game.flashlightOn || game.headlights ? 35.0 : 27.0);
      if (plaque &&
          (projection.eye.z <= sign.point.z ||
              _playerObscuresPlaque(projection.eye, sign.point))) {
        continue;
      }
      if (point.z < 1.15 || point.z > range || point.x.abs() > point.z * 1.8) {
        continue;
      }
      if (_occluded(projection.eye, sign.point)) continue;
      final screen = projection.screen(point);
      if (!(Offset.zero & size).inflate(36).contains(screen)) continue;
      visible.add((
        name: sign.name,
        depth: point.z,
        at: screen,
        stand: sign.directional,
        plaque: plaque,
      ));
    }
    visible.sort((a, b) => b.depth.compareTo(a.depth));
    for (final label in visible) {
      final p = _labels.putIfAbsent(
        label.name,
        () => TextPainter(
          textDirection: TextDirection.rtl,
          maxLines: 1,
          text: TextSpan(
            text: label.name,
            style: const TextStyle(
              fontFamily: 'Noto Sans Arabic',
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: Color(0xfff7e2b5),
            ),
          ),
        )..layout(),
      );
      final factor = label.plaque
          ? math.min(
              .68,
              projection.focal / label.depth * 1.46 / (p.width + 12),
            )
          : (projection.focal / label.depth * (label.stand ? .032 : .040))
                .clamp(.31, 1.1);
      c.save();
      c.translate(label.at.dx, label.at.dy);
      c.scale(factor);
      final bounds = Rect.fromCenter(
        center: Offset.zero,
        width: p.width + 12,
        height: p.height + 1,
      );
      if (!label.plaque) {
        c.drawRRect(
          RRect.fromRectAndRadius(bounds, const Radius.circular(3)),
          _paint..color = const Color(0xe5354857),
        );
      }
      p.paint(c, Offset(-p.width / 2, -p.height / 2));
      c.restore();
    }
  }

  bool _playerObscuresPlaque(_Vec3 eye, _Vec3 point) {
    if (game.isDriving || game.cameraMode == DriveCamera.firstPerson) {
      return false;
    }
    final ray = point.ground - eye.ground;
    if (ray.distanceSquared < .01) return false;
    final t = (game.position - eye.ground).dot(ray) / ray.distanceSquared;
    if (t <= 0 || t >= 1) return false;
    final pass = eye + (point - eye) * t;
    final feet = game.groundY;
    return (game.position - pass.ground).distanceSquared < .0729 &&
        pass.y >= feet &&
        pass.y <= feet + 1.67;
  }

  bool _occluded(_Vec3 eye, _Vec3 point) {
    final range = point - eye;
    final steps = (range.length / .80).ceil();
    for (var i = 2; i < steps - 1; i++) {
      final next = eye + range * (i / steps);
      if (game.map.cameraBlocked(next.ground, next.y) ||
          _city == null && _connectors.trainBlocks(next)) {
        return true;
      }
    }
    return false;
  }

  void _cockpit(Canvas c, Size size, DriveVehicle kind) {
    final cabin = kind == DriveVehicle.tukTuk || kind == DriveVehicle.car;
    final motorized = kind.motorized;
    final s = size.shortestSide / 430;
    final mid = size.width / 2;
    final y = size.height * .89;
    c.save();
    c.translate(mid, y);
    c.scale(s);
    final width = size.width / s;
    final top = -y / s;
    if (cabin) {
      final frame = Path()
        ..moveTo(-width * .46, top)
        ..quadraticBezierTo(0, top + 104, width * .46, top)
        ..lineTo(width * .37, top)
        ..quadraticBezierTo(0, top + 60, -width * .37, top)
        ..close();
      c.drawPath(frame, _paint..color = const Color(0xff332f33));
      for (final side in [-1.0, 1.0]) {
        final pillar = Path()
          ..moveTo(side * width * .41, top + 9)
          ..lineTo(side * width * .367, top + 18)
          ..lineTo(side * width * .285, 46)
          ..lineTo(side * width * .33, 57)
          ..close();
        c.drawPath(pillar, _paint..color = const Color(0xff373130));
        c.drawLine(
          Offset(side * width * .368, top + 17),
          Offset(side * width * .284, 38),
          _paint
            ..color = const Color(0xff958057)
            ..strokeWidth = 3.3,
        );
      }
      final visor = Path()
        ..moveTo(-width * .29, top + 45)
        ..lineTo(-width * .24, top + 43)
        ..lineTo(width * .21, -26)
        ..lineTo(width * .13, -24)
        ..close();
      c.drawPath(visor, _paint..color = const Color(0x1599b7be));
    }
    final dashboard = Path()
      ..moveTo(cabin ? -width * .305 : -65, 50)
      ..quadraticBezierTo(cabin ? -width * .26 : -54, 4, cabin ? -100 : -45, 0)
      ..quadraticBezierTo(0, cabin ? -24 : -68, cabin ? 100 : 45, 0)
      ..quadraticBezierTo(
        cabin ? width * .26 : 54,
        4,
        cabin ? width * .305 : 65,
        50,
      )
      ..close();
    if (motorized) {
      c.drawPath(
        dashboard,
        _paint
          ..shader = Gradient.linear(
            const Offset(0, -45),
            const Offset(0, 51),
            const [Color(0xff68605b), Color(0xff343236), Color(0xff272529)],
            const [0, .58, 1],
          ),
      );
      _paint.shader = null;
      final gauge = Offset(0, cabin ? -12 : -16);
      c.drawCircle(gauge, 22, _paint..color = const Color(0xff8f8376));
      c.drawCircle(gauge, 19, _paint..color = const Color(0xff20252b));
      c.drawOval(
        Rect.fromCenter(center: gauge.translate(0, -6), width: 29, height: 10),
        _paint..color = const Color(0x414e7994),
      );
      for (var i = 0; i <= 8; i++) {
        final a = math.pi * (1 + i / 8);
        final radial = Offset(math.cos(a), math.sin(a));
        c.drawLine(
          gauge + radial * 13.5,
          gauge + radial * 17.0,
          _paint
            ..color = const Color(0xffc9c0a5)
            ..strokeWidth = 1.2,
        );
      }
      final fraction = (game.speed.abs() / kind.topSpeed).clamp(0.0, 1.0);
      final theta = math.pi * (1 + fraction);
      c.drawLine(
        gauge,
        gauge + Offset(math.cos(theta), math.sin(theta)) * 14,
        _paint
          ..color = const Color(0xffdb8155)
          ..strokeWidth = 1.8,
      );
      c.drawCircle(gauge, 2.25, _paint..color = const Color(0xff979384));
      if (game.headlights) {
        c.drawCircle(
          gauge.translate(0, 9),
          1.8,
          _paint..color = const Color(0xff80b0ba),
        );
      }
    }

    c.translate(0, 7);
    c.rotate(game.steer * .29);
    final span = cabin ? 91.0 : 115.0;
    final bar = Path()
      ..moveTo(-span, -9)
      ..quadraticBezierTo(-span * .51, -1, -25, 11)
      ..quadraticBezierTo(0, 25, 25, 11)
      ..quadraticBezierTo(span * .51, -1, span, -9);
    c.drawPath(
      bar,
      _paint
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 8
        ..shader = Gradient.linear(
          const Offset(0, -15),
          const Offset(0, 23),
          const [Color(0xff8f9899), Color(0xff515456), Color(0xff272829)],
          const [0, .45, 1],
        ),
    );
    _paint.shader = null;
    for (final side in [-1.0, 1.0]) {
      c.drawLine(
        Offset(side * (span - 23), -6),
        Offset(side * (span + 3), -9),
        _paint
          ..strokeWidth = 12
          ..color = const Color(0xff28272a),
      );
      final brake = Path()
        ..moveTo(side * (span - 30), -7)
        ..quadraticBezierTo(side * (span - 11), -23, side * (span + 1), -23);
      c.drawPath(
        brake,
        _paint
          ..strokeWidth = 3
          ..color = const Color(0xff8b908f),
      );
    }
    _paint.style = PaintingStyle.fill;
    final outfit = game._actors.playerKind;
    final mesh = game._actors._meshes[outfit];
    if (mesh != null) {
      final style = _vehicleStyle(kind);
      final hands = _cockpitHands.putIfAbsent((
        outfit,
        style,
        span.round(),
      ), () => _recordCockpitHands(mesh, style, span));
      if (hands != null) c.drawPicture(hands);
    }
    c.restore();
  }

  void dispose() {
    for (final hands in _cockpitHands.values) {
      hands?.dispose();
    }
    _renderer.atlas?.dispose();
    _fallbackRoadTexture?.dispose();
    for (final painter in _labels.values) {
      painter.dispose();
    }
    _labels.clear();
  }
}
