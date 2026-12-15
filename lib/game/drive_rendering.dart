part of 'drive_game.dart';

class _Vec3 {
  const _Vec3(this.x, this.y, this.z);
  static const up = _Vec3(0, 1, 0);
  final double x, y, z;

  _Vec3 operator +(_Vec3 other) => _Vec3(x + other.x, y + other.y, z + other.z);
  _Vec3 operator -(_Vec3 other) => _Vec3(x - other.x, y - other.y, z - other.z);
  _Vec3 operator *(double t) => _Vec3(x * t, y * t, z * t);
  double dot(_Vec3 other) => x * other.x + y * other.y + z * other.z;
  _Vec3 cross(_Vec3 other) => _Vec3(
    y * other.z - z * other.y,
    z * other.x - x * other.z,
    x * other.y - y * other.x,
  );
  double get length => math.sqrt(dot(this));
  _Vec3 get unit {
    final size = length;
    return size > .000001 ? this * (1 / size) : const _Vec3(0, 0, 1);
  }

  Offset get ground => Offset(x, z);
}

const _modelOrigin = _Vec3(0, 0, 0);

_Vec3 _at(Offset p, double y) => _Vec3(p.dx, y, p.dy);
_Vec3 _forward(double yaw) => _Vec3(math.sin(yaw), 0, math.cos(yaw));

_Vec3 _worldPoint(_Vec3 anchor, double yaw, _Vec3 local) {
  final forward = _forward(yaw);
  final right = _Vec3(forward.z, 0, -forward.x);
  return anchor + right * local.x + _Vec3.up * local.y + forward * local.z;
}

class _DriveCameraRig {
  _DriveCameraRig(this.game);
  final DrivingGame game;
  _Vec3? _eye, _focus;
  double _orbitYaw = 0, _pitch = 0, _lookYaw = 0, _footHeading = 0;
  double _targetOrbit = 0, _targetPitch = 0;

  _Vec3 get eye => _eye!;
  _Vec3 get focus => _focus!;
  double get lookYaw => _lookYaw;

  void orbit(Offset drag) {
    _targetOrbit = _angle(_targetOrbit - drag.dx * .007);
    _targetPitch = (_targetPitch + drag.dy * .005).clamp(-.43, .54).toDouble();
  }

  void clearPendingOrbit() {
    _targetOrbit = _orbitYaw;
    _targetPitch = _pitch;
  }

  void snap({bool resetLook = true}) {
    _eye = null;
    _focus = null;
    if (resetLook) {
      _footHeading = game.yaw;
      _orbitYaw = _targetOrbit = 0;
      _pitch = _targetPitch = 0;
    }
    update(0);
  }

  void update(double dt) {
    final turn = 1 - math.exp(-dt * 16);
    _orbitYaw = _angle(_orbitYaw + _angle(_targetOrbit - _orbitYaw) * turn);
    _pitch = _ease(_pitch, _targetPitch, turn);
    final y = game.groundY;
    final body = _at(game.position, y);
    final first = game.cameraMode == DriveCamera.firstPerson;
    final aimYaw = (game.isDriving ? game.yaw : _footHeading) + _orbitYaw;
    final aim = _forward(aimYaw);
    final bodyForward = _forward(game.yaw);
    final mounted = game.isDriving;
    late final _Vec3 desiredEye, desiredFocus;
    if (first) {
      desiredEye =
          body +
          bodyForward * (mounted ? .19 : .13) +
          _Vec3(0, mounted ? 1.43 : 1.67, 0);
      desiredFocus = desiredEye + aim * 8 + _Vec3(0, _pitch * 8, 0);
    } else {
      desiredFocus = body + _Vec3(0, mounted ? 1.31 : 1.04, 0) + aim * 1.55;
      final wanted =
          body -
          aim * (mounted ? 6.9 : 5.45) +
          _Vec3(0, (mounted ? 3.2 : 2.70) + _pitch * 4, 0);
      desiredEye = _avoidBuilding(body + const _Vec3(0, 1.29, 0), wanted);
    }
    final damping = first || dt <= 0 ? 1.0 : 1 - math.exp(-dt * 10);
    final previous = _eye ?? desiredEye;
    final previousTarget = _focus ?? desiredFocus;
    final eye = previous + (desiredEye - previous) * damping;
    _eye = first ? eye : _avoidBuilding(body + const _Vec3(0, 1.29, 0), eye);
    _focus = previousTarget + (desiredFocus - previousTarget) * damping;
    final view = focus - this.eye;
    _lookYaw = math.atan2(view.x, view.z);
  }

