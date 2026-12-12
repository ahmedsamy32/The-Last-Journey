part of 'drive_game.dart';

/// Android uses an alpha-capable texture above the Flutter landscape painter.
/// The game still owns the camera, physics, controls, and audio.
class DriveModelLayer extends fw.StatefulWidget {
  const DriveModelLayer({
    super.key,
    required this.game,
    this.onInitialized,
    this.onFirstFrame,
  });

  final DrivingGame game;
  final VoidCallback? onInitialized, onFirstFrame;

  @override
  fw.State<DriveModelLayer> createState() => _DriveModelLayerState();
}

class _DriveModelLayerState extends fw.State<DriveModelLayer> {
  _ThermionDriveScene? _models;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb && Platform.isAndroid) {
      unawaited(_open());
    } else if (widget.onInitialized != null || widget.onFirstFrame != null) {
      fw.WidgetsBinding.instance.addPostFrameCallback((_) => _softwareReady());
    }
  }

  Future<void> _open() async {
    try {
      final models = await _ThermionDriveScene.open(widget.game);
      if (!mounted) {
        await models.dispose();
        return;
      }
      setState(() => _models = models);
      widget.game._models = models;
      widget.onInitialized?.call();
      await models.firstFrame.future;
      if (mounted) widget.onFirstFrame?.call();
    } catch (error) {
      debugPrint('Thermion driving scene unavailable: $error');
      _softwareReady();
    }
  }

  void _softwareReady() {
    if (!mounted) return;
    widget.onInitialized?.call();
    widget.onFirstFrame?.call();
  }

  @override
  void dispose() {
    final models = _models;
    if (models != null) {
      widget.game._models = null;
      // Let the texture widget leave the tree before tearing down the viewer.
      unawaited(
        Future<void>.microtask(models.dispose).catchError((Object error) {
          debugPrint('Thermion driving scene cleanup: $error');
        }),
      );
    }
    super.dispose();
  }

  @override
  fw.Widget build(fw.BuildContext context) {
    final models = _models;
    if (models == null) return const fw.SizedBox.shrink();
    return fw.IgnorePointer(
      child: fw.Stack(
        fit: fw.StackFit.expand,
        children: [
          fw.ValueListenableBuilder<bool>(
            valueListenable: models.surfaceEnabled,
            builder: (context, enabled, child) =>
                enabled ? child! : const fw.SizedBox.shrink(),
            child: fw.ValueListenableBuilder<double>(
              valueListenable: models.renderScale,
              builder: (context, scale, child) {
                final media = fw.MediaQuery.of(context);
                return fw.MediaQuery(
                  data: media.copyWith(
                    devicePixelRatio: media.devicePixelRatio * scale,
                  ),
                  child: child!,
                );
              },
              child: th.ThermionWidget(viewer: models.viewer),
            ),
          ),
          fw.RepaintBoundary(
            child: fw.CustomPaint(painter: _DriveWorldOverlay(models)),
          ),
        ],
      ),
    );
  }
}

class _DriveWorldOverlay extends fw.CustomPainter {
  _DriveWorldOverlay(this.models) : super(repaint: models.overlay);
  final _ThermionDriveScene models;

  @override
  void paint(Canvas canvas, Size size) {
    if (models.presentedFrame case final frame? when !models.game._closed) {
      models.game._scene?.drawOverlays(canvas, size, frame, models);
    }
  }

  @override
  bool shouldRepaint(_DriveWorldOverlay oldDelegate) =>
      models != oldDelegate.models;
}

typedef _DriveModelPose = ({
  _Vec3 point,
  double yaw,
  double roll,
  double steer,
});
typedef _DriveCameraFrame = ({_Vec3 eye, _Vec3 focus});
typedef _DriveTrafficFrame = ({
  Offset point,
  double yaw,
  double surfaceY,
  bool braking,
});
typedef _DriveSceneFrame = ({
  _DriveCameraFrame camera,
  List<_ActorFrame> actors,
  Map<_DriveTraffic, _DriveTrafficFrame> traffic,
  DriveParked? vehicle,
  bool showVehicle,
  bool braking,
});

Map<_DriveTraffic, _DriveTrafficFrame> _trafficFrame(
  DrivingGame game, [
  _DriveFrustum? cull,
]) => {
  for (final car in game._traffic)
    if (game._trafficAwake(car) &&
        (!car.detour || game.breakerOn) &&
        (cull?.object(car.position, car.radius + 1) ?? true))
      car: (
        point: car.position,
        yaw: car.yaw,
        surfaceY: car.surfaceY,
        braking: car.warning,
      ),
};

