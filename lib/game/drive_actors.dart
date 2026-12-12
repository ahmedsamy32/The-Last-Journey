part of 'drive_game.dart';

enum _PackActor {
  man,
  jacket,
  traditional,
  woman,
  seniorMan,
  seniorWoman,
  parcel,
  backpack,
  cargoCase,
}

enum _ActorMotion { idle, walk, run, seated, interact, cheer }

typedef _ActorSpec = ({
  _DriveModelSpec model,
  Map<_ActorMotion, String> clips,
  int instances,
});

const _manClips = {
  _ActorMotion.idle: 'HumanArmature|Man_Idle',
  _ActorMotion.walk: 'HumanArmature|Man_Walk',
  _ActorMotion.run: 'HumanArmature|Man_Run',
  _ActorMotion.seated: 'HumanArmature|Man_Sitting',
  _ActorMotion.cheer: 'HumanArmature|Man_Clapping',
};

const _womanClips = {
  _ActorMotion.idle: 'Armature|Idle',
  _ActorMotion.walk: 'Armature|Walking',
  _ActorMotion.run: 'Armature|Running',
  _ActorMotion.seated: 'Armature|SitIdle',
  _ActorMotion.interact: 'Armature|PickUp',
};

final _packedActors = <_PackActor, _ActorSpec>{
  _PackActor.man: (
    model: _DriveModelSpec('Man.glb', meters: 1.76, baseYaw: math.pi),
    clips: _manClips,
    instances: 9,
  ),
  _PackActor.jacket: (
    model: _DriveModelSpec(
      'Courier Outfit.glb',
      meters: 1.76,
      baseYaw: math.pi,
    ),
    clips: _manClips,
    instances: 1,
  ),
  _PackActor.traditional: (
    model: _DriveModelSpec(
      'Traditional Colors.glb',
      meters: 1.76,
      baseYaw: math.pi,
    ),
    clips: _manClips,
    instances: 1,
  ),
  _PackActor.woman: (
    model: _DriveModelSpec(
      'Animated Woman.glb',
      meters: 1.67,
      baseYaw: math.pi,
    ),
    clips: _womanClips,
    instances: 6,
  ),
  _PackActor.seniorMan: (
    model: _DriveModelSpec('Senior Man.glb', meters: 1.67, baseYaw: math.pi),
    clips: _manClips,
    instances: 2,
  ),
  _PackActor.seniorWoman: (
    model: _DriveModelSpec('Senior Woman.glb', meters: 1.55, baseYaw: math.pi),
    clips: _womanClips,
    instances: 2,
  ),
  _PackActor.parcel: (
    model: _DriveModelSpec('Delivery Box.glb', meters: .25, baseYaw: math.pi),
    clips: {},
    instances: DriveVehicle.tukTuk.capacity,
  ),
  _PackActor.backpack: (
    model: _DriveModelSpec('Courier Backpack.glb', meters: .47),
    clips: {},
    instances: 1,
  ),
  _PackActor.cargoCase: (
    model: _DriveModelSpec('Rear Cargo Case.glb', meters: .40),
    clips: {},
    instances: 1,
  ),
};

typedef _ActorFrame = ({
  Object key,
  _PackActor kind,
  _Vec3 point,
  double yaw,
  _ActorMotion motion,
  double time,
  bool carrying,
  int? riderStyle,
});

String? _actorClip(_ActorSpec spec, _ActorMotion motion) =>
    spec.clips[motion] ?? spec.clips[_ActorMotion.idle];

double _actorSample(_ActorMotion motion, double seconds, double duration) {
  if (duration <= 0) return 0;
  return switch (motion) {
    _ActorMotion.seated => duration * .55,
    _ActorMotion.interact ||
    _ActorMotion.cheer => math.min(duration * .98, seconds * duration / .76),
    _ => seconds % duration,
  };
}

class _PackActors {
  _PackActors(this.game);