  _Vec3 _avoidBuilding(_Vec3 anchor, _Vec3 wanted) {
    final ray = wanted - anchor;
    var clear = anchor;
    final count = math.max(1, (ray.length / .26).ceil());
    for (var i = 1; i <= count; i++) {
      final point = anchor + ray * (i / count);
      if (game.map.cameraBlocked(point.ground, point.y) ||
          (!_inPlayableMargin(point.ground) && point.y < 2.1)) {
        break;
      }
      clear = point;
    }
    return clear;
  }

  bool _inPlayableMargin(Offset p) =>
      game.map.worldBounds.inflate(2).contains(p);
}

class _DriveProjection {
  _DriveProjection(Size size, this.eye, _Vec3 focus)
    : center = size.center(Offset.zero),
      focal = size.height * focalRatio,
      forward = (focus - eye).unit {
    right = _Vec3.up.cross(forward).unit;
    up = forward.cross(right).unit;
  }

  static const focalRatio = .88;
  static const near = .16;
  static const far = 105.0;
  final Offset center;
  final double focal;
  final _Vec3 eye, forward;
  late final _Vec3 right, up;

  _Vec3 view(_Vec3 point) {
    final relative = point - eye;
    return _Vec3(relative.dot(right), relative.dot(up), relative.dot(forward));
  }

  Offset screen(_Vec3 view) =>
      center + Offset(view.x, -view.y) * (focal / view.z);
}

class _DriveFrustum {
  _DriveFrustum(_DriveProjection projection, Offset player)
    : eye = projection.eye.ground,
      _player = player,
      _forward = projection.forward.ground / projection.forward.ground.distance,
      _halfAngle =
          .025 +
          math.atan(
            projection.center.dx /
                projection.focal /
                projection.forward.ground.distance,
          );

  static const rearMargin = 15.0;
  final Offset eye, _player, _forward;
  final double _halfAngle;
  late final double _sine = math.sin(_halfAngle);
  late final double _cosine = math.cos(_halfAngle);
  late final Offset _leftPlane = Offset(
    _forward.dx * _sine - _forward.dy * _cosine,
    _forward.dy * _sine + _forward.dx * _cosine,
  );
  late final Offset _rightPlane = Offset(
    _forward.dx * _sine + _forward.dy * _cosine,
    _forward.dy * _sine - _forward.dx * _cosine,
  );

  bool nearlyMatches(_DriveFrustum previous) =>
      (eye - previous.eye).distanceSquared < 1.0 &&
      (_player - previous._player).distanceSquared < 1.0 &&
      (_forward - previous._forward).distanceSquared < .0008 &&
      (_halfAngle - previous._halfAngle).abs() < .004;

  bool object(
    Offset center,
    double radius, [
    double far = _DriveProjection.far,
  ]) {
    final x = center.dx - eye.dx, z = center.dy - eye.dy;
    final reach = far + radius;
    if (x * x + z * z > reach * reach) return false;
    final rear = rearMargin + radius;
    if ((center - _player).distanceSquared <= rear * rear) return true;
    final depth = x * _forward.dx + z * _forward.dy;
    final side = x * _forward.dy - z * _forward.dx;
    return depth * _sine - side.abs() * _cosine >= -radius;
  }

  double distanceSquared(Rect area) {
    final dx = eye.dx - eye.dx.clamp(area.left, area.right);
    final dz = eye.dy - eye.dy.clamp(area.top, area.bottom);
    return dx * dx + dz * dz;
  }

  bool cell(Rect area) {
    const far = _DriveProjection.far;
    if (distanceSquared(area) > far * far) return false;
    final rearX = _player.dx - _player.dx.clamp(area.left, area.right);
    final rearZ = _player.dy - _player.dy.clamp(area.top, area.bottom);
    if (rearX * rearX + rearZ * rearZ <= rearMargin * rearMargin) return true;
    bool intersects(Offset plane) {
      final x = plane.dx < 0 ? area.left : area.right;
      final z = plane.dy < 0 ? area.top : area.bottom;
      return (x - eye.dx) * plane.dx + (z - eye.dy) * plane.dy >= 0;
    }

    return intersects(_leftPlane) && intersects(_rightPlane);
  }
}

