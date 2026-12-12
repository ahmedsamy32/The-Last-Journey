part of 'drive_game.dart';

class _DriveConnectors {
  _DriveConnectors(this.scene) {
    _buildTracks();
    _buildBridge();
    _buildWorkshop();
    _buildWater();
  }

  final _DriveScenery scene;
  DrivingGame get game => scene.game;
  _DriveRenderer get renderer => scene._renderer;

  static const _concrete = Color(0xffa0917e);
  static const _rail = Color(0xffa5a9aa);
  static const _tie = Color(0xff645346);
  static const _signalRed = Color(0xffc94738);
  static const _white = Color(0xffdfd7be);
  static const _water = Color(0xff496e77);
  static const _posts = [(64.25, -8.45, 0.0), (71.75, 8.45, math.pi)];

  final _waterMesh = <_Model>[];
  final _reflections = <_Model>[];
  late final _Model _baseSignal = _signal();
  late final _Model _activeSignal = _signal(lit: true);
  late final _Model _arm = _barrier();
  late final _Model _engine = _train(coach: false);
  late final _Model _coach = _train(coach: true);

  void _buildTracks() {
    const x = DriveMap.railX;
    const crossing = DriveMap.crossingHalfWidth;
    final slabs = _MeshBuilder();
    for (final (from, to, y) in [
      (-crossing, -6.4, .181),
      (-6.4, 6.4, .013),
      (6.4, crossing, .181),
    ]) {
      slabs.ground(Rect.fromLTRB(-2.15, from, 2.15, to), y, _concrete);
      for (final side in [-1.0, 1.0]) {
        slabs.ground(
          Rect.fromLTRB(side * 1.86 - .032, from, side * 1.86 + .032, to),
          y + .004,
          const Color(0xff615a52),
        );
      }
    }
    for (final (localX, from, to) in [
      (-4.25, -.09, 6.05),
      (4.25, -6.05, .09),
    ]) {
      slabs.ground(
        Rect.fromLTRB(localX - .095, from, localX + .095, to),
        .024,
        const Color(0xffdfd1ab),
      );
    }
    scene._fixtures.add(slabs.model(const _Vec3(x, 0, 0), 12));

    for (final (from, to) in [
      (-42.0, -31.0),
      (-31.0, -20.0),
      (-20.0, -crossing),
      (-crossing, -6.4),
      (-6.4, 6.4),
      (6.4, crossing),
      (crossing, 20.0),
      (20.0, 31.0),
      (31.0, 42.0),
    ]) {
      final mesh = _MeshBuilder();
      final z = (from + to) / 2;
      final inRoad = z.abs() < 6.4;
      final outside = z.abs() > crossing;
      final rise = inRoad ? .023 : .19;
      void strip(double offset, double y, double width, Color color) {
        mesh.box(_Vec3(offset, y, 0), width, .046, to - from + .025, color);
      }

      if (outside) {
        mesh.ground(
          Rect.fromLTRB(-2.32, from - z, 2.32, to - z),
          .182,
          const Color(0xff777166),
        );
        for (var tie = from + .24; tie < to; tie += .61) {
          mesh.box(
            _Vec3(0, .193, tie - z),
            2.48,
            .09,
            .18,
            _tie,
            material: _Surface.wood,
          );
        }
      }
      for (final side in [-.74, .74]) {
        strip(side, rise - .02, .17, _darkSteel);
        strip(side, rise + (outside ? .10 : .014), .095, _rail);
      }
      if (outside) {
        for (final side in [-2.93, 2.93]) {
          for (var f = from; f <= to; f += 2.55) {
            mesh.tube(
              _Vec3(side, .18, f - z),
              _Vec3(side, 1.36, f - z),
              .046,
              _darkSteel,
              sides: 5,
            );
          }
          for (final y in [.47, 1.05]) {
            mesh.tube(
              _Vec3(side, y, from - z),
              _Vec3(side, y, to - z),
              .032,
              _steel,
              sides: 5,
            );
          }
        }
      }
      scene._fixtures.add(mesh.model(_Vec3(x, 0, z), (to - from) * .63 + 2));
    }
    scene._streetSign(const Offset(60, 8.35), 'مزلقان السكة الحديد');
    scene._streetSign(const Offset(77, -8.35), 'مزلقان السكة الحديد');
  }