  final DrivingGame game;
  final _meshes = <_PackActor, _PackMesh>{};
  Offset? _crowdCenter;
  List<({CityPlacement prop, int seed})> _crowdSpots = const [];
  _PackActor get playerKind => switch (game.inventory.outfit) {
    ShopItem.deliveryJacket || ShopItem.thermal => _PackActor.jacket,
    ShopItem.traditional => _PackActor.traditional,
    _ => _PackActor.man,
  };
  late final Future<void> loaded = _loadAll();

  static const _streetPeople = [
    _PackActor.woman,
    _PackActor.man,
    _PackActor.seniorMan,
    _PackActor.man,
    _PackActor.woman,
    _PackActor.seniorWoman,
  ];

  static const _storyWalkers = [
    (_PackActor.man, Offset(20.8, 11.55), false, math.pi),
    (_PackActor.woman, Offset(40, 11.25), true, math.pi / 2),
    (_PackActor.man, Offset(157.45, 10.74), false, math.pi),
    (_PackActor.woman, Offset(171.6, 11.45), false, math.pi),
    (_PackActor.man, Offset(243, -16.65), true, -math.pi / 2),
    (_PackActor.woman, Offset(334, 11.6), true, math.pi / 2),
    (_PackActor.man, Offset(424.05, -25.45), false, 0.0),
  ];

  Future<void> _loadAll() async {
    await Future.wait([
      for (final MapEntry(key: kind, value: spec) in _packedActors.entries)
        _load(kind, spec),
    ]);
  }

  Future<void> _load(_PackActor kind, _ActorSpec spec) async {
    final file = spec.model.file;
    try {
      final mesh = await _PackMesh.load(
        'assets/models/$file',
        spec: spec.model,
        clipNames: spec.clips.values.toSet(),
      );
      if (!game._closed) _meshes[kind] = mesh;
    } catch (error) {
      debugPrint('Could not read character asset $file: $error');
    }
  }

  void draw(
    _DriveRenderer renderer,
    List<_ActorFrame> frames,
    _ThermionDriveScene? native,
  ) {
    _ParcelPose? carriedParcel;
    for (final frame in frames) {
      final parcel = frame.key == ('parcel', 0) ? carriedParcel : null;
      final point = parcel?.point ?? frame.point;
      if ((native?.hasActor(frame.key) ?? false) ||
          !renderer.visible(point + const _Vec3(0, .75, 0), 1.5)) {
        continue;
      }
      final mesh = _meshes[frame.kind];
      if (mesh == null) continue;
      final clip = _actorClip(_packedActors[frame.kind]!, frame.motion);
      final shape = mesh.pose(
        clip,
        frame.motion,
        frame.time,
        carrying: frame.carrying,
        riderStyle: frame.riderStyle,
        onParcel: frame.carrying
            ? (grip) {
                carriedParcel = (
                  point: _worldPoint(frame.point, frame.yaw, grip.point),
                  yaw: frame.yaw + grip.yaw,
                  pitch: grip.pitch,
                );
              }
            : null,
      );
      if (shape != null) {
        renderer.add(
          shape,
          position: point,
          yaw: parcel?.yaw ?? frame.yaw,
          roll: parcel?.pitch ?? 0,
        );
      }
    }
  }