class _Face {
  _Face(
    this.points,
    this.color, {
    this.glow = false,
    this.doubleSided = false,
    this.roadUv,
    _Surface? material,
  }) : center = points.reduce((a, b) => a + b) * (1 / points.length),
       normal = (points[1] - points[0]).cross(points[2] - points[0]).unit {
    surface = material == null
        ? null
        : _SurfaceMapping(material, points, normal);
  }

  final List<_Vec3> points;
  final Color color;
  final bool glow, doubleSided;
  final Offset Function(_Vec3)? roadUv;
  final _Vec3 center, normal;
  late final _SurfaceMapping? surface;
}

class _Model {
  const _Model(this.anchor, this.faces, {this.radius = 1});
  final _Vec3 anchor;
  final double radius;
  final List<_Face> faces;
}

class _MeshBuilder {
  final faces = <_Face>[];

  void face(
    List<_Vec3> points,
    Color color, {
    bool glow = false,
    bool bothSides = false,
    _Surface? material,
    Offset Function(_Vec3)? roadUv,
  }) {
    faces.add(
      _Face(
        points,
        color,
        glow: glow,
        doubleSided: bothSides,
        material: material,
        roadUv: roadUv,
      ),
    );
  }

  void box(
    _Vec3 center,
    double w,
    double h,
    double d,
    Color color, {
    bool glow = false,
    _Surface? material,
    int openZ = 0,
    bool openTop = false,
  }) {
    final left = center.x - w / 2, right = center.x + w / 2;
    final near = center.z - d / 2, far = center.z + d / 2;
    final low = center.y, top = low + h;
    final p = [
      _Vec3(left, low, near),
      _Vec3(right, low, near),
      _Vec3(right, top, near),
      _Vec3(left, top, near),
      _Vec3(left, low, far),
      _Vec3(right, low, far),
      _Vec3(right, top, far),
      _Vec3(left, top, far),
    ];
    const sides = [
      [1, 0, 3, 2],
      [4, 5, 6, 7],
      [0, 4, 7, 3],
      [5, 1, 2, 6],
      [3, 7, 6, 2],
      [0, 1, 5, 4],
    ];
    for (final (index, side) in sides.indexed) {
      if (openTop && index == 4 || openZ != 0 && index == (openZ < 0 ? 0 : 1)) {
        continue;
      }
      face([for (final i in side) p[i]], color, glow: glow, material: material);
    }
  }

  void ground(Rect r, double y, Color color) => face(
    [
      _Vec3(r.left, y, r.top),
      _Vec3(r.left, y, r.bottom),
      _Vec3(r.right, y, r.bottom),
      _Vec3(r.right, y, r.top),
    ],
    color,
    bothSides: true,
  );

  void cylinder(
    _Vec3 center,
    double radius,
    double height,
    Color color, {
    int sides = 10,
    bool across = false,
    double? topRadius,
    bool glow = false,
  }) {
    _Vec3 ring(double angle, double level, double r) {
      final a = math.cos(angle) * r;
      final b = math.sin(angle) * r;
      return center + (across ? _Vec3(level, a, b) : _Vec3(a, level, b));
    }

    final bottom = [
      for (var i = 0; i < sides; i++) ring(i * math.pi * 2 / sides, 0, radius),
    ];
    final top = [
      for (var i = 0; i < sides; i++)
        ring(i * math.pi * 2 / sides, height, topRadius ?? radius),
    ];
    for (var i = 0; i < sides; i++) {
      final n = (i + 1) % sides;
      _outward(
        [bottom[i], bottom[n], top[n], top[i]],
        center + (across ? _Vec3(height / 2, 0, 0) : _Vec3(0, height / 2, 0)),
        color,
        glow: glow,
      );
    }
    final middle =
        center + (across ? _Vec3(height / 2, 0, 0) : _Vec3(0, height / 2, 0));
    _outward(bottom, middle, color, glow: glow);
    _outward(top, middle, color, glow: glow);
  }