  _Model _signal({bool lit = false}) {
    final b = _MeshBuilder();
    const signalBody = Color(0xff454343);
    b.cylinder(_modelOrigin, .097, 2.37, _steel, sides: 7);
    b.box(const _Vec3(0, 0, 0), .46, .28, .39, _concrete);
    b.ellipsoid(const _Vec3(0, .79, 0), .21, .24, .17, signalBody, sides: 8);
    b.beam(const _Vec3(0, 1.83, -.38), const _Vec3(0, 2.19, .36), .103, _white);
    b.beam(const _Vec3(0, 1.80, .38), const _Vec3(0, 2.18, -.37), .103, _white);
    for (final side in [-1.0, 1.0]) {
      final lens = _Vec3(0, 1.44, side * .25);
      b.ellipsoid(lens, .16, .145, .149, signalBody);
      b.ellipsoid(
        lens + const _Vec3(-.115, 0, 0),
        .066,
        .102,
        .098,
        lit ? const Color(0xffff402b) : const Color(0xff73433d),
        sides: 8,
        glow: lit,
      );
    }
    return b.model(_modelOrigin, 2.65);
  }

  _Model _barrier() {
    final b = _MeshBuilder();
    for (var i = 0; i < 13; i++) {
      b.box(
        _Vec3(0, -.045, .32 + i * .637),
        .097,
        .088,
        .64,
        i.isEven ? _white : _signalRed,
      );
    }
    return b.model(_modelOrigin, 8.7);
  }

  _Model _train({required bool coach}) {
    final b = _MeshBuilder();
    final tint = coach ? const Color(0xff7a8b7f) : const Color(0xff456b69);
    final length = coach ? 4.2 : 3.8;
    b.loft(
      _modelOrigin,
      [
        (-length, 1.10, 1.16, 1.62),
        (-length + .28, 1.31, 1.24, 1.63),
        (length - .60, 1.30, 1.23, 1.63),
        (length, coach ? 1.11 : 1.03, 1.11, 1.60),
      ],
      tint,
      forward: true,
      curvature: .42,
      sides: 12,
    );
    for (final side in [-1.0, 1.0]) {
      final glass = coach ? const Color(0xffca9e6d) : const Color(0xff45565b);
      for (var i = 0; i < (coach ? 5 : 2); i++) {
        final z = coach ? -3 + i * 1.50 : .73 + i * 1.17;
        b.box(
          _Vec3(side * 1.277, 1.81, z),
          .076,
          .58,
          1.12,
          glass,
          glow: coach && i.isEven,
        );
      }
      b.tube(
        _Vec3(side * 1.33, 1.05, -length + .36),
        _Vec3(side * 1.33, 1.05, length - .57),
        .043,
        _white,
        sides: 4,
      );
      for (final z in [-2.30, 2.30]) {
        b.cylinder(
          _Vec3(side * .82 - .10, .36, z),
          .36,
          .22,
          _darkSteel,
          sides: 10,
          across: true,
        );
      }
    }
    if (!coach) {
      b.box(
        _Vec3(0, 1.82, length - .013),
        1.66,
        .64,
        .071,
        const Color(0xff344d55),
      );
      for (final x in [-.54, .54]) {
        b.ellipsoid(
          _Vec3(x, .964, length + .045),
          .128,
          .112,
          .072,
          _warmLamp,
          glow: true,
        );
      }
    }
    return b.model(_modelOrigin, length + 2);
  }

  bool trainBlocks(_Vec3 point) {
    if (game.railwayPhase != DriveRailPhase.passing || point.y > 3.15) {
      return false;
    }
    final lead = game._railway.trainLead;
    return (point.x - DriveMap.railX).abs() < 1.44 &&
        point.z > lead - 21.25 &&
        point.z < lead + 3.92;
  }

  void drawCrossing() {
    final red =
        game.railwayPhase != DriveRailPhase.open &&
        (game.elapsed * 4).floor().isEven;
    final angle = -(1 - game._railway.armDrop) * 1.47;
    for (final (x, z, yaw) in _posts) {
      final anchor = _Vec3(x, .17, z);
      renderer.add(
        red ? _activeSignal : _baseSignal,
        position: anchor,
        yaw: yaw,
      );
      renderer.add(
        _arm,
        position: anchor + const _Vec3(0, .79, 0),
        yaw: yaw,
        roll: angle,
      );
    }
    if (game.railwayPhase != DriveRailPhase.passing) return;
    final lead = game._railway.trainLead;
    renderer.add(_engine, position: _Vec3(DriveMap.railX, .09, lead));
    renderer.add(_coach, position: _Vec3(DriveMap.railX, .09, lead - 8.43));
    renderer.add(_coach, position: _Vec3(DriveMap.railX, .09, lead - 17.01));
  }

