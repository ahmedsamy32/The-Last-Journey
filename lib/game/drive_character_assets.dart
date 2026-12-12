part of 'drive_game.dart';

typedef _JsonObject = Map<String, dynamic>;
typedef _SkinnedVertex = ({
  Vector3 point,
  List<int> joints,
  List<double> weights,
});

class _GltfDocument {
  _GltfDocument(this.json, this.buffers);
  final _JsonObject json;
  final List<ByteData> buffers;

  static Future<_GltfDocument> load(String path) async {
    final asset = await rootBundle.load(path);
    const le = Endian.little;
    if (asset.lengthInBytes < 20 ||
        asset.getUint32(0, le) != 0x46546c67 ||
        asset.getUint32(4, le) != 2 ||
        asset.getUint32(8, le) != asset.lengthInBytes) {
      throw const FormatException('Expected a glTF 2.0 binary.');
    }
    _JsonObject? contents;
    ByteData? binary;
    for (var i = 12; i + 8 <= asset.lengthInBytes;) {
      final length = asset.getUint32(i, le);
      final kind = asset.getUint32(i + 4, le);
      final bytes = ByteData.sublistView(asset, i + 8, i + 8 + length);
      if (kind == 0x4e4f534a) {
        contents = jsonDecode(
          utf8.decode(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          ),
        ) as _JsonObject;
      }
      if (kind == 0x004e4942) binary = bytes;
      i += 8 + length;
    }
    if (contents == null || binary == null) {
      throw const FormatException('Missing packed GLB data.');
    }
    return _GltfDocument(contents, [binary]);
  }

  final _textures = <int, Future<_ActorTexture?>>{};

  Future<_ActorTexture?> texture(int textureIndex) =>
      _textures.putIfAbsent(textureIndex, () async {
        final source = objects('textures')[textureIndex]['source'] as int?;
        if (source == null) return null;
        final buffer = objects('images')[source]['bufferView'] as int?;
        if (buffer == null) return null;
        final view = objects('bufferViews')[buffer];
        final data = buffers[view['buffer'] as int];
        final origin = view['byteOffset'] as int? ?? 0;
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes + origin,
          view['byteLength'] as int,
        );
        final codec = await instantiateImageCodec(
          bytes,
          targetWidth: 192,
          allowUpscaling: false,
        );
        try {
          final image = (await codec.getNextFrame()).image;
          try {
            final rgba = await image.toByteData();
            return rgba == null
                ? null
                : _ActorTexture(image.width, image.height, rgba);
          } finally {
            image.dispose();
          }
        } finally {
          codec.dispose();
        }
      });

  List<_JsonObject> objects(String key) =>
      (json[key] as List? ?? const []).cast<_JsonObject>();

  List<List<double>> values(int index) {
    const little = Endian.little;
    final spec = objects('accessors')[index];
    final format = spec['componentType'] as int;
    final width = switch (format) {
      5120 || 5121 => 1,
      5122 || 5123 => 2,
      _ => 4,
    };
    final channels = switch (spec['type']) {
      'SCALAR' => 1,
      'VEC2' => 2,
      'VEC3' => 3,
      'VEC4' => 4,
      'MAT4' => 16,
      _ => throw const FormatException('Unsupported glTF accessor shape.'),
    };
    final count = spec['count'] as int;
    if (count < 1 || count > 60000 || spec.containsKey('sparse')) {
      throw const FormatException('Unsupported glTF accessor size or storage.');
    }
    final view = objects('bufferViews')[spec['bufferView'] as int];
    final size = view['byteLength'] as int;
    final origin = view['byteOffset'] as int? ?? 0;
    final first = spec['byteOffset'] as int? ?? 0;
    final stride = view['byteStride'] as int? ?? width * channels;
    if (first < 0 ||
        stride < width * channels ||
        first + stride * (count - 1) + width * channels > size) {
      throw const FormatException('Invalid glTF accessor span.');
    }
    final data = buffers[view['buffer'] as int];
    final normal = spec['normalized'] == true;
    double component(int offset) {
      return switch (format) {
        5120 =>
          normal
              ? math.max(-1, data.getInt8(offset) / 127)
              : data.getInt8(offset).toDouble(),
        5121 => data.getUint8(offset) / (normal ? 255 : 1),
        5122 =>
          normal
              ? math.max(-1, data.getInt16(offset, little) / 32767)
              : data.getInt16(offset, little).toDouble(),
        5123 => data.getUint16(offset, little) / (normal ? 65535 : 1),
        5125 => data.getUint32(offset, little).toDouble(),
        5126 => data.getFloat32(offset, little),
        _ => throw const FormatException('Unsupported glTF component type.'),
      };
    }

    return List.generate(
      count,
      (item) => List.generate(
        channels,
        (channel) =>
            component(origin + first + item * stride + channel * width),
        growable: false,
      ),
      growable: false,
    );
  }
}