  void _outward(
    List<_Vec3> points,
    _Vec3 middle,
    Color color, {
    bool glow = false,
  }) {
    final normal = (points[1] - points[0]).cross(points[2] - points[0]);
    final centroid = points.reduce((a, b) => a + b) * (1 / points.length);
    face(
      normal.dot(centroid - middle) < 0 ? points.reversed.toList() : points,
      color,
      glow: glow,
    );
  }

  void dome(
    _Vec3 center,
    double radius,
    double height,
    Color color, {
    int slices = 14,
    int rings = 5,
    double ribs = 0,
  }) {
    _Vec3 point(int slice, int ring) {
      final angle = slice * math.pi * 2 / slices;
      final elevation = ring * (math.pi / 2) / (rings - 1);
      final contour = radius * (slice.isOdd ? 1 - ribs : 1);
      return center +
          _Vec3(
            math.cos(angle) * math.cos(elevation) * contour,
            math.sin(elevation) * height,
            math.sin(angle) * math.cos(elevation) * contour,
          );
    }

    for (var ring = 0; ring < rings - 1; ring++) {
      for (var i = 0; i < slices; i++) {
        _outward(
          [
            point(i, ring),
            point(i + 1, ring),
            if (ring + 1 < rings - 1) point(i + 1, ring + 1),
            point(i, ring + 1),
          ],
          center,
          color,
        );
      }
    }
  }

  void loft(
    _Vec3 origin,
    List<(double, double, double, double)> sections,
    Color color, {
    int sides = 10,
    bool forward = false,
    double curvature = 1,
    bool glow = false,
  }) {
    final circle = [
      for (var i = 0; i < sides; i++)
        (math.cos(i * math.pi * 2 / sides), math.sin(i * math.pi * 2 / sides)),
    ];
    double curve(double value) =>
        value.sign * math.pow(value.abs(), curvature).toDouble();
    final rings = [
      for (final (level, width, depth, shift) in sections)
        [
          for (final (x, y) in circle)
            origin +
                (forward
                    ? _Vec3(curve(x) * width, shift + curve(y) * depth, level)
                    : _Vec3(curve(x) * width, level, shift + curve(y) * depth)),
        ],
    ];
    for (var row = 1; row < rings.length; row++) {
      final (a, _, _, aShift) = sections[row - 1];
      final (b, _, _, bShift) = sections[row];
      final middle =
          origin +
          (forward
              ? _Vec3(0, (aShift + bShift) / 2, (a + b) / 2)
              : _Vec3(0, (a + b) / 2, (aShift + bShift) / 2));
      for (var i = 0; i < sides; i++) {
        final n = (i + 1) % sides;
        final start = rings[row - 1], end = rings[row];
        _outward(
          [start[i], start[n], end[n], end[i]],
          middle,
          color,
          glow: glow,
        );
      }
    }
    final middle = (rings.first.first + rings.last[sides ~/ 2]) * .5;
    _outward(rings.first, middle, color, glow: glow);
    _outward(rings.last, middle, color, glow: glow);
  }

  void ellipsoid(
    _Vec3 center,
    double x,
    double y,
    double z,
    Color color, {
    int sides = 8,
    bool glow = false,
  }) => loft(
    center,
    [
      (-y, x * .06, z * .06, 0),
      (-y * .69, x * .72, z * .72, 0),
      (0, x, z, 0),
      (y * .69, x * .72, z * .72, 0),
      (y, x * .06, z * .06, 0),
    ],
    color,
    sides: sides,
    glow: glow,
  );

  void tube(
    _Vec3 a,
    _Vec3 b,
    double start,
    Color color, {
    double? end,
    int sides = 6,
    bool caps = true,
  }) {
    final direction = (b - a).unit;
    final reference = direction.y.abs() > .9 ? const _Vec3(0, 0, 1) : _Vec3.up;
    final right = direction.cross(reference).unit;
    final up = direction.cross(right);
    final radial = [
      for (var i = 0; i < sides; i++)
        right * math.cos(i * math.pi * 2 / sides) +
            up * math.sin(i * math.pi * 2 / sides),
    ];
    final low = [for (final point in radial) a + point * start];
    final high = [for (final point in radial) b + point * (end ?? start)];
    final center = (a + b) * .5;
    for (var i = 0; i < sides; i++) {
      final n = (i + 1) % sides;
      _outward([low[i], low[n], high[n], high[i]], center, color);
    }
    if (caps) {
      _outward(low, center, color);
      _outward(high, center, color);
    }
  }