vm.Vector3 _filamentPoint(_Vec3 point) =>
    vm.Vector3(point.x, point.y, -point.z);

class _DriveModelInstance {
  _DriveModelInstance(
    this.asset,
    this.spec,
    this.normalization,
    this._renderables,
    List<th.ThermionEntity> entities,
  ) : _layerMasks = {
        for (final entity in entities)
          entity: _renderables.getLayerMask(entity),
      };

  final th.ThermionAsset asset;
  final _DriveModelSpec spec;
  final vm.Matrix4 normalization;
  final th.RenderableManager _renderables;
  final Map<th.ThermionEntity, int> _layerMasks;
  final _lamps = <th.ThermionEntity, _VehicleLamp>{};
  bool _headlights = false;
  bool _braking = false;
  final wheels =
      <
        ({th.ThermionEntity id, vm.Matrix4 rest, bool front, vm.Vector3? pivot})
      >[];
  _DriveModelPose? _previous;
  vm.Vector3? _previousSize;
  double _previousPitch = 0;
  double _previousRoll = 0, _previousSteer = 0;
  bool? _visible;

  static const _transformTolerance = 1e-4;

  bool get visible => _visible == true;

  Future<void> bindVehicleParts(th.FilamentApp app) async {
    // Match individually named left/right/front/rear wheels. Generic mesh
    // names and grouped tires/rims are left attached to the original body.
    final wheelName = RegExp(
      r'^(?:(?:front|rear|back|left|right)[ _.-]*)*(?:wheel|tire|tyre)[ _.-]*(?:front|rear|back|left|right|fl|fr|rl|rr|lf|rf|lr|rr)(?:[ _.-]*(?:left|right))?(?:[ ._-]*\d+)?$',
      caseSensitive: false,
    );
    final prefixWheel = RegExp(
      r'^(?:front|rear|back|left|right)(?:[ _.-]+(?:front|rear|back|left|right))?[ _.-]+(?:wheel|tire|tyre)$',
      caseSensitive: false,
    );
    final frontWheel = RegExp(r'front|(?:^|[ _.-])(?:fl|fr|lf|rf)(?:$|[ _.-])');
    final carWheel = RegExp(
      r'^normalcar1_(?:frontleftwheel|frontrightwheel|backwheels)_',
    );
    final packedCar = spec == _trafficVehicleModels.first;
    final transforms = app.transformManager;
    final candidates = <th.ThermionEntity, String>{};
    for (final id in await asset.getChildEntities()) {
      final nodeName = app.getNameForEntity(id);
      if (_VehicleLamp.forNode(nodeName) case final lamp?) {
        _lamps[id] = lamp;
        continue;
      }
      final name = nodeName?.trim().toLowerCase();
      if (name != null &&
          (wheelName.hasMatch(name) ||
              prefixWheel.hasMatch(name) ||
              (packedCar && carWheel.hasMatch(name)))) {
        candidates[id] = name;
      }
    }
    for (final MapEntry(:key, :value) in candidates.entries) {
      if (candidates.containsKey(transforms.getParent(key))) continue;
      final bounds = _renderables.isRenderable(key)
          ? _renderables.getBoundingBox(key)
          : null;
      wheels.add((
        id: key,
        rest: transforms.getLocalTransform(key),
        front: frontWheel.hasMatch(value),
        pivot: bounds == null ? null : (bounds.min + bounds.max) * .5,
      ));
    }
  }

  Future<void> place(
    th.TransformManager transforms,
    _DriveModelPose? pose, {
    vm.Vector3? size,
    double pitch = 0,
    bool headlights = false,
    bool braking = false,
  }) {
    if (pose != null) {
      _applyTransform(transforms, pose, size: size, pitch: pitch);
    }
    return _applyVisibility(
      pose != null,
      headlights: headlights,
      braking: braking,
    );
  }