  void _buildBridge() {
    const side = DriveMap.bridgeHalfWidth;
    const left = DriveMap.canalLeft, right = DriveMap.canalRight;
    final deck = _MeshBuilder();
    final bridgeMiddle = (left + right) / 2;
    deck.box(
      const _Vec3(0, DriveMap.deckHeight - .61, 0),
      right - left,
      .58,
      side * 2.03,
      _concrete,
      material: _Surface.plaster,
      openTop: true,
    );
    for (final x in [-6.8, 6.8]) {
      for (final z in [-6.1, 6.1]) {
        deck.box(
          _Vec3(x, DriveMap.waterHeight - .8, z),
          1.36,
          5.32,
          1.03,
          _concrete,
          material: _Surface.plaster,
        );
      }
    }
    for (final z in [-side, side]) {
      for (final (start, end, high) in [
        (DriveMap.bridgeStart, left, left),
        (right, DriveMap.bridgeEnd, right),
      ]) {
        final wall = [
          _Vec3(start - bridgeMiddle, 0, z),
          _Vec3(end - bridgeMiddle, 0, z),
          _Vec3(high - bridgeMiddle, DriveMap.bridgeHeight(high), z),
        ];
        deck.face(
          z > 0 ? wall : wall.reversed.toList(),
          _concrete,
          bothSides: true,
          material: _Surface.plaster,
        );
      }
    }
    scene._fixtures.add(
      deck.model(
        _Vec3(bridgeMiddle, 0, 0),
        (DriveMap.bridgeEnd - DriveMap.bridgeStart) / 2 + side,
      ),
    );

    for (final s in [-1.0, 1.0]) {
      final z = s * side;
      for (var x = DriveMap.bridgeStart; x < DriveMap.bridgeEnd; x += 2.25) {
        final end = math.min(x + 2.25, DriveMap.bridgeEnd);
        final a = DriveMap.bridgeHeight(x), c = DriveMap.bridgeHeight(end);
        final rail = _MeshBuilder();
        rail.box(_Vec3(0, a + .05, 0), .28, .99, .29, _concrete);
        for (final (y, width) in [(.26, .19), (.86, .16)]) {
          rail.beam(
            _Vec3(0, a + y, 0),
            _Vec3(end - x, c + y, 0),
            width,
            _concrete,
          );
        }
        rail.beam(
          _Vec3(0, a - .04, 0),
          _Vec3(end - x, c - .04, 0),
          .29,
          _concrete,
        );
        scene._fixtures.add(rail.model(_Vec3(x, 0, z), 4.5));
      }
    }
    scene._streetSign(const Offset(90, -8.75), 'كوبري عبور ترعة الإسماعيلية');
    scene._streetSign(const Offset(141, 8.9), 'ترعة الإسماعيلية');
    for (final x in [101.9, 127.3]) {
      for (final z in [-30.5, -22.0, -15.0, 15.2, 24.0, 32.2]) {
        _palm(Offset(x + math.sin(z) * .68, z));
      }
    }
  }

  void _palm(Offset point) {
    final mesh = _MeshBuilder();
    final height = 4.55 + math.cos(point.dy * 1.6).abs() * 1.73;
    const bark = Color(0xff857258);
    _Vec3 trunk(double t) => _Vec3(t * t * .37, t * height, t * .14);
    for (var i = 0; i < 7; i++) {
      final t = i / 7;
      mesh.tube(
        trunk(t),
        trunk((i + 1) / 7),
        .177 - t * .087,
        bark,
        end: .158 - t * .067,
        sides: 7,
      );
    }
    for (var i = 0; i < 10; i++) {
      final angle = i * math.pi / 5;
      final facing = _forward(angle);
      final wide = _forward(angle + math.pi / 2);
      final start = trunk(1);
      final middle = start + facing * 1.08 + const _Vec3(0, .28, 0);
      final tip =
          start +
          facing * (2.0 + .27 * math.sin(i * 2.1)) +
          const _Vec3(0, -.48, 0);
      final leaf = i.isEven ? const Color(0xff56684b) : const Color(0xff526a53);
      mesh.face(
        [start, middle + wide * .29, tip, middle - wide * .24],
        leaf,
        bothSides: true,
      );
      mesh.tube(start, middle, .029, const Color(0xff7d7f53), sides: 5);
      mesh.tube(
        middle,
        tip,
        .019,
        const Color(0xff7d7f53),
        end: .006,
        sides: 5,
      );
    }
    scene._fixtures.add(mesh.model(_at(point, .17), height + 1.3));
  }