  List<_ActorFrame> frames(_Vec3 eye, [_DriveFrustum? cull]) {
    final frames = <_ActorFrame>[];
    final mounted = game.isDriving;
    final firstPerson = game.cameraMode == DriveCamera.firstPerson;
    final position = game.position;
    final roadY = game.groundY;
    final parked = game.vehicle;
    final time = game._poseClock;
    final carrying =
        !mounted &&
        !firstPerson &&
        (game.cargo > 0 || game._gestureTime > 0 && game._gestureParcel);

    if (!firstPerson) {
      final point = _at(position, roadY);
      final style = mounted ? _driveVehicleModels[parked!.kind]!.style : -1;
      final motion = mounted
          ? _ActorMotion.seated
          : !carrying && game._lastReward > 0 && game._gestureTime > 0
          ? _ActorMotion.cheer
          : !game.walking
          ? _ActorMotion.idle
          : game.speed.abs() > 3.7
          ? _ActorMotion.run
          : _ActorMotion.walk;
      frames.add((
        key: game,
        kind: playerKind,
        point: mounted ? _seat(point, game.yaw, style) : point,
        yaw: game.yaw,
        motion: motion,
        time: motion == _ActorMotion.cheer ? .76 - game._gestureTime : time,
        carrying:
            carrying ||
            mounted && parked!.kind == DriveVehicle.bicycle && game.cargo > 0,
        riderStyle: mounted ? style : null,
      ));
    }
    if (mounted && !firstPerson && game.cargo > 0) {
      final base = _at(position, roadY);
      switch (parked!.kind) {
        case DriveVehicle.bicycle:
          // The animated Torso supplies the final back socket in both renderers.
          frames.add(
            _parcel(0, _seat(base, game.yaw, 2), kind: _PackActor.backpack),
          );
        case DriveVehicle.motorcycle:
          frames.add(
            _parcel(
              0,
              _worldPoint(base, game.yaw, _rearRack),
              kind: _PackActor.cargoCase,
            ),
          );
        case DriveVehicle.tukTuk:
          for (var i = 0; i < game.cargo; i++) {
            frames.add(
              _parcel(i, _worldPoint(base, game.yaw, _tukCargo(i, game.cargo))),
            );
          }
        case DriveVehicle.car:
          // Wholesale cargo rides inside the car.
          break;
      }
    } else if (carrying) {
      const local = _Vec3(0, .96, .31);
      frames.add(
        _parcel(0, _worldPoint(_at(position, roadY), game.yaw, local)),
      );
    }
    if (!firstPerson &&
        game.inventory.outfit == ShopItem.thermal &&
        !(mounted && parked!.kind == DriveVehicle.bicycle && game.cargo > 0)) {
      final base = _at(position, roadY);
      final body = mounted
          ? _seat(base, game.yaw, _driveVehicleModels[parked!.kind]!.style)
          : base;
      frames.add((
        key: 'thermal-backpack',
        kind: _PackActor.backpack,
        point: _worldPoint(body, game.yaw, const _Vec3(0, .90, -.20)),
        yaw: game.yaw,
        motion: _ActorMotion.idle,
        time: 0,
        carrying: false,
        riderStyle: null,
      ));
    }

    for (final car in game._traffic) {
      if ((car.style != 2 && car.style != 3) ||
          !game._trafficAwake(car) ||
          (car.detour && !game.breakerOn)) {
        continue;
      }
      if ((car.position - eye.ground).distanceSquared > 26 * 26) continue;
      if (cull?.object(car.position, 1.3) == false) continue;
      final base = _at(
        car.position,
        game.map.elevation(car.position, driving: true, currentY: car.surfaceY),
      );
      frames.add((
        key: car,
        kind: _PackActor.man,
        point: _seat(base, car.yaw, car.style),
        yaw: car.yaw,
        motion: _ActorMotion.seated,
        time: time,
        carrying: false,
        riderStyle: car.style,
      ));
    }

    if (game.city case final city?) {
      frames.addAll(_cityPedestrians(city, eye.ground, time, cull));
    } else {
      for (final (index, (kind, home, moves, facing))
          in _storyWalkers.indexed) {
        final phase = game.elapsed * .84 + index * 1.15;
        final velocity = moves ? math.cos(phase) : 0.0;
        final point = home.translate(moves ? math.sin(phase) * 1.3 : 0, 0);
        if ((point - eye.ground).distanceSquared > 35 * 35) continue;
        frames.add((
          key: index,
          kind: kind,
          point: _at(point, game.map.elevation(point)),
          yaw: moves ? math.atan2(velocity, .13) : facing,
          motion: velocity.abs() > .15 ? _ActorMotion.walk : _ActorMotion.idle,
          time: time + index,
          carrying: false,
          riderStyle: null,
        ));
      }
    }
    return frames;
  }

  static bool _hasSeat(CityPlacement prop) =>
      prop.kind == CityProp.bench || prop.kind == CityProp.shelter;