  void _applyTransform(
    th.TransformManager transforms,
    _DriveModelPose pose, {
    vm.Vector3? size,
    double pitch = 0,
  }) {
    final previous = _previous;
    final point = pose.point;
    final previousSize = _previousSize;
    if (previous == null ||
        (point.x - previous.point.x).abs() >= _transformTolerance ||
        (point.y - previous.point.y).abs() >= _transformTolerance ||
        (point.z - previous.point.z).abs() >= _transformTolerance ||
        _angle(pose.yaw - previous.yaw).abs() >= _transformTolerance ||
        (pitch - _previousPitch).abs() >= _transformTolerance ||
        ((size?.x ?? 1) - (previousSize?.x ?? 1)).abs() >=
            _transformTolerance ||
        ((size?.y ?? 1) - (previousSize?.y ?? 1)).abs() >=
            _transformTolerance ||
        ((size?.z ?? 1) - (previousSize?.z ?? 1)).abs() >=
            _transformTolerance) {
      final transform = vm.Matrix4.translationValues(point.x, point.y, -point.z)
        ..rotateY(-pose.yaw)
        ..rotateX(-pitch)
        ..rotateY(spec.baseYaw);
      if (size != null) transform.scaleByDouble(size.x, size.y, size.z, 1);
      transforms.setTransform(asset.entity, transform..multiply(normalization));
      // Keep the applied pose so sub-threshold motion can accumulate.
      _previous = pose;
      _previousSize = size;
      _previousPitch = pitch;
    }
    final rollChanged =
        _angle(pose.roll - _previousRoll).abs() >= _transformTolerance;
    final steerChanged =
        (pose.steer - _previousSteer).abs() >= _transformTolerance;
    if (rollChanged) _previousRoll = pose.roll;
    if (steerChanged) _previousSteer = pose.steer;
    for (final wheel in wheels) {
      if (!rollChanged && (!wheel.front || !steerChanged)) continue;
      final local = vm.Matrix4.copy(wheel.rest);
      final pivot = wheel.pivot;
      if (pivot != null) {
        local.translateByDouble(pivot.x, pivot.y, pivot.z, 1);
      }
      if (wheel.front) local.rotateY(-_previousSteer);
      local.rotateX(-_previousRoll);
      if (pivot != null) {
        local.translateByDouble(-pivot.x, -pivot.y, -pivot.z, 1);
      }
      transforms.setTransform(wheel.id, local);
    }
  }

  Future<void> _applyVisibility(
    bool visible, {
    bool headlights = false,
    bool braking = false,
  }) async {
    final visibilityChanged = _visible != visible;
    if (!visibilityChanged &&
        (!visible || _headlights == headlights && _braking == braking)) {
      return;
    }
    final changes = <Future<void>>[];
    for (final MapEntry(key: entity, value: mask) in _layerMasks.entries) {
      final lamp = _lamps[entity];
      final (wasEnabled, enabled) = switch (lamp) {
        _VehicleLamp.head => (_headlights, headlights),
        _VehicleLamp.brake => (_braking, braking),
        null => (true, true),
      };
      final previousMask = _visible == null || _visible == true && wasEnabled
          ? mask
          : 0;
      final nextMask = visible && enabled ? mask : 0;
      if (previousMask == nextMask) continue;
      changes.add(_renderables.setLayerMask(entity, 0xff, nextMask));
    }
    if (changes.isNotEmpty) await Future.wait(changes);
    _visible = visible;
    _headlights = headlights;
    _braking = braking;
  }
}

class _ThermionDriveScene {
  _ThermionDriveScene(this.game, this.viewer);

  final DrivingGame game;
  final th.ThermionViewer viewer;
  final overlay = ValueNotifier(0);
  final surfaceEnabled = ValueNotifier(true);
  late final renderScale = ValueNotifier(_renderScale(game._graphicsQuality));
  final firstFrame = Completer<void>();
  final _actors = _ThermionPackActors();
  final _playerModels = <DriveVehicle, _DriveModelInstance>{};
  final _masters = <String, th.ThermionAsset>{};
  final _animatedMasters = <String>{};
  final _trafficPool = <int, List<_DriveModelInstance>>{};
  final _trafficModels = <_DriveTraffic, _DriveModelInstance>{};
  final _parkedModels = <Offset, _DriveModelInstance>{};
  final _props = <_StoryProp, _DriveModelInstance>{};
  _DriveModelInstance? _mosque;
  final _cityInstances = <CityProp, List<_DriveModelInstance>>{};
  List<_DriveModelInstance> _buildingShells = const [];
  _NativeCityTerrain? _terrain;
  bool get hasTerrain => ready && (_terrain?.ready ?? false);
  final _citySlots = <CityPlacement, _DriveModelInstance>{};
  Set<CityPlacement> _streamedCityProps = const {};
  Set<CityPlacement> _visibleCityProps = const {};
  _DriveSceneFrame? presentedFrame;
  _DriveCameraFrame? get presentedCamera => presentedFrame?.camera;
  _DriveFrustum? _cityStreamingView;
  bool? _shadowQuality;
  Future<void>? _frameInFlight;
  late final th.Camera _camera;
  late final th.ThermionEntity _headlight;
  late final th.ThermionEntity _flashlight;
  Size? _viewport;
  bool ready = false;
  bool _dirty = true;
  bool _disposed = false;
  bool _registered = false;
  bool _covered = false;
  late final Future<void> Function() _hook = _requestFrame;