  void beam(_Vec3 a, _Vec3 b, double width, Color color) {
    final axis = b - a;
    final across = axis.unit.cross(_Vec3.up);
    final side =
        (across.length < .01 ? const _Vec3(1, 0, 0) : across.unit) *
        (width / 2);
    final alt = axis.unit.cross(side).unit * (width / 2);
    final start = [
      a + side + alt,
      a - side + alt,
      a - side - alt,
      a + side - alt,
    ];
    final end = [for (final point in start) point + axis];
    final center = (a + b) * .5;
    for (var i = 0; i < 4; i++) {
      final n = (i + 1) % 4;
      _outward([start[i], start[n], end[n], end[i]], center, color);
    }
    _outward(start, center, color);
    _outward(end, center, color);
  }

  _Model model(_Vec3 anchor, double radius) =>
      _Model(anchor, faces, radius: radius);
}

typedef _LightCone = ({_Vec3 from, _Vec3 along, double range, double strength});

typedef _GroundVertex = ({_Vec3 point, Color color});

class _DriveRenderer {
  static const _batchCapacity = 24000;
  final _paint = Paint();
  late final _positions = Float32List(_batchCapacity * 2);
  late final _textureCoordinates = Float32List(_batchCapacity * 2);
  late final _colors = Int32List(_batchCapacity);
  late final _indices = Uint16List(_batchCapacity * 3);
  Float32List _groundPositions = Float32List(2048);
  Int32List _groundColors = Int32List(1024);
  int _groundCount = 0;
  final _path = Path();
  Float32List _projected = Float32List(4096);
  Float32List _projectedUv = Float32List(4096);
  int _projectedLength = 0;
  Float64List _clipA = Float64List(96), _clipB = Float64List(96);
  Canvas? _flatCanvas;
  Shader? _batchShader;
  int _vertexCount = 0, _indexCount = 0;
  final _faces =
      <
        ({
          double distance,
          int start,
          int count,
          bool textured,
          Color color,
          Shader? shader,
        })
      >[];
  _SurfaceAtlas? atlas;
  _RoadTexture? roadTexture;
  ImageShader? streetShader;
  late _DriveProjection camera;
  _DriveFrustum? frustum;
  late Size size;
  List<_LightCone> lights = const [];

  void begin(
    _DriveProjection projection,
    Size size,
    List<_LightCone> lights, {
    Offset? player,
  }) {
    camera = projection;
    frustum = player == null ? null : _DriveFrustum(projection, player);
    this.size = size;
    this.lights = lights;
    _faces.clear();
    _projectedLength = _groundCount = 0;
  }

  bool visible(_Vec3 anchor, double radius) =>
      (frustum?.object(anchor.ground, radius) ?? true) &&
      _visibleInView(camera.view(anchor), radius);

  bool _visibleInView(_Vec3 pos, double radius) =>
      pos.z + radius > _DriveProjection.near &&
      pos.z - radius < _DriveProjection.far &&
      pos.x.abs() <
          (pos.z + radius) * size.width / (camera.focal * 2) + radius &&
      pos.y.abs() <
          (pos.z + radius) * size.height / (camera.focal * 2) + radius;