class _ActorTexture {
  const _ActorTexture(this.width, this.height, this.pixels);
  final int width, height;
  final ByteData pixels;

  Color tint(double u, double v, Color factor) {
    final x = ((u % 1) * width).floor().clamp(0, width - 1);
    final y = ((v % 1) * height).floor().clamp(0, height - 1);
    final start = (y * width + x) * 4;
    return Color.from(
      alpha: factor.a * pixels.getUint8(start + 3) / 255,
      red: factor.r * pixels.getUint8(start) / 255,
      green: factor.g * pixels.getUint8(start + 1) / 255,
      blue: factor.b * pixels.getUint8(start + 2) / 255,
    );
  }
}

class _GltfJointPose {
  _GltfJointPose(_JsonObject node)
    : translation = _vector(node['translation'], 0),
      scale = _vector(node['scale'], 1),
      rotation = node['rotation'] == null
          ? Quaternion.identity()
          : _quaternion(_decimal(node['rotation'])),
      matrix = node['matrix'] == null
          ? null
          : Matrix4.fromList(_decimal(node['matrix']));
  final Vector3 translation, scale;
  final Quaternion rotation;
  final Matrix4? matrix;

  static List<double> _decimal(Object? raw) =>
      (raw as List).cast<num>().map((n) => n.toDouble()).toList();
  static Vector3 _vector(Object? raw, double fallback) {
    final values = raw == null ? [fallback, fallback, fallback] : _decimal(raw);
    return Vector3(values[0], values[1], values[2]);
  }

  static Quaternion _quaternion(List<double> v) =>
      Quaternion(v[0], v[1], v[2], v[3])..normalize();

  Matrix4 at(Map<String, List<double>> channels) {
    final t = channels['translation'];
    final q = channels['rotation'];
    final s = channels['scale'];
    return matrix ??
        Matrix4.compose(
          t == null ? translation : _vector(t, 0),
          q == null ? rotation : _quaternion(q),
          s == null ? scale : _vector(s, 1),
        );
  }
}

class _GltfChannel {
  const _GltfChannel(
    this.node,
    this.property,
    this.times,
    this.frames,
    this.step,
  );
  final int node;
  final String property;
  final List<double> times;
  final List<List<double>> frames;
  final bool step;

  List<double> sample(double time) {
    if (time <= times.first) return frames.first;
    if (time >= times.last) return frames.last;
    var start = 0, end = times.length - 1;
    while (end - start > 1) {
      final mid = (start + end) ~/ 2;
      if (time < times[mid]) {
        end = mid;
      } else {
        start = mid;
      }
    }
    final a = frames[start], b = frames[end];
    if (step) return a;
    final t = (time - times[start]) / (times[end] - times[start]);
    final opposite =
        property == 'rotation' &&
        a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3] < 0;
    return [
      for (var i = 0; i < a.length; i++)
        _ease(a[i], opposite ? -b[i] : b[i], t),
    ];
  }
}