  Future<void> _requestFrame() {
    if (_disposed) return Future<void>.value();
    return _frameInFlight ??= _applyFrame().whenComplete(() {
      _frameInFlight = null;
    });
  }

  bool get hasMosque => ready && _mosque != null;
  bool hasStoryProp(_StoryProp prop) => ready && _props.containsKey(prop);
  bool hasActor(Object key) => ready && _actors.contains(key);
  bool hasCityProp(CityPlacement prop) =>
      ready && _visibleCityProps.contains(prop);
  bool? playerVisibility(DriveVehicle kind) =>
      ready ? _playerModels[kind]?.visible : null;
  bool? trafficVisibility(_DriveTraffic car) =>
      ready ? _trafficModels[car]?.visible : null;
  bool? parkedVisibility(Offset point) =>
      ready ? _parkedModels[point]?.visible : null;

  static Future<_ThermionDriveScene> open(DrivingGame game) async {
    th.ThermionFlutterPlugin.instance.setOptions(
      const th.ThermionFlutterOptions(
        nativeOptions: th.NativeOptions(
          androidTextureSource: th.AndroidTextureSource.surfaceProducer,
        ),
      ),
    );
    final viewer = await th.ThermionFlutterPlugin.createViewer();
    final models = _ThermionDriveScene(game, viewer);
    try {
      await models._initialize();
      return models;
    } catch (_) {
      await models.dispose();
      rethrow;
    }
  }

  Future<void> _initialize() async {
    viewer.app.setTargetFramerate(60);
    await viewer.app.setClearOptions(0, 0, 0, 0);
    await viewer.view.setBlendMode(th.BlendMode.transparent);
    await viewer.setViewport(1, 1);
    _camera = await viewer.view.getCamera();
    final transforms = viewer.app.transformManager;
    if (transforms.getParent(_camera.getEntity()) != null) {
      await transforms.setParent(_camera.getEntity(), null);
    }
    await _camera.setExposure(8, 1 / 30, 400);
    await viewer.addDirectLight(
      th.DirectLight.sun(
        colorTemperature: 7900,
        intensity: 650,
        direction: vm.Vector3(-.42, -.81, .39),
      ),
    );
    await viewer.loadIbl(
      'asset://assets/models/dusk_ibl.ktx',
      intensity: game.city == null ? 700 : 2400,
    );
    _headlight = await viewer.addDirectLight(
      th.DirectLight.spot(
        intensity: 0,
        colorTemperature: 4200,
        falloffRadius: 24,
        spotLightConeInner: .14,
        spotLightConeOuter: .31,
        castShadows: false,
      ),
    );

    _flashlight = await viewer.addDirectLight(
      th.DirectLight.spot(
        intensity: 0,
        colorTemperature: 4700,
        falloffRadius: 15,
        spotLightConeInner: .17,
        spotLightConeOuter: .34,
        castShadows: false,
      ),
    );

    for (final MapEntry(key: style, value: spec)
        in _vehicleModelsByStyle.entries) {
      final players = _driveVehicleModels.entries.where(
        (entry) => entry.value.style == style,
      );
      final trafficCount = game._traffic
          .where((car) => car.style == style)
          .length;
      final parked = game.map.streetVehicles.where(
        (entry) => entry.$1 == style,
      );
      final keys = <Object>[
        for (final player in players) player.key,
        for (final (_, point) in parked) point,
      ];
      final count =
          keys.length +
          (game.city == null ? trafficCount : math.min(trafficCount, 8));
      if (count == 0) continue;
      final vehicles = await _load(spec, count: count.toInt(), wheels: true);
      for (final (index, vehicle) in vehicles.indexed) {
        if (index >= keys.length) {
          (_trafficPool[style] ??= []).add(vehicle);
          continue;
        }
        switch (keys[index]) {
          case final DriveVehicle kind:
            _playerModels[kind] = vehicle;
          case final Offset point:
            _parkedModels[point] = vehicle;
        }
      }
    }

    if (game.city == null) {
      await _loadStoryProps();
    } else {
      for (final MapEntry(key: kind, value: (spec, count))
          in _cityMeshes.entries) {
        if (kind == CityProp.mosque &&
            !game.city!.data.landmarks.any(
              (site) =>
                  site.type == 'place_of_worship' && site.religion == 'muslim',
            )) {
          continue;
        }
        _cityInstances[kind] = await _load(spec, count: count);
      }
      _buildingShells = await _load(
        const _DriveModelSpec(
          'City Building Shell.glb',
          meters: 1,
          dimensions: (1, 1, 1),
        ),
        count: 46,
      );
      if (game._scene?._city case final scenery?) {
        _terrain = _NativeCityTerrain(viewer, scenery);
      }
    }
    await _actors.load(this);
    for (final MapEntry(key: file, value: master) in _masters.entries) {
      if (!_animatedMasters.contains(file)) await master.releaseSourceData();
    }
    await viewer.app.registerRequestFrameHook(_hook);
    _registered = true;
    await viewer.setRendering(true);
  }