  void add(
    _Model model, {
    double yaw = 0,
    double roll = 0,
    _Vec3? position,
    _Vec3? dimensions,
  }) {
    final anchor = position ?? model.anchor;
    final stretch = dimensions == null
        ? 1.0
        : math.max(dimensions.x, math.max(dimensions.y, dimensions.z));
    if (frustum?.object(anchor.ground, model.radius * stretch) == false) return;
    final viewAnchor = camera.view(anchor);
    if (!_visibleInView(viewAnchor, model.radius * stretch)) return;
    final cos = math.cos(yaw), sin = math.sin(yaw);
    final rollCos = math.cos(roll), rollSin = math.sin(roll);
    _Vec3 rotate(_Vec3 p) {
      if (yaw == 0 && roll == 0) return p;
      final y = p.y * rollCos - p.z * rollSin;
      final z = p.y * rollSin + p.z * rollCos;
      return _Vec3(p.x * cos + z * sin, y, z * cos - p.x * sin);
    }

    final scale = dimensions ?? const _Vec3(1, 1, 1);
    // Project the model's axes once so every vertex can go straight to view space.
    final axisX = rotate(_Vec3(scale.x, 0, 0));
    final axisY = rotate(_Vec3(0, scale.y, 0));
    final axisZ = rotate(_Vec3(0, 0, scale.z));
    _Vec3 modelAxis(_Vec3 viewAxis) =>
        _Vec3(axisX.dot(viewAxis), axisY.dot(viewAxis), axisZ.dot(viewAxis));
    final right = modelAxis(camera.right);
    final up = modelAxis(camera.up);
    final forward = modelAxis(camera.forward);

    for (final face in model.faces) {
      final local = face.center;
      final center = _Vec3(
        anchor.x + axisX.x * local.x + axisY.x * local.y + axisZ.x * local.z,
        anchor.y + axisX.y * local.x + axisY.y * local.y + axisZ.y * local.z,
        anchor.z + axisX.z * local.x + axisY.z * local.y + axisZ.z * local.z,
      );
      final n = face.normal;
      final normal = rotate(
        dimensions == null
            ? n
            : _Vec3(n.x / scale.x, n.y / scale.y, n.z / scale.z).unit,
      );
      if (!face.doubleSided && normal.dot(camera.eye - center) <= 0) continue;
      final capacity = (face.points.length * 3 + 2) * 3;
      if (capacity > _clipA.length) {
        _clipA = Float64List(capacity);
        _clipB = Float64List(capacity);
      }
      var input = 0;
      for (final point in face.points) {
        _clipA[input++] = viewAnchor.x + point.dot(right);
        _clipA[input++] = viewAnchor.y + point.dot(up);
        _clipA[input++] = viewAnchor.z + point.dot(forward);
      }
      final near = _clipPolygon(
        _clipA,
        input,
        _clipB,
        _DriveProjection.near,
        true,
      );
      if (near < 9) continue;
      final length = _clipPolygon(
        _clipB,
        near,
        _clipA,
        _DriveProjection.far,
        false,
      );
      if (length < 9) continue;
      final count = length ~/ 3;
      final depth = viewAnchor.z + local.dot(forward);
      final start = _flatCanvas == null ? _projectedLength : 0;
      final end = start + count * 2;
      if (end > _projected.length) {
        final capacity = math.max(end, _projected.length * 2);
        _projected = Float32List(capacity)..setAll(0, _projected);
        _projectedUv = Float32List(capacity)..setAll(0, _projectedUv);
      }
      var minX = double.infinity, maxX = double.negativeInfinity;
      var minY = double.infinity, maxY = double.negativeInfinity;
      var index = start;
      for (var i = 0; i < length; i += 3) {
        final zoom = camera.focal / _clipA[i + 2];
        final x = camera.center.dx + _clipA[i] * zoom;
        final y = camera.center.dy - _clipA[i + 1] * zoom;
        _projected[index++] = x;
        _projected[index++] = y;
        minX = math.min(minX, x);
        maxX = math.max(maxX, x);
        minY = math.min(minY, y);
        maxY = math.max(maxY, y);
      }
      if (maxX < 0 || minX > size.width || maxY < 0 || minY > size.height) {
        continue;
      }
      final material = face.surface;
      final asphalt = material?.kind == _Surface.asphalt && roadTexture != null;
      final textured = material != null && (asphalt || atlas != null);
      final projectedRoad =
          asphalt &&
          streetShader != null &&
          _flatCanvas != null &&
          face.roadUv == null;
      if (projectedRoad) {
        _projectedUv.setRange(start, end, _projected, start);
      } else if (textured) {
        index = start;
        for (var i = 0; i < length; i += 3) {
          final world =
              camera.eye +
              camera.right * _clipA[i] +
              camera.up * _clipA[i + 1] +
              camera.forward * _clipA[i + 2];
          final uv =
              face.roadUv?.call(world - anchor) ??
              (asphalt ? _RoadTexture.uv(world) : material.uv(world - anchor));
          _projectedUv[index++] = uv.dx;
          _projectedUv[index++] = uv.dy;
        }
      }
      final color = _shade(face, center, normal, depth);
      final shader = projectedRoad
          ? streetShader
          : face.roadUv != null
          ? roadTexture?.deck?.shader
          : asphalt
          ? roadTexture?.shader
          : atlas?.shader;
      if (_flatCanvas case final canvas?) {
        _appendFace(canvas, start, count, textured, color, shader);
        continue;
      }
      _projectedLength = end;
      _faces.add((
        distance: depth,
        start: start,
        count: count,
        textured: textured,
        color: color,
        shader: shader,
      ));
    }
  }