class _GltfPrimitive {
  _GltfPrimitive(
    this.node,
    this.joints,
    this.inverseBind,
    this.vertices,
    this.indices,
    this.faceColors,
    this.doubleSided,
    this.lamp,
  );
  final int node;
  final List<int> joints, indices;
  final List<Matrix4> inverseBind;
  final List<_SkinnedVertex> vertices;
  final List<Color> faceColors;
  final bool doubleSided;
  final _VehicleLamp? lamp;

  List<_Vec3> points(List<Matrix4> transforms) {
    // Joint world matrices already include the skin's authored unit scale.
    // Inverse binds bring vertices into joint space before blending.
    final palettes = [
      for (var i = 0; i < joints.length; i++)
        Matrix4.copy(transforms[joints[i]])..multiply(inverseBind[i]),
    ];
    return [
      for (final vertex in vertices)
        _transform(vertex, transforms[node], palettes),
    ];
  }

  void build(_MeshBuilder target, List<_Vec3> points) {
    for (var i = 0; i < indices.length; i += 3) {
      target.face(
        [points[indices[i]], points[indices[i + 2]], points[indices[i + 1]]],
        faceColors[i ~/ 3],
        bothSides: doubleSided,
        glow: lamp != null,
      );
    }
  }

  static _Vec3 _transform(
    _SkinnedVertex v,
    Matrix4 rest,
    List<Matrix4> palette,
  ) {
    final p = Vector3.zero();
    var sum = 0.0;
    for (var i = 0; i < v.weights.length; i++) {
      final weight = v.weights[i];
      if (!weight.isFinite || weight <= 0) continue;
      p.addScaled(palette[v.joints[i]].transformed3(v.point), weight);
      sum += weight;
    }
    if (sum == 0) {
      rest.transform3(p..setFrom(v.point));
    } else {
      p.scale(1 / sum);
    }
    if (!p.x.isFinite || !p.y.isFinite || !p.z.isFinite) {
      throw const FormatException('Invalid skinned GLB vertex.');
    }
    return _Vec3(p.x, p.y, p.z);
  }
}

class _PackMesh {
  _PackMesh(
    this._nodes,
    this._parents,
    this._primitives,
    this._clips,
    this._grip,
  );

  final List<_GltfJointPose> _nodes;
  final List<int> _parents;
  final List<_GltfPrimitive> _primitives;
  final lampMeshes = <_VehicleLamp, _Model>{};
  final Map<String, List<_GltfChannel>> _clips;
  final _ParcelGrip? _grip;
  final _frames = <(String?, int, bool, int?), (_Model, _ParcelPose?)>{};
  late final _Vec3 _origin;
  late final _Vec3 _scale;
  late final double _baseYaw;
  late final double _radius;
  bool _usable = true;