  Future<void> _loadStoryProps() async {
    final mosque = await _load(_oldMosqueModel);
    if (mosque.isNotEmpty) {
      _mosque = mosque.single;
      final point = DriveMap.hamadaOldMosque.area.center;
      await _mosque!.place(viewer.app.transformManager, (
        point: _at(point, DriveMap.curbHeight),
        yaw: 0,
        roll: 0,
        steer: 0,
      ));
    }
    final groups = <_DriveModelSpec, List<_StoryProp>>{};
    for (final prop in game._worldModels.story) {
      groups.putIfAbsent(prop.spec, () => []).add(prop);
    }
    for (final MapEntry(key: spec, value: placements) in groups.entries) {
      final instances = await _load(spec, count: placements.length);
      for (final (index, model) in instances.indexed) {
        _props[placements[index]] = model;
      }
    }
  }

  Future<List<_DriveModelInstance>> _load(
    _DriveModelSpec spec, {
    int count = 1,
    bool wheels = false,
    bool animated = false,
  }) async {
    try {
      if (animated) _animatedMasters.add(spec.file);
      final existing = _masters[spec.file];
      final master =
          existing ?? await viewer.loadGltf(spec.uri, addToScene: false);
      _masters[spec.file] = master;
      final instances = <th.ThermionAsset>[
        if (existing == null) (await master.getInstances()).first,
      ];
      while (instances.length < count) {
        instances.add(await master.createInstance());
      }
      final transforms = viewer.app.transformManager;
      for (final instance in instances) {
        // GLB nodes keep their authored hierarchy under a world-space root.
        if (transforms.getParent(instance.entity) != null) {
          await transforms.setParent(instance.entity, null);
        }
      }
      final renderables = viewer.app.renderableManager;
      final entities = [
        for (final instance in instances)
          {
            instance.entity,
            ...await instance.getChildEntities(),
          }.where(renderables.isRenderable).toList(),
      ];
      final bounds = _modelBounds(entities.first);
      final extent = bounds.max - bounds.min;
      if (!extent.x.isFinite ||
          !extent.y.isFinite ||
          !extent.z.isFinite ||
          extent.x <= 0 ||
          extent.y <= 0 ||
          extent.z <= 0) {
        throw StateError('Model has an empty bounding box');
      }
      final sourceLength = switch (spec.axis) {
        _ModelAxis.height => extent.y,
        _ModelAxis.width => extent.x,
        _ModelAxis.length => extent.z,
      };
      final scale = spec.meters / sourceLength;
      final dimensions = spec.dimensions;
      final (scaleX, scaleY, scaleZ) = dimensions == null
          ? (scale, scale, scale)
          : (
              dimensions.$1 / extent.x,
              dimensions.$2 / extent.y,
              dimensions.$3 / extent.z,
            );
      final normalization = vm.Matrix4.diagonal3Values(scaleX, scaleY, scaleZ)
        ..translateByDouble(
          -(bounds.min.x + bounds.max.x) / 2,
          -bounds.min.y,
          -(bounds.min.z + bounds.max.z) / 2,
          1,
        );
      final scene = await viewer.view.getScene();
      final models = <_DriveModelInstance>[];
      for (final (index, instance) in instances.indexed) {
        final model = _DriveModelInstance(
          instance,
          spec,
          normalization,
          renderables,
          entities[index],
        );
        if (wheels) await model.bindVehicleParts(viewer.app);
        await model.place(viewer.app.transformManager, null);
        await scene.add(instance);
        models.add(model);
      }
      return models;
    } catch (error) {
      debugPrint('Could not load ${spec.file}: $error');
      return const [];
    }
  }