  bool cityLighting = false;

  Color _shade(_Face face, _Vec3 center, _Vec3 normal, double depth) {
    if (face.glow) return face.color;
    final darkAlley =
        !cityLighting &&
        center.x > DriveMap.closure.left &&
        center.x < DriveMap.closure.right &&
        center.z < -14;
    final sun = math.max(0, normal.dot(const _Vec3(-.42, .71, -.39)));
    final ambient = cityLighting
        ? .76 + sun * .23
        : (darkAlley ? .36 : .65) + sun * .32;
    final angle = face.surface == null && depth < 24
        ? normal.dot((camera.eye - center).unit).abs().clamp(0.0, 1.0)
        : 1.0;
    final rim = (1 - angle) * (1 - angle) * sun * .086;
    var strength = 0.0;
    // Project soft, interpolated lights onto the road in the ground pass.
    final direct = face.surface?.plane == _SurfacePlane.ground
        ? const <_LightCone>[]
        : lights;
    for (final light in direct) {
      final delta = center - light.from;
      final distanceSquared = delta.dot(delta);
      if (distanceSquared > light.range * light.range) continue;
      final range = math.sqrt(distanceSquared);
      final direction = range > .000001
          ? delta * (1 / range)
          : const _Vec3(0, 0, 1);
      final facing = direction.dot(light.along);
      if (facing < .77) continue;
      strength +=
          (1 - range / light.range) *
          ((facing - .77) / .23) *
          (.58 + math.max(0, -normal.dot(direction)) * .42) *
          light.strength;
    }
    final corrected = Color.from(
      alpha: face.color.a,
      red: (face.color.r * ambient + strength * .52 + rim).clamp(0.0, 1.0),
      green: (face.color.g * ambient + strength * .37 + rim * .74).clamp(
        0.0,
        1.0,
      ),
      blue: (face.color.b * ambient + strength * .14 + rim * .48).clamp(
        0.0,
        1.0,
      ),
    );
    if (depth <= 32) return corrected;
    final haze = ((depth - 32) / 115).clamp(0.0, .63);
    return Color.lerp(
      corrected,
      const Color(0xff6a6178).withValues(alpha: face.color.a),
      haze,
    )!;
  }

  static int _clipPolygon(
    Float64List source,
    int end,
    Float64List target,
    double plane,
    bool keepFar,
  ) {
    var write = 0;
    var previous = end - 3;
    for (var i = 0; i < end; i += 3) {
      final a = source[previous + 2], b = source[i + 2];
      final before = keepFar ? a >= plane : a <= plane;
      final after = keepFar ? b >= plane : b <= plane;
      if (before != after) {
        final t = (plane - a) / (b - a);
        target[write++] = source[previous] + (source[i] - source[previous]) * t;
        target[write++] =
            source[previous + 1] + (source[i + 1] - source[previous + 1]) * t;
        target[write++] = plane;
      }
      if (after) {
        target[write++] = source[i];
        target[write++] = source[i + 1];
        target[write++] = b;
      }
      previous = i;
    }
    return write;
  }

  void groundEffect(List<_GroundVertex> vertices) {
    const clip = _DriveProjection.near;
    final inView = [
      for (final v in vertices) (point: camera.view(v.point), color: v.color),
    ];
    final polygon = <_GroundVertex>[];
    var prior = inView.last;
    for (final next in inView) {
      final a = prior.point.z >= clip, b = next.point.z >= clip;
      if (a != b) {
        final t = (clip - prior.point.z) / (next.point.z - prior.point.z);
        polygon.add((
          point: prior.point + (next.point - prior.point) * t,
          color: Color.lerp(prior.color, next.color, t)!,
        ));
      }
      if (b) polygon.add(next);
      prior = next;
    }
    if (polygon.length < 3) return;
    final needed = _groundCount + (polygon.length - 2) * 3;
    if (needed > _groundColors.length) {
      final capacity = math.max(needed, _groundColors.length * 2);
      _groundPositions = Float32List(capacity * 2)..setAll(0, _groundPositions);
      _groundColors = Int32List(capacity)..setAll(0, _groundColors);
    }
    void addVertex(_GroundVertex vertex) {
      final at = camera.screen(vertex.point);
      final coordinate = _groundCount * 2;
      _groundPositions[coordinate] = at.dx;
      _groundPositions[coordinate + 1] = at.dy;
      _groundColors[_groundCount++] = vertex.color.toARGB32();
    }

    for (var i = 1; i < polygon.length - 1; i++) {
      addVertex(polygon.first);
      addVertex(polygon[i]);
      addVertex(polygon[i + 1]);
    }
  }