  static Future<_PackMesh> load(
    String path, {
    required _DriveModelSpec spec,
    required Set<String> clipNames,
  }) async {
    final doc = await _GltfDocument.load(path);
    final nodes = doc.objects('nodes');
    final skins = doc.objects('skins');
    final meshes = doc.objects('meshes');
    final materials = doc.objects('materials');
    if (nodes.isEmpty || nodes.length > 256) {
      throw const FormatException('Expected at most 256 GLB nodes.');
    }
    final parents = List.filled(nodes.length, -1);
    final primitives = <_GltfPrimitive>[];
    var triangles = 0;
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      for (final child in (node['children'] as List? ?? const []).cast<int>()) {
        if (parents[child] != -1) {
          throw const FormatException('Duplicate glTF joint parent.');
        }
        parents[child] = i;
      }
      if (node['mesh'] case final int mesh) {
        for (final primitive in meshes[mesh]['primitives'] as List) {
          if ((primitive['mode'] ?? 4) != 4) continue;
          final attributes = primitive['attributes'] as _JsonObject;
          final positions = doc.values(attributes['POSITION'] as int);
          final accessor = primitive['indices'] as int?;
          final indices = accessor == null
              ? List.generate(positions.length, (index) => index)
              : [
                  for (final index in doc.values(accessor))
                    index.single.toInt(),
                ];
          triangles += indices.length ~/ 3;
          if (indices.length % 3 != 0 ||
              triangles > 20000 ||
              indices.any((value) => value < 0 || value >= positions.length)) {
            throw const FormatException(
              'Unsupported glTF triangle budget or indices.',
            );
          }
          final jointNodes = <int>[];
          final bind = <Matrix4>[];
          late final List<_SkinnedVertex> vertices;
          Vector3 point(List<double> p) => Vector3(p[0], p[1], p[2]);
          if (node['skin'] case final int skin
              when attributes.containsKey('JOINTS_0') &&
                  attributes.containsKey('WEIGHTS_0')) {
            jointNodes.addAll((skins[skin]['joints'] as List).cast<int>());
            final matrices = skins[skin]['inverseBindMatrices'] as int?;
            bind.addAll(
              matrices == null
                  ? List.generate(jointNodes.length, (_) => Matrix4.identity())
                  : doc.values(matrices).map(Matrix4.fromList),
            );
            final joints = doc.values(attributes['JOINTS_0'] as int);
            final weights = doc.values(attributes['WEIGHTS_0'] as int);
            vertices = [
              for (var j = 0; j < positions.length; j++)
                (
                  point: point(positions[j]),
                  joints: joints[j].map((v) => v.toInt()).toList(),
                  weights: weights[j],
                ),
            ];
          } else {
            vertices = [
              for (final p in positions)
                (point: point(p), joints: const [], weights: const []),
            ];
          }
          final material = primitive['material'] is int
              ? materials[primitive['material'] as int]
              : null;
          final base =
              (material?['pbrMetallicRoughness']?['baseColorFactor'] as List? ??
                      const [1, 1, 1, 1])
                  .cast<num>()
                  .map((v) => v.toDouble().clamp(0.0, 1.0))
                  .toList();
          final factor = Color.from(
            red: base[0],
            green: base[1],
            blue: base[2],
            alpha: base[3],
          );
          final textureIndex =
              material?['pbrMetallicRoughness']?['baseColorTexture']?['index']
                  as int?;
          final uvIndex = attributes['TEXCOORD_0'] as int?;
          final texture = textureIndex == null || uvIndex == null
              ? null
              : await doc.texture(textureIndex);
          final uvs = texture == null ? null : doc.values(uvIndex!);
          final colors = <Color>[];
          for (var first = 0; first < indices.length; first += 3) {
            if (texture == null || uvs == null) {
              colors.add(factor);
              continue;
            }
            final a = uvs[indices[first]];
            final b = uvs[indices[first + 1]];
            final c = uvs[indices[first + 2]];
            colors.add(
              texture.tint(
                (a[0] + b[0] + c[0]) / 3,
                (a[1] + b[1] + c[1]) / 3,
                factor,
              ),
            );
          }
          primitives.add(
            _GltfPrimitive(
              i,
              jointNodes,
              bind,
              vertices,
              indices,
              colors,
              material?['doubleSided'] == true,
              _VehicleLamp.forNode(node['name'] as String?),
            ),
          );
        }
      }
    }
    if (primitives.isEmpty) {
      throw const FormatException('Missing GLB mesh triangles.');
    }