  vm.Aabb3 _modelBounds(List<th.ThermionEntity> entities) {
    final transforms = viewer.app.transformManager;
    final renderables = viewer.app.renderableManager;
    final bounds = vm.Aabb3.minMax(
      vm.Vector3.all(double.infinity),
      vm.Vector3.all(double.negativeInfinity),
    );
    // Renderable AABBs are mesh-local. Exported GLBs may have rotated and
    // scaled ancestors, so evaluate every corner in the instance's space.
    for (final entity in entities) {
      final local = renderables.getBoundingBox(entity);
      final world = transforms.getWorldTransform(entity);
      for (final x in [local.min.x, local.max.x]) {
        for (final y in [local.min.y, local.max.y]) {
          for (final z in [local.min.z, local.max.z]) {
            final corner = world.transform3(vm.Vector3(x, y, z));
            vm.Vector3.min(bounds.min, corner, bounds.min);
            vm.Vector3.max(bounds.max, corner, bounds.max);
          }
        }
      }
    }
    return bounds;
  }

  void stageFrame() {
    _dirty = true;
  }

  static double _renderScale(GraphicsQuality quality) => switch (quality) {
    GraphicsQuality.low => .65,
    GraphicsQuality.medium => .80,
    GraphicsQuality.high => 1.0,
  };

  void cover(bool covered) {
    if (_disposed || _covered == covered) return;
    _covered = covered;
    if (!covered) stageFrame();
    unawaited(
      viewer.setRendering(!covered).catchError((Object error) {
        debugPrint('Thermion presentation state: $error');
      }),
    );
  }

  Future<void> _applyFrame() async {
    if (_disposed || _covered || !surfaceEnabled.value || game._closed) return;
    if (ready && !firstFrame.isCompleted) firstFrame.complete();
    if (game._scene == null) return;
    final dirty = _dirty;
    _dirty = false;
    final eye = game._camera.eye;
    final focus = game._camera.focus;
    final quality = game._graphicsQuality;
    renderScale.value = _renderScale(quality);
    final highGraphics = quality == GraphicsQuality.high;
    final previous = presentedCamera;
    final terrainBefore = hasTerrain;
    final moved =
        previous == null ||
        (previous.eye - eye).length > 1e-6 ||
        (previous.focus - focus).length > 1e-6;
    try {
      final viewport = await viewer.view.getViewport();
      if (_disposed || game._closed) return;
      if (viewport.width <= 1 || viewport.height <= 1) {
        _dirty = _dirty || dirty;
        return;
      }
      final size = Size(viewport.width.toDouble(), viewport.height.toDouble());
      if (!dirty && !moved && size == _viewport) return;
      final resized = size != _viewport;
      if (resized) {
        _viewport = size;
        await _camera.setProjectionFromVerticalFieldOfView(
          2 * math.atan(1 / (2 * _DriveProjection.focalRatio)) * 180 / math.pi,
          _DriveProjection.near,
          _DriveProjection.far,
          size.aspectRatio,
        );
      }
      final cull = _DriveFrustum(
        _DriveProjection(size, eye, focus),
        game.position,
      );
      // These calls apply the camera and model roots synchronously before
      // handing off visibility and animation jobs to Filament.
      final cameraUpdate = moved
          ? _camera.lookAt(_filamentPoint(eye), focus: _filamentPoint(focus))
          : null;
      final frame = dirty || moved || resized
          ? (
              camera: moved ? (eye: eye, focus: focus) : previous,
              actors: game._actors.frames(eye, cull),
              traffic: _trafficFrame(game, cull),
              vehicle: game.vehicle,
              showVehicle:
                  !game.isDriving || game.cameraMode != DriveCamera.firstPerson,
              braking: game._braking,
            )
          : null;
      await Future.wait([
        ?cameraUpdate,
        if (_shadowQuality != highGraphics)
          viewer.view.setShadowsEnabled(highGraphics),
        if (frame != null) ...[
          _placeModels(frame, cull),
          if (game.city case final city?) _streamCity(city, cull),
          _actors.draw(viewer.app, frame.actors),
          if (_terrain case final terrain?) _streamTerrain(terrain, cull),
        ],
      ]);
      if (_disposed || game._closed) return;
      _shadowQuality = highGraphics;
      // Publish the submitted camera, actors and vehicles together for Canvas.
      if (frame != null) presentedFrame = frame;
      _visibleCityProps = _streamedCityProps;
      ready = true;
      final tiltChanged =
          previous == null ||
          ((focus - eye).unit.y - (previous.focus - previous.eye).unit.y)
                  .abs() >
              .005;
      if (!hasTerrain || !terrainBefore || resized || tiltChanged) {
        game._worldModels.changes.value++;
      }
      overlay.value++;
    } catch (error) {
      if (_disposed || game._closed) return;
      ready = false;
      presentedFrame = null;
      surfaceEnabled.value = false;
      if (!firstFrame.isCompleted) firstFrame.complete();
      if (!game._closed) game._worldModels.changes.value++;
      overlay.value++;
      debugPrint('Thermion frame unavailable: $error');
    }
  }