  void drawGroundEffects(Canvas canvas) {
    if (_groundCount == 0) return;
    final mesh = Vertices.raw(
      VertexMode.triangles,
      Float32List.sublistView(_groundPositions, 0, _groundCount * 2),
      colors: Int32List.sublistView(_groundColors, 0, _groundCount),
    );
    canvas.drawVertices(
      mesh,
      BlendMode.dst,
      _paint..color = const Color(0xffffffff),
    );
    mesh.dispose();
    _groundCount = 0;
  }

  void draw(Canvas canvas, {bool sortByDepth = true}) {
    if (sortByDepth) {
      _faces.sort((a, b) => b.distance.compareTo(a.distance));
    }
    for (final face in _faces) {
      _appendFace(
        canvas,
        face.start,
        face.count,
        face.textured,
        face.color,
        face.shader,
      );
    }
    _flushBatch(canvas);
    _faces.clear();
    _projectedLength = 0;
  }

  void beginFlat(Canvas canvas) {
    _flatCanvas = canvas;
  }

  void endFlat() {
    _flushBatch(_flatCanvas!);
    _flatCanvas = null;
  }

  void _flushBatch(Canvas canvas) {
    if (_indexCount == 0) return;
    final shader = _batchShader;
    final coordinates = _vertexCount * 2;
    final mesh = Vertices.raw(
      VertexMode.triangles,
      Float32List.sublistView(_positions, 0, coordinates),
      colors: Int32List.sublistView(_colors, 0, _vertexCount),
      textureCoordinates: shader == null
          ? null
          : Float32List.sublistView(_textureCoordinates, 0, coordinates),
      indices: Uint16List.sublistView(_indices, 0, _indexCount),
    );
    canvas.drawVertices(
      mesh,
      shader == null ? BlendMode.dst : BlendMode.modulate,
      _paint
        ..color = const Color(0xffffffff)
        ..shader = shader,
    );
    _paint.shader = null;
    mesh.dispose();
    _vertexCount = _indexCount = 0;
  }

  void _appendFace(
    Canvas canvas,
    int start,
    int count,
    bool textured,
    Color color,
    Shader? shader,
  ) {
    if (color.a < 1) {
      _flushBatch(canvas);
      _path.reset();
      _path.moveTo(_projected[start], _projected[start + 1]);
      final end = start + count * 2;
      for (var i = start + 2; i < end; i += 2) {
        _path.lineTo(_projected[i], _projected[i + 1]);
      }
      _path.close();
      canvas.drawPath(_path, _paint..color = color);
      return;
    }
    if (shader != _batchShader) {
      _flushBatch(canvas);
      _batchShader = shader;
    }
    if (_vertexCount + count > _batchCapacity) _flushBatch(canvas);
    final first = _vertexCount;
    final argb = color.toARGB32();
    final end = start + count * 2;
    for (var index = start; index < end; index += 2) {
      final coordinate = _vertexCount * 2;
      _positions[coordinate] = _projected[index];
      _positions[coordinate + 1] = _projected[index + 1];
      _colors[_vertexCount++] = argb;
      if (shader != null) {
        _textureCoordinates[coordinate] = textured
            ? _projectedUv[index]
            : _SurfaceAtlas.plain.dx;
        _textureCoordinates[coordinate + 1] = textured
            ? _projectedUv[index + 1]
            : _SurfaceAtlas.plain.dy;
      }
    }
    for (var index = first + 1; index < _vertexCount - 1; index++) {
      _indices[_indexCount++] = first;
      _indices[_indexCount++] = index;
      _indices[_indexCount++] = index + 1;
    }
  }
}