    final clips = <String, List<_GltfChannel>>{};
    for (final animation in doc.objects('animations')) {
      final name = animation['name'] as String? ?? '';
      if (!clipNames.contains(name)) continue;
      final channels = <_GltfChannel>[];
      for (final channel in animation['channels'] as List) {
        final target = channel['target'] as _JsonObject;
        final property = target['path'] as String;
        final sampler =
            animation['samplers'][channel['sampler']] as _JsonObject;
        final mode = sampler['interpolation'] as String? ?? 'LINEAR';
        if (property == 'weights' || (mode != 'LINEAR' && mode != 'STEP')) {
          continue;
        }
        final times = doc
            .values(sampler['input'] as int)
            .map((entry) => entry.single)
            .toList();
        final frames = doc.values(sampler['output'] as int);
        if (times.length == frames.length &&
            times.last.isFinite &&
            times.last >= 0) {
          channels.add(
            _GltfChannel(
              target['node'] as int,
              property,
              times,
              frames,
              mode == 'STEP',
            ),
          );
        }
      }
      if (channels.isNotEmpty) clips[name] = channels;
    }
    final result = _PackMesh(
      nodes.map(_GltfJointPose.new).toList(),
      parents,
      primitives,
      clips,
      _ParcelGrip.fromNames({
        for (final (index, node) in nodes.indexed)
          if (node['name'] case final String name) name: index,
      }),
    );
    result._normalize(spec);
    return result;
  }

  _Model? pose(
    String? name,
    _ActorMotion motion,
    double time, {
    bool carrying = false,
    int? riderStyle,
    void Function(_ParcelPose)? onParcel,
  }) {
    if (!_usable) return null;
    try {
      final clip = _clips[name] ?? const [];
      final duration = clip.fold(
        0.0,
        (longest, channel) => math.max(longest, channel.times.last),
      );
      const samplesPerSecond = 15;
      final sample = (_actorSample(motion, time, duration) * samplesPerSecond)
          .floor();
      final key = (name, sample, carrying, riderStyle);
      if (_frames[key] case (final existing, final parcel)) {
        if (parcel != null) onParcel?.call(parcel);
        return existing;
      }
      if (_frames.length >= 40) _frames.remove(_frames.keys.first);
      final cos = math.cos(_baseYaw), sin = math.sin(_baseYaw);
      _ParcelPose? parcel;
      final points = _geometry(
        clip,
        sample / samplesPerSecond,
        riderStyle: riderStyle,
        onTorso: carrying
            ? (body) {
                final base = _ParcelGrip.boxBase(
                  body,
                  backpack: riderStyle == 2,
                );
                final forward = _ParcelGrip.forward(body);
                final direction = _toGameSpace(
                  _Vec3(forward.x, forward.y, forward.z),
                  cos,
                  sin,
                );
                parcel = (
                  point: _toGameSpace(
                    _Vec3(base.x, base.y, base.z) - _origin,
                    cos,
                    sin,
                  ),
                  yaw: math.atan2(direction.x, direction.z),
                  pitch: riderStyle == 2 ? _ParcelGrip.pitch(direction) : 0,
                );
              }
            : null,
      );
      final builder = _MeshBuilder();
      final lamps = <_VehicleLamp, _MeshBuilder>{};
      for (var i = 0; i < _primitives.length; i++) {
        final primitive = _primitives[i];
        final lamp = primitive.lamp;
        final target = lamp == null
            ? builder
            : lamps.putIfAbsent(lamp, _MeshBuilder.new);
        primitive.build(target, [
          for (final point in points[i])
            _toGameSpace(point - _origin, cos, sin),
        ]);
      }
      for (final entry in lamps.entries) {
        lampMeshes[entry.key] = entry.value.model(_modelOrigin, _radius);
      }
      final model = builder.model(_modelOrigin, _radius);
      _frames[key] = (model, parcel);
      if (parcel case final anchor?) onParcel?.call(anchor);
      return model;
    } catch (error) {
      _usable = false;
      debugPrint('Could not draw packed character: $error');
      return null;
    }
  }

  _Vec3 _toGameSpace(_Vec3 point, double cos, double sin) {
    final x = point.x * _scale.x,
        y = point.y * _scale.y,
        z = point.z * _scale.z;
    return _Vec3(x * cos + z * sin, y, x * sin - z * cos);
  }

  void _normalize(_DriveModelSpec spec) {
    final bounds = vm.Aabb3.minMax(
      vm.Vector3.all(double.infinity),
      vm.Vector3.all(double.negativeInfinity),
    );
    for (final primitive in _geometry(const [], 0)) {
      for (final p in primitive) {
        final value = vm.Vector3(p.x, p.y, p.z);
        vm.Vector3.min(bounds.min, value, bounds.min);
        vm.Vector3.max(bounds.max, value, bounds.max);
      }
    }
    final extent = bounds.max - bounds.min;
    final length = switch (spec.axis) {
      _ModelAxis.height => extent.y,
      _ModelAxis.width => extent.x,
      _ModelAxis.length => extent.z,
    };
    if (!length.isFinite || length <= 1e-6) {
      throw const FormatException('The GLB has no size to normalize.');
    }
    final scale = spec.meters / length;
    final (x, y, z) =
        spec.dimensions ??
        (extent.x * scale, extent.y * scale, extent.z * scale);
    _origin = _Vec3(
      (bounds.min.x + bounds.max.x) / 2,
      bounds.min.y,
      (bounds.min.z + bounds.max.z) / 2,
    );
    _scale = spec.dimensions == null
        ? _Vec3(scale, scale, scale)
        : _Vec3(x / extent.x, y / extent.y, z / extent.z);
    _baseYaw = spec.baseYaw;
    _radius = _Vec3(x / 2, y, z / 2).length + .15;
  }

  List<List<_Vec3>> _geometry(
    List<_GltfChannel> clip,
    double time, {
    int? riderStyle,
    void Function(vm.Matrix4)? onTorso,
  }) {
    final animated = <int, Map<String, List<double>>>{};
    for (final track in clip) {
      (animated[track.node] ??= {})[track.property] = track.sample(time);
    }
    final overrides = <int, Matrix4>{};
    Matrix4 local(int node) =>
        overrides[node] ?? _nodes[node].at(animated[node] ?? const {});
    final transforms = List<Matrix4?>.filled(_nodes.length, null);
    final seen = Uint8List(_nodes.length);
    Matrix4 transform(int node) {
      if (transforms[node] case final existing?) return existing;
      if (seen[node] != 0) {
        throw const FormatException('Cyclic glTF hierarchy.');
      }
      seen[node] = 1;
      final matrix = local(node);
      final parent = _parents[node];
      final global = parent < 0
          ? matrix
          : (Matrix4.copy(transform(parent))..multiply(matrix));
      seen[node] = 0;
      return transforms[node] = global;
    }

    final grip = _grip;
    if ((onTorso != null || riderStyle != null) && grip != null) {
      vm.Matrix4 authoredWorld(int bone) =>
          vm.Matrix4.fromList(transform(bone).storage);
      // The IK solver measures limbs and vehicle grip targets in metres.
      // Apply normalization only in that view of the skeleton. The skin
      // palette still uses authored joint matrices and inverse binds.
      final normalization = vm.Matrix4.diagonal3Values(
        _scale.x,
        _scale.y,
        _scale.z,
      )..translateByDouble(-_origin.x, -_origin.y, -_origin.z, 1);
      final c = math.cos(_baseYaw), s = math.sin(_baseYaw);
      grip.apply(
        riderStyle: riderStyle,
        riderPoint: riderStyle == null
            ? null
            : (p) => vm.Vector3(p.x * c + p.z * s, p.y, p.x * s - p.z * c),
        world: (bone) =>
            vm.Matrix4.copy(normalization)..multiply(authoredWorld(bone)),
        local: (bone) => vm.Matrix4.fromList(local(bone).storage),
        parent: (bone) => _parents[bone],
        write: (bone, matrix) {
          overrides[bone] = Matrix4.fromList(matrix.storage);
          transforms.fillRange(0, transforms.length, null);
        },
      );
      onTorso?.call(authoredWorld(grip.torso));
    }
    final global = List.generate(_nodes.length, transform);
    return [for (final mesh in _primitives) mesh.points(global)];
  }
}
