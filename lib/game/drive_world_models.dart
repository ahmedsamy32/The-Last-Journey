part of 'drive_game.dart';

typedef _StoryProp = ({
  _DriveModelSpec spec,
  _Vec3 point,
  double yaw,
  _Vec3? dimensions,
});

bool _hasPackBuilding(DriveBuilding building) =>
    building != DriveMap.hamadaOldMosque &&
    !building.area.overlaps(DriveMap.finishWalk);

List<_StoryProp> _storyModelPlacements(DriveMap map) {
  final props = <_StoryProp>[];

  void place(
    _DriveModelSpec spec,
    Offset point,
    double yaw, {
    _Vec3? dimensions,
    double? elevation,
  }) {
    props.add((
      spec: spec,
      point: _at(point, elevation ?? map.elevation(point)),
      yaw: yaw,
      dimensions: dimensions,
    ));
  }

  for (final building in map.buildings.where(_hasPackBuilding)) {
    final spec = switch (building.style) {
      2 => _blockModel,
      3 => _cornerModel,
      _ => _homeModel,
    };
    final area = building.area;
    place(
      spec,
      area.center,
      area.center.dy > 0 ? math.pi : 0,
      dimensions: _Vec3(area.width, building.height, area.height),
      elevation: DriveMap.curbHeight,
    );
  }

  for (final point in _storyLamps) {
    final towardRoad = point.dy < 0 ? math.pi : 0.0;
    place(
      _streetLightModel,
      point.translate(0, point.dy < 0 ? .60 : -.60),
      towardRoad,
      elevation: map.elevation(point),
    );
  }

  for (final point in const [
    Offset(57, -11),
    Offset(88, -11.7),
    Offset(141, 11.2),
    Offset(162, -11.2),
    Offset(301, 11.8),
    Offset(345, -10.9),
    Offset(360, 11.15),
    Offset(399, -12.3),
    Offset(441, 11.8),
  ]) {
    place(_treeModel, point, 0);
  }

  for (final point in const [Offset(22.6, -11.8), Offset(296.5, 11.8)]) {
    place(const _DriveModelSpec('Bench.glb', meters: 1.03), point, 0);
  }
  for (final point in const [Offset(18.1, -9.6), Offset(344.8, -9.7)]) {
    place(const _DriveModelSpec('Fire hydrant.glb', meters: .77), point, 0);
  }
  for (final point in const [Offset(145.5, -11.8), Offset(168.5, 11.6)]) {
    place(const _DriveModelSpec('Planter & Bushes.glb', meters: .68), point, 0);
  }
  for (final point in [
    const Offset(174.2, -11.4),
    const Offset(377.1, 12),
    DrivePlace.plankSwitch.point,
  ]) {
    place(_storyBarrel, point, .16);
  }
  for (final point in [
    const Offset(175.4, -11.6),
    const Offset(379.2, 12),
    const Offset(24.2, 11.2),
    DrivePlace.tools.point,
  ]) {
    place(_storyBoxes, point, .28);
  }
  place(_breakerModel, DrivePlace.breaker.point, 0);
  place(_shovelModel, DrivePlace.hamadaTools.point, .42);
  return props;
}

Iterable<Offset> get _storyLamps sync* {
  yield const Offset(62.5, -9.0);
  yield const Offset(73.2, 9.0);
  for (final side in [-1.0, 1.0]) {
    for (final x in [103.4, 114.5, 125.7, 134.1]) {
      yield Offset(x, side * 9.48);
    }
  }
  for (var x = 10.0; x <= 448; x += 15) {
    if ((x >= 55 && x < 82) ||
        (x >= DriveMap.bridgeStart - 3 && x < DriveMap.bridgeEnd) ||
        (x >= 202 && x < 266)) {
      continue;
    }
    yield Offset(x, -8.1);
    if ((x / 15).floor().isEven) yield Offset(x + 5, 8.2);
  }
  for (var x = 189.0; x < 278; x += 14) {
    yield Offset(x, 27.3);
  }
}

class _WorldModels {
  _WorldModels(this.game);

  final DrivingGame game;
  final changes = ValueNotifier(0);
  _RoadTexture? roadTexture;
  final _meshes = <_DriveModelSpec, _Model>{};
  final _lamps = <_DriveModelSpec, Map<_VehicleLamp, _Model>>{};
  late final story = game.city == null
      ? _storyModelPlacements(game.map)
      : <_StoryProp>[];
  late final Future<void> roadLoaded = _loadRoad();
  late final Future<void> loaded = Future.wait([roadLoaded, _loadModels()]);

  Future<void> _loadRoad() async {
    try {
      final texture = game.city == null
          ? await _RoadTexture.fromPack()
          : _RoadTexture.create(const Color(0xff535963));
      if (game._closed) {
        texture.dispose();
        return;
      }
      roadTexture = texture;
      game._scene?._refreshRoads();
      changes.value++;
    } catch (error) {
      debugPrint('Could not load the asphalt texture: $error');
    }
  }

  void dispose() {
    roadTexture?.dispose();
    changes.dispose();
  }

  Future<void> _loadModels() async {
    final city = game.city;
    final specs = {
      ..._vehicleModelsByStyle.values,
      if (city == null) ...[
        for (final prop in story) prop.spec,
      ] else ...[
        for (final MapEntry(key: kind, value: (spec, _)) in _cityMeshes.entries)
          if (kind != CityProp.mosque ||
              city.data.landmarks.any(
                (site) =>
                    site.type == 'place_of_worship' &&
                    site.religion == 'muslim',
              ))
            spec,
      ],
    };

    // Decode a few assets at a time during startup to keep peak memory low.
    final queue = specs.toList();
    const batch = 3;
    for (var i = 0; i < queue.length && !game._closed; i += batch) {
      await Future.wait(queue.skip(i).take(batch).map(_read));
      if (!game._closed) changes.value++;
    }
  }

  Future<void> _read(_DriveModelSpec spec) async {
    try {
      final mesh = await _PackMesh.load(
        'assets/models/${spec.file}',
        spec: spec,
        clipNames: const {},
      );
      if (game._closed) return;
      final model = mesh.pose(null, _ActorMotion.idle, 0);
      if (model != null) {
        _meshes[spec] = model;
        if (mesh.lampMeshes.isNotEmpty) _lamps[spec] = mesh.lampMeshes;
      }
    } catch (error) {
      debugPrint('Could not read world asset ${spec.file}: $error');
    }
  }

  void draw(
    _DriveRenderer renderer,
    _DriveModelSpec spec,
    _Vec3 point,
    double yaw, {
    _Vec3? dimensions,
    bool headlights = false,
    bool braking = false,
  }) {
    final model = _meshes[spec];
    if (model != null) {
      renderer.add(model, position: point, yaw: yaw, dimensions: dimensions);
      final lamps = _lamps[spec];
      if (lamps?[_VehicleLamp.head] case final head? when headlights) {
        renderer.add(head, position: point, yaw: yaw, dimensions: dimensions);
      }
      if (lamps?[_VehicleLamp.brake] case final brake? when braking) {
        renderer.add(brake, position: point, yaw: yaw, dimensions: dimensions);
      }
    }
  }
}