  Future<void> _streamTerrain(
    _NativeCityTerrain terrain,
    _DriveFrustum view,
  ) async {
    try {
      await terrain.stream(view);
    } catch (error) {
      _terrain = null;
      await terrain.clear();
      debugPrint('Thermion city terrain unavailable: $error');
    }
  }

  Future<void> _placeModels(_DriveSceneFrame frame, _DriveFrustum cull) async {
    final eye = frame.camera.eye;
    final transforms = viewer.app.transformManager;
    final visibility = <Future<void>>[];
    final propDistance = switch (game._graphicsQuality) {
      GraphicsQuality.low => 46.0,
      GraphicsQuality.medium => 64.0,
      GraphicsQuality.high => 86.0,
    };
    transforms.openLocalTransformTransaction();
    try {
      for (final MapEntry(key: prop, value: model) in _props.entries) {
        final (:point, :yaw, :dimensions, :spec) = prop;
        final visible =
            cull.object(point.ground, dimensions?.length ?? spec.meters) &&
            (point.ground - eye.ground).distanceSquared <
                propDistance * propDistance &&
            !(spec == _shovelModel && game._hamadaHelped) &&
            (dimensions != null ||
                !(game._scene?._occluded(
                      eye,
                      point + _Vec3(0, spec.meters * .5, 0),
                    ) ??
                    false));
        visibility.add(
          model.place(
            transforms,
            visible ? (point: point, yaw: yaw, roll: 0, steer: 0) : null,
            size: dimensions == null
                ? null
                : vm.Vector3(dimensions.x, dimensions.y, dimensions.z),
          ),
        );
      }
      final active = <_DriveTraffic, _DriveModelInstance>{};
      for (final MapEntry(key: style, value: pool) in _trafficPool.entries) {
        final cars = frame.traffic.keys
            .where((car) => car.style == style)
            .take(pool.length)
            .toList();
        final retained = {for (final car in cars) car: ?_trafficModels[car]};
        final used = retained.values.toSet();
        final spare = pool.where((model) => !used.contains(model)).iterator;
        for (final car in cars) {
          final model = retained[car] ?? (spare..moveNext()).current;
          final traffic = frame.traffic[car]!;
          active[car] = model;
          final pose = _vehiclePose(
            eye,
            traffic.point,
            traffic.yaw,
            currentY: traffic.surfaceY,
            roll: car.wheel,
            steer: _trafficSteering(car),
          );
          visibility.add(
            model.place(
              transforms,
              pose,
              headlights: car.style != 2,
              braking: traffic.braking,
            ),
          );
        }
        while (spare.moveNext()) {
          if (spare.current.visible) {
            visibility.add(spare.current.place(transforms, null));
          }
        }
      }
      _trafficModels
        ..clear()
        ..addAll(active);
      for (final MapEntry(key: point, value: model) in _parkedModels.entries) {
        final pose = _vehiclePose(eye, point, math.pi / 2);
        visibility.add(model.place(transforms, pose));
      }
      final car = frame.vehicle;
      final mounted = game.isDriving;
      final pose = car != null && frame.showVehicle
          ? _vehiclePose(
              eye,
              car.position,
              car.yaw,
              currentY: car.surfaceY,
              roll: mounted ? game.wheelSpin : 0,
              steer: mounted ? game.steer : 0,
            )
          : null;
      for (final MapEntry(key: kind, value: model) in _playerModels.entries) {
        visibility.add(
          model.place(
            transforms,
            car?.kind == kind ? pose : null,
            headlights: car?.headlights ?? false,
            braking: frame.braking,
          ),
        );
      }
      _updateLights();
    } finally {
      transforms.commitLocalTransformTransaction();
      await Future.wait(visibility);
    }
  }