  Iterable<_ActorFrame> _cityPedestrians(
    CityBuilder city,
    Offset eye,
    double time,
    _DriveFrustum? cull,
  ) sync* {
    const radius = 30.0;
    final center = _crowdCenter;
    if (center == null || (center - eye).distanceSquared > 4 * 4) {
      _crowdCenter = eye;
      _crowdSpots =
          [
            for (final prop in city.nearbyProps(eye, radius + 8))
              if (_hasSeat(prop) ||
                  prop.kind == CityProp.shop ||
                  prop.kind == CityProp.planter)
                (
                  prop: prop,
                  seed:
                      ((prop.point.dx * 37).round() ^
                              (prop.point.dy * 53).round())
                          .abs(),
                ),
          ]..sort((a, b) {
            double distance(CityPlacement prop) =>
                (prop.point - eye).distanceSquared + (_hasSeat(prop) ? 0 : 24);
            return distance(a.prop).compareTo(distance(b.prop));
          });
    }

    var visible = 0;
    for (final (:prop, :seed) in _crowdSpots) {
      final shelter = prop.kind == CityProp.shelter;
      final seated = _hasSeat(prop);
      final storefront = prop.kind == CityProp.shop;
      final kind = shelter
          ? (seed % 3 == 0 ? _PackActor.seniorWoman : _PackActor.woman)
          : _streetPeople[seed % _streetPeople.length];
      final pace =
          kind == _PackActor.seniorMan || kind == _PackActor.seniorWoman
          ? .68
          : 1.0;
      final phase = time * pace + seed % 29;
      final forward = math.cos(phase);
      final yaw =
          prop.yaw + (storefront || !seated && forward < 0 ? math.pi : 0);
      final Offset ground;
      if (seated) {
        ground = prop.point;
      } else {
        final gap =
            prop.depth / 2 + (storefront ? .75 : .72 + math.sin(phase) * .40);
        final side = storefront ? prop.width * (seed.isEven ? .29 : -.29) : 0.0;
        ground = _worldPoint(
          _at(prop.point, 0),
          storefront ? yaw : prop.yaw,
          _Vec3(side, 0, gap),
        ).ground;
      }
      if ((ground - eye).distanceSquared > radius * radius ||
          cull?.object(ground, 1.1) == false ||
          city.roadAt(ground) != null ||
          city.blocked(ground, .28)) {
        continue;
      }

      final origin = _at(ground, game.map.elevation(ground));
      yield (
        key: prop,
        kind: kind,
        point: seated ? _citySeat(origin, prop, kind) : origin,
        yaw: yaw,
        motion: seated
            ? _ActorMotion.seated
            : !storefront && forward.abs() > .12
            ? _ActorMotion.walk
            : _ActorMotion.idle,
        time: phase,
        carrying: false,
        riderStyle: null,
      );
      if (++visible == 4) break;
    }
  }

  static _Vec3 _citySeat(_Vec3 origin, CityPlacement prop, _PackActor kind) {
    // Seat surfaces were measured in the normalized bench and shelter models.
    final surface = prop.kind == CityProp.shelter
        ? _Vec3(0, prop.height * .187, -prop.depth * .33)
        : _Vec3(0, prop.height * .575, -prop.depth * .07);
    final model = _packedActors[kind]!;
    final contact = identical(model.clips, _womanClips)
        ? const _Vec3(.036, .47, 0) * (model.model.meters / 1.67)
        : const _Vec3(0, .45, -.29) * (model.model.meters / 1.76);
    return _worldPoint(origin, prop.yaw, surface - contact);
  }

  _ActorFrame _parcel(
    int index,
    _Vec3 position, {
    _PackActor kind = _PackActor.parcel,
  }) => (
    key: ('parcel', index),
    kind: kind,
    point: position,
    yaw: game.yaw,
    motion: _ActorMotion.idle,
    time: 0,
    carrying: false,
    riderStyle: null,
  );

  static _Vec3 _seat(_Vec3 base, double yaw, int style) {
    return _worldPoint(base, yaw, _riderFit(style).seat);
  }
}