  void _buildWater() {
    const channel = DriveMap.canalWater;
    final centerX = channel.center.dx;
    final cuts = <double>{
      for (var z = channel.top - 40; z < channel.bottom + 40; z += 8) z,
      channel.bottom + 40,
      -DriveMap.bridgeHalfWidth,
      DriveMap.bridgeHalfWidth,
      -41,
      42,
    }.toList()..sort();
    for (var index = 1; index < cuts.length; index++) {
      final z = (cuts[index - 1] + cuts[index]) / 2;
      final half = (cuts[index] - cuts[index - 1]) / 2;
      final tile = _MeshBuilder();
      final origin = _Vec3(centerX, DriveMap.waterHeight, z);
      tile.face(
        [
          _Vec3(-channel.width / 2, 0, -half),
          _Vec3(-channel.width / 2, 0, half),
          _Vec3(channel.width / 2, 0, half),
          _Vec3(channel.width / 2, 0, -half),
        ],
        _water,
        material: _Surface.water,
        bothSides: true,
      );
      _waterMesh.add(tile.model(origin, channel.width * .72));
      if (z < -41 || z >= 42) {
        for (final side in [-1.0, 1.0]) {
          final land = _MeshBuilder();
          final bank = centerX + side * (channel.width / 2 + 22);
          land.face(
            [
              _Vec3(-22, .14, -half),
              _Vec3(-22, .14, half),
              _Vec3(22, .14, half),
              _Vec3(22, .14, -half),
            ],
            const Color(0xff827464),
            bothSides: true,
            material: _Surface.pavers,
          );
          scene._terrain.add(land.model(_Vec3(bank, 0, z), 24));
        }
      }
      for (final side in [-1.0, 1.0]) {
        if (z.abs() < DriveMap.bridgeHalfWidth) continue;
        final wall = _MeshBuilder();
        final rim = side * (channel.width / 2 + .003);
        final shoreline = side * (channel.width / 2 - 1.01);
        wall.face(
          [
            _Vec3(rim, 2.39, -half),
            _Vec3(rim, 2.39, half),
            _Vec3(shoreline, -.04, half),
            _Vec3(shoreline, -.04, -half),
          ],
          const Color(0xff8f7760),
          material: _Surface.brick,
          bothSides: true,
        );
        _waterMesh.add(wall.model(origin, 14));
      }
      final ripples = _MeshBuilder();
      for (var i = 0; i < 13; i++) {
        final x = math.sin((z * 4 + i * 11) * .73) * (channel.width / 2 - 1.5);
        final localZ = math.cos(i * 7.81 + z) * half * .82;
        final warm = z.abs() < 20 && i % 4 == 0;
        final length = (warm ? 1.75 : .56) + math.sin(i * 5.1).abs() * 1.20;
        ripples.ground(
          Rect.fromCenter(
            center: Offset(x, localZ),
            width: length,
            height: warm ? .096 : .059,
          ),
          .018,
          warm ? const Color(0x65dba974) : const Color(0x415d94a3),
        );
      }
      _reflections.add(ripples.model(origin, channel.width * .72));
    }
  }

  void drawWater(Canvas canvas) {
    if ((renderer.camera.eye.x - DriveMap.canalWater.center.dx).abs() > 110) {
      return;
    }
    for (final tile in _waterMesh) {
      renderer.add(tile);
    }
    renderer.draw(canvas);
    final flow = math.sin(game.elapsed * .78) * .64;
    for (final ripples in _reflections) {
      renderer.add(ripples, position: ripples.anchor + _Vec3(0, 0, flow));
    }
    renderer.draw(canvas);
  }

  void _buildWorkshop() {
    final b = _MeshBuilder();
    const wood = Color(0xff81634c);
    b.box(
      const _Vec3(0, 3.12, -.61),
      6.60,
      .29,
      5.1,
      _concrete,
      material: _Surface.plaster,
    );
    b.box(const _Vec3(0, 2.78, 1.97), 6.48, .54, .19, const Color(0xff42585c));
    b.box(
      const _Vec3(-1.94, .56, -.90),
      1.53,
      .73,
      .58,
      wood,
      material: _Surface.wood,
    );
    b.box(
      const _Vec3(.67, .57, -2.00),
      4.78,
      .85,
      .53,
      wood,
      material: _Surface.wood,
    );
    b.box(
      const _Vec3(.75, 1.38, -1.99),
      .81,
      .27,
      .28,
      const Color(0xff6d908c),
    );
    b.box(
      const _Vec3(1.94, 1.38, -2.0),
      .49,
      .21,
      .34,
      const Color(0xff9b8063),
    );
    b.box(
      const _Vec3(-.98, 1.51, -2.28),
      .43,
      .94,
      .075,
      _darkSteel,
      material: _Surface.shutter,
    );
    scene._fixtures.add(b.model(const _Vec3(423.2, 0, -24.04), 5.5));
    scene._signs.add((
      name: 'ورشة النور للكهرباء',
      point: const _Vec3(423.2, 3.05, -21.94),
      directional: false,
    ));
  }
}