  Future<void> _streamCity(CityBuilder city, _DriveFrustum cull) async {
    if (_cityStreamingView case final last? when cull.nearlyMatches(last)) {
      return;
    }
    final eye = cull.eye;
    double distanceSquared(CityPlacement prop) =>
        (prop.point - eye).distanceSquared;
    final candidates =
        city
            .nearbyProps(eye, _DriveProjection.far, visibleCell: cull.cell)
            .where((prop) {
              final reach = _CityDriveScenery._propDistance(prop.kind);
              return distanceSquared(prop) <= reach * reach &&
                  cull.object(prop.point, prop.radius);
            })
            .toList()
          ..sort((a, b) => distanceSquared(a).compareTo(distanceSquared(b)));

    final transforms = viewer.app.transformManager;
    final pending = <Future<void>>[];
    final active = <CityPlacement, _DriveModelInstance>{};
    void fillPool(
      List<_DriveModelInstance> pool,
      Iterable<CityPlacement> selection,
    ) {
      final props = selection.take(pool.length).toList();
      final retained = <CityPlacement, _DriveModelInstance>{
        for (final prop in props)
          if (_citySlots[prop] case final model? when pool.contains(model))
            prop: model,
      };
      active.addAll(retained);
      final used = retained.values.toSet();
      final spare = pool.where((model) => !used.contains(model)).iterator;
      for (final prop in props.where((prop) => !retained.containsKey(prop))) {
        spare.moveNext();
        final model = spare.current;
        final point = _at(prop.point, game.map.propElevation(prop));
        pending.add(
          model.place(transforms, (
            point: point,
            yaw: prop.yaw,
            roll: 0,
            steer: 0,
          ), size: vm.Vector3(prop.width, prop.height, prop.depth)),
        );
        active[prop] = model;
      }
      while (spare.moveNext()) {
        if (spare.current.visible) {
          pending.add(spare.current.place(transforms, null));
        }
      }
    }

    transforms.openLocalTransformTransaction();
    try {
      const near = _CityDriveScenery._detailDistance;
      for (final MapEntry(key: kind, value: pool) in _cityInstances.entries) {
        fillPool(
          pool,
          candidates.where(
            (prop) =>
                prop.kind == kind &&
                (_CityDriveScenery._landmark(kind) ||
                    distanceSquared(prop) <= near * near),
          ),
        );
      }
      fillPool(
        _buildingShells,
        candidates.where(
          (prop) =>
              _CityDriveScenery._hasShell(prop.kind) &&
              !active.containsKey(prop),
        ),
      );
    } finally {
      transforms.commitLocalTransformTransaction();
      await Future.wait(pending);
    }
    _citySlots
      ..clear()
      ..addAll(active);
    _streamedCityProps = active.keys.toSet();
    _cityStreamingView = cull;
  }

  double _trafficSteering(_DriveTraffic car) {
    final toward = car.path[car.target] - car.position;
    if (toward.distanceSquared < .02) return 0;
    return _angle(math.atan2(toward.dx, toward.dy) - car.yaw).clamp(-.42, .42);
  }

  _DriveModelPose? _vehiclePose(
    _Vec3 eye,
    Offset point,
    double yaw, {
    double roll = 0,
    double steer = 0,
    double? currentY,
  }) {
    if ((point - eye.ground).distanceSquared > 110 * 110) return null;
    final ground = game.city != null && currentY != null
        ? currentY
        : game.map.elevation(point, driving: true, currentY: currentY);
    if (game.city == null &&
        (game._scene?._occluded(eye, _at(point, ground + .82)) ?? false)) {
      return null;
    }
    return (point: _at(point, ground), yaw: yaw, roll: roll, steer: steer);
  }

  void _updateLights() {
    final manager = viewer.app.lightManager;
    if (game.vehicle case final car?
        when car.headlights && car.kind.motorized) {
      final direction = _forward(car.yaw);
      final ground = game.map.elevation(
        car.position,
        driving: true,
        currentY: car.surfaceY,
      );
      final lens = _VehicleLights.emitters(_driveVehicleModels[car.kind]!.style)
          .first;
      final origin = _worldPoint(_at(car.position, ground), car.yaw, lens);
      manager.setPosition(_headlight, origin.x, origin.y, -origin.z);
      manager.setDirection(_headlight, direction.x, -.13, -direction.z);
      manager.setIntensity(_headlight, 2600);
    } else {
      manager.setIntensity(_headlight, 0);
    }
    if (!game.isDriving && game.flashlightOn) {
      final direction = _forward(game.yaw);
      final ground = game.groundY;
      final origin = _at(game.position, ground + 1.18) + direction * .35;
      manager.setPosition(_flashlight, origin.x, origin.y, -origin.z);
      manager.setDirection(_flashlight, direction.x, -.14, -direction.z);
      manager.setIntensity(_flashlight, 1150);
    } else {
      manager.setIntensity(_flashlight, 0);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    if (!firstFrame.isCompleted) firstFrame.complete();
    try {
      if (_registered) await viewer.app.unregisterRequestFrameHook(_hook);
      await _frameInFlight;
      await viewer.setRendering(false);
      await th.ThermionFlutterPlugin.instance.destroyTextureForView(
        viewer.view,
      );
    } finally {
      try {
        await viewer.dispose();
      } finally {
        await th.ThermionFlutterPlugin.instance.onViewerDisposed(viewer.view);
        overlay.dispose();
        surfaceEnabled.dispose();
        renderScale.dispose();
      }
    }
  }
}
