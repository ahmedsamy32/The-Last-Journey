part of 'drive_game.dart';

typedef _NativeTerrainKey = (Object, _CityTerrainBand);

class _NativeCityTerrain {
  _NativeCityTerrain(this.viewer, this.scenery);

  final th.ThermionViewer viewer;
  final _CityDriveScenery scenery;
  final _assets = <_NativeTerrainKey, th.ThermionAsset?>{};
  Set<_NativeTerrainKey> _visible = const {};
  late final Future<th.MaterialInstance> _material = _createMaterial();
  _DriveFrustum? _lastView;
  bool ready = false;

  Future<th.MaterialInstance> _createMaterial() async {
    final material = await viewer.app.createUbershaderMaterial(
      unlit: true,
      hasVertexColors: true,
      doubleSided: true,
    );
    await material.setBaseColorFactor(1, 1, 1, 1);
    return material.materialInstance;
  }

  Future<void> stream(_DriveFrustum view) async {
    if (_lastView case final previous? when view.nearlyMatches(previous)) {
      return;
    }
    final wanted = <_NativeTerrainKey>{};
    for (final tile in scenery.city.nearbyRenderTiles(
      view.eye,
      _DriveProjection.far,
      visibleCell: view.cell,
    )) {
      if (!view.cell(tile.bounds)) continue;
      wanted.add((scenery.city.renderChunk(tile), _CityTerrainBand.horizon));
      final distance = view.distanceSquared(tile.bounds);
      for (final band in _CityTerrainBand.values) {
        if (band != _CityTerrainBand.horizon &&
            distance <= band.reach * band.reach) {
          wanted.add((tile, band));
        }
      }
    }
    final material = await _material;
    // Upload each baked tile once while retained, and leave the previous frame
    // intact until its replacement tiles are ready to publish together.
    for (final key in wanted) {
      if (_assets.containsKey(key)) continue;
      final geometry = _geometry(switch (key.$1) {
        final List<CityRenderTile> chunk => [
          for (final tile in chunk) ...scenery.nativeTerrain(tile, key.$2),
        ],
        final CityRenderTile tile => scenery.nativeTerrain(tile, key.$2),
        _ => throw StateError('Unknown terrain tile'),
      });
      if (geometry == null) {
        _assets[key] = null;
        continue;
      }
      final asset = await viewer.createGeometry(
        geometry,
        materialInstances: [material],
      );
      await viewer.app.renderableManager.setLayerMask(asset.entity, 0xff, 0);
      await asset.setCastShadows(false);
      await asset.setReceiveShadows(false);
      _assets[key] = asset;
    }
    final renderables = viewer.app.renderableManager;
    await Future.wait([
      for (final key in _visible.difference(wanted))
        if (_assets[key] case final asset?)
          renderables.setLayerMask(asset.entity, 0xff, 0),
      for (final key in wanted.difference(_visible))
        if (_assets[key] case final asset?)
          renderables.setLayerMask(asset.entity, 0xff, 1),
    ]);
    _visible = wanted;
    _lastView = view;
    ready = true;
    if (_assets.length > 240) {
      final discard = _assets.keys
          .where((key) => !wanted.contains(key))
          .take(_assets.length - 200)
          .toList();
      for (final key in discard) {
        if (_assets.remove(key) case final asset?) {
          await viewer.destroyAsset(asset);
        }
      }
    }
  }

  Future<void> clear() async {
    ready = false;
    for (final asset in _assets.values.nonNulls) {
      await viewer.destroyAsset(asset);
    }
    _visible = const {};
    _assets.clear();
  }

  static th.Geometry? _geometry(List<_Model> models) {
    var vertexCount = 0, indexCount = 0;
    for (final model in models) {
      for (final face in model.faces) {
        vertexCount += face.points.length;
        indexCount += (face.points.length - 2) * 3;
      }
    }
    if (indexCount == 0) return null;
    final positions = Float32List(vertexCount * 3);
    final colors = Float32List(vertexCount * 4);
    final indices = Uint32List(indexCount);
    var vertex = 0, index = 0;
    const sun = _Vec3(-.42, .71, -.39);
    double linear(double value) => value < .04045
        ? value / 12.92
        : math.pow((value + .055) / 1.055, 2.4).toDouble();
    for (final model in models) {
      for (final face in model.faces) {
        final base = vertex;
        final shade = .76 + math.max(0, face.normal.dot(sun)) * .23;
        final road = face.surface?.kind == _Surface.asphalt;
        final color = face.color;
        final red = linear(color.r * shade * (road ? .34 : 1));
        final green = linear(color.g * shade * (road ? .34 : 1));
        final blue = linear(color.b * shade * (road ? .38 : 1));
        for (final p in face.points) {
          final xyz = vertex * 3, rgba = vertex * 4;
          positions[xyz] = p.x + model.anchor.x;
          positions[xyz + 1] = p.y + model.anchor.y;
          positions[xyz + 2] = -(p.z + model.anchor.z);
          colors[rgba] = red;
          colors[rgba + 1] = green;
          colors[rgba + 2] = blue;
          colors[rgba + 3] = 1;
          vertex++;
        }
        for (var i = base + 1; i + 1 < vertex; i++) {
          indices[index++] = base;
          indices[index++] = i + 1;
          indices[index++] = i;
        }
      }
    }
    return th.Geometry(positions, indices, colors: colors);
  }
}
