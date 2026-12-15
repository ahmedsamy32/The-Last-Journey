part of 'drive_game.dart';

enum _Surface { asphalt, pavers, plaster, brick, shutter, wood, water }

final _surfaceShaderMatrix = Float64List.fromList(Matrix4.identity().storage);

class _RoadTexture {
  _RoadTexture._(this.image, [this.deck])
    : shader = ImageShader(
        image,
        TileMode.repeated,
        TileMode.repeated,
        _surfaceShaderMatrix,
        filterQuality: FilterQuality.medium,
      );

  static const _size = 112;
  static const _metersPerTile = 5.0;
  static const asset = 'assets/models/modular_roads.glb';
  static const fallback = Color(0xff454c51);

  final Image image;
  final ImageShader shader;
  final _RoadDeck? deck;

  static Offset uv(_Vec3 point) => point.ground * (_size / _metersPerTile);

  // Map a tile on the horizontal road plane to the view with homogeneous
  // coordinates. Interpolating UVs in screen space stretches the foreground.
  ImageShader onStreet(_DriveProjection camera) {
    const tile = 2.3;
    final anchor = camera.eye + camera.forward * 9;
    final base = camera.view(
      _Vec3(
        (anchor.x / tile).round() * tile,
        .012,
        (anchor.z / tile).round() * tile,
      ),
    );
    final m = Float64List(16);
    void column(int i, _Vec3 p) {
      m[i] = camera.focal * p.x + camera.center.dx * p.z;
      m[i + 1] = -camera.focal * p.y + camera.center.dy * p.z;
      m[i + 3] = p.z;
    }

    column(
      0,
      _Vec3(camera.right.x, camera.up.x, camera.forward.x) * (tile / _size),
    );
    column(
      4,
      _Vec3(camera.right.z, camera.up.z, camera.forward.z) * (tile / _size),
    );
    m[10] = 1;
    column(12, base);
    return ImageShader(
      image,
      TileMode.repeated,
      TileMode.repeated,
      m,
      filterQuality: FilterQuality.medium,
    );
  }

  static Future<_RoadTexture> fromPack() async {
    final doc = await _GltfDocument.load(asset);
    final mesh = doc
        .objects('meshes')
        .firstWhere((mesh) => mesh['name'] == 'Road1_Road1Surface_0');
    final primitive = (mesh['primitives'] as List).first as _JsonObject;
    final material = doc.objects('materials')[primitive['material'] as int];
    final index = material['pbrMetallicRoughness']['baseColorTexture']['index'];
    final imageIndex = doc.objects('textures')[index]['source'] as int;
    final view = doc.objects(
      'bufferViews',
    )[doc.objects('images')[imageIndex]['bufferView'] as int];
    final data = doc.buffers[view['buffer'] as int];
    final codec = await instantiateImageCodec(
      data.buffer.asUint8List(
        data.offsetInBytes + (view['byteOffset'] as int? ?? 0),
        view['byteLength'] as int,
      ),
    );
    try {
      final image = (await codec.getNextFrame()).image;
      final deck = _RoadDeck.fromPrimitive(doc, primitive, image);
      // Tile an unpainted patch of the same lane across junctions and crossings.
      final recorder = PictureRecorder();
      Canvas(recorder).drawImageRect(
        image,
        Rect.fromPoints(deck.uv(.12, .12), deck.uv(.38, .38)),
        const Rect.fromLTWH(0, 0, _size * 1.0, _size * 1.0),
        Paint(),
      );
      final picture = recorder.endRecording();
      try {
        return _RoadTexture._(picture.toImageSync(_size, _size), deck);
      } finally {
        picture.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  static _RoadTexture create([Color pavement = fallback]) {
    const side = _size * 1.0;
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint()..color = pavement;
    canvas.drawRect(const Rect.fromLTWH(0, 0, side, side), paint);

    // Keep the source albedo. Fine aggregate adds detail at vehicle height.
    final random = math.Random(233);
    for (var i = 0; i < 2050; i++) {
      final x = random.nextDouble() * side;
      final z = random.nextDouble() * side;
      final radius = .25 + random.nextDouble() * .83;
      final variation = random.nextDouble() * .19 - .096;
      paint.color = Color.from(
        alpha: 1,
        red: (pavement.r + variation).clamp(0.0, 1.0),
        green: (pavement.g + variation).clamp(0.0, 1.0),
        blue: (pavement.b + variation).clamp(0.0, 1.0),
      );
      canvas.drawCircle(Offset(x, z), radius, paint);
      final xWrap = x < radius
          ? side
          : x > side - radius
          ? -side
          : 0.0;
      final zWrap = z < radius
          ? side
          : z > side - radius
          ? -side
          : 0.0;
      if (xWrap != 0) canvas.drawCircle(Offset(x + xWrap, z), radius, paint);
      if (zWrap != 0) canvas.drawCircle(Offset(x, z + zWrap), radius, paint);
      if (xWrap != 0 && zWrap != 0) {
        canvas.drawCircle(Offset(x + xWrap, z + zWrap), radius, paint);
      }
    }
    final picture = recorder.endRecording();
    try {
      return _RoadTexture._(picture.toImageSync(_size, _size));
    } finally {
      picture.dispose();
    }
  }

  void dispose() {
    deck?.dispose();
    shader.dispose();
    image.dispose();
  }
}

// Road1 has a ten-metre carriageway and separate raised shoulders. The city
// supplies its own sidewalks, so fit just the authored driving surface.
class _RoadDeck {
  _RoadDeck(this.triangles, this.origin, this.u, this.v, this.image)
    : shader = ImageShader(
        image,
        TileMode.clamp,
        TileMode.clamp,
        _surfaceShaderMatrix,
        filterQuality: FilterQuality.medium,
      );
  final List<List<Offset>> triangles;
  final Offset origin, u, v;
  final Image image;
  final ImageShader shader;

  factory _RoadDeck.fromPrimitive(
    _GltfDocument doc,
    _JsonObject primitive,
    Image image,
  ) {
    final attr = primitive['attributes'];
    final points = doc.values(attr['POSITION'] as int);
    final tex = doc.values(attr['TEXCOORD_0'] as int);
    final indices = doc.values(primitive['indices'] as int);
    final triangles = <List<Offset>>[];
    final corners = <Offset, Offset>{};
    for (var i = 0; i < indices.length; i += 3) {
      final ids = [for (var k = 0; k < 3; k++) indices[i + k].single.toInt()];
      // The upper carriageway is at Y=5 cm, between the X=±500 cm curbs.
      if (!ids.every(
        (id) => points[id][1] == 5 && points[id][0].abs() <= 500,
      )) {
        continue;
      }
      final triangle = <Offset>[];
      for (final id in ids) {
        final p = Offset(points[id][0] / 1000 + .5, points[id][2] / 1000 + .5);
        corners[p] = Offset(
          tex[id][0] * image.width,
          tex[id][1] * image.height,
        );
        triangle.add(p);
      }
      triangles.add(triangle);
    }
    final origin = corners[Offset.zero]!;
    return _RoadDeck(
      triangles,
      origin,
      corners[const Offset(1, 0)]! - origin,
      corners[const Offset(0, 1)]! - origin,
      image,
    );
  }

  Offset uv(double across, double along) => origin + u * across + v * along;

  void tile(
    _MeshBuilder mesh,
    _Vec3 start,
    _Vec3 across,
    _Vec3 along,
    Color tint, {
    Rect? clip,
    bool painted = true,
  }) {
    final width2 = across.ground.distanceSquared,
        length2 = along.ground.distanceSquared;
    Offset mapUv(_Vec3 p) {
      final d = p - start;
      return uv(
        (d.x * across.x + d.z * across.z) / width2,
        (d.x * along.x + d.z * along.z) / length2,
      );
    }

    void face(_Vec3 a, _Vec3 b, _Vec3 c) {
      final points = [a, b, c];
      final fitted = clip == null
          ? points
          : _CityDriveScenery._clipSurface(points, clip);
      if (fitted.length < 3) return;
      // Both axes can be reversed by the map transform. Keep the lit side up.
      final up = (fitted[1] - fitted[0]).cross(fitted[2] - fitted[0]).y;
      if (up.abs() < 1e-9) return;
      mesh.face(
        up > 0 ? fitted : fitted.reversed.toList(),
        tint,
        bothSides: true,
        material: _Surface.asphalt,
        roadUv: painted ? mapUv : null,
      );
    }

    // Canvas interpolates texture coordinates in screen space. Subdivide the
    // source triangles so lane paint stays straight close to the camera.
    final steps = (math.sqrt(math.max(width2, length2)) / 3).ceil();
    for (final triangle in triangles) {
      _Vec3 point(Offset p) => start + across * p.dx + along * p.dy;
      final a = point(triangle[0]);
      final ab = (point(triangle[1]) - a) * (1 / steps);
      final ac = (point(triangle[2]) - a) * (1 / steps);
      for (var i = 0; i < steps; i++) {
        for (var j = 0; j < steps - i; j++) {
          final p = a + ab * i.toDouble() + ac * j.toDouble();
          face(p, p + ab, p + ac);
          if (i + j + 1 < steps) face(p + ab, p + ab + ac, p + ac);
        }
      }
    }
  }

  void dispose() {
    shader.dispose();
    image.dispose();
  }
}

class _SurfaceAtlas {
  static const tile = 112;
  static const gutter = 2.0;
  static const plain = Offset(7, 7);
  final Image image;
  final ImageShader shader;

  _SurfaceAtlas._(this.image)
    : shader = ImageShader(
        image,
        TileMode.clamp,
        TileMode.clamp,
        _surfaceShaderMatrix,
        filterQuality: FilterQuality.low,
      );

  static _SurfaceAtlas create() {
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint();
    final width = tile * (_Surface.values.length + 1);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), tile.toDouble()),
      paint..color = const Color(0xffffffff),
    );
    for (final surface in _Surface.values) {
      if (surface == _Surface.asphalt) continue;
      canvas.save();
      canvas.translate((surface.index + 1) * tile.toDouble(), 0);
      canvas.clipRect(Rect.fromLTWH(0, 0, tile.toDouble(), tile.toDouble()));
      _tile(canvas, paint, surface);
      canvas.restore();
    }
    final picture = recorder.endRecording();
    try {
      return _SurfaceAtlas._(picture.toImageSync(width, tile));
    } finally {
      picture.dispose();
    }
  }

  static void _tile(Canvas canvas, Paint paint, _Surface surface) {
    final random = math.Random(771 + surface.index * 101);
    const size = tile * 1.0;
    double at() => random.nextDouble() * size;
    Color gray(int value) => Color.fromARGB(255, value, value, value);
    void patch(double x, double y, double w, double h, int shade) =>
        canvas.drawRect(Rect.fromLTWH(x, y, w, h), paint..color = gray(shade));
    final base = switch (surface) {
      _Surface.asphalt => 224,
      _Surface.pavers => 219,
      _Surface.plaster => 237,
      _Surface.brick => 208,
      _Surface.shutter => 215,
      _Surface.wood => 220,
      _Surface.water => 196,
    };
    patch(0, 0, size, size, base);
    if (surface == _Surface.pavers || surface == _Surface.brick) {
      final paved = surface == _Surface.pavers;
      final height = paved ? 12.0 : 16.0;
      final width = paved ? 13.4 : 24.0;
      for (var y = -1.0; y < size; y += height) {
        for (var x = -width; x < size; x += width) {
          final shift = (y / height).round().isEven ? width / 2 : 0.0;
          patch(
            x + shift + .7,
            y + .85,
            width - 1.7,
            height - 1.65,
            (paved ? 232 : 230) + random.nextInt(22) - 11,
          );
          patch(x + shift + 1.2, y + 1, width - 2.5, .78, 246);
        }
      }
    }
    if (surface == _Surface.water) {
      for (var i = 0; i < 165; i++) {
        final x = at(), y = at();
        final length = 3 + random.nextDouble() * 28;
        final path = Path()
          ..moveTo(x, y)
          ..quadraticBezierTo(
            x + length * .47,
            y + math.sin(i) * 1.9,
            x + length,
            y + .7,
          );
        canvas.drawPath(
          path,
          paint
            ..strokeWidth = .38 + random.nextDouble() * 1.15
            ..style = PaintingStyle.stroke
            ..color = gray(165 + random.nextInt(88)).withValues(alpha: .58),
        );
      }
      paint.style = PaintingStyle.fill;
    }
    if (surface == _Surface.shutter) {
      for (var y = 0.0; y < size; y += 4.6) {
        patch(0, y, size, 1.2, 181);
        patch(0, y + 1.2, size, .84, 248);
      }
    }
    for (var i = 0; i < 820; i++) {
      final x = at(), y = at();
      final light = (base + random.nextInt(55) - 29).clamp(0, 255);
      paint.color = gray(light).withValues(alpha: .60);
      canvas.drawCircle(Offset(x, y), .20 + random.nextDouble() * .76, paint);
    }
    if (surface == _Surface.plaster) {
      for (var i = 0; i < 12; i++) {
        final p = Offset(at(), at());
        paint.color = const Color(0x16908c86);
        canvas.drawOval(
          Rect.fromCenter(
            center: p,
            width: 13 + random.nextDouble() * 28,
            height: 4 + random.nextDouble() * 11,
          ),
          paint,
        );
      }
      final path = Path()..moveTo(13, 19);
      var x = 13.0, y = 19.0;
      for (var i = 0; i < 12; i++) {
        x += 2 + random.nextDouble() * 5;
        y += random.nextDouble() * 6.4 - 2;
        path.lineTo(x, y);
        if (i == 4 || i == 9) {
          path.relativeLineTo(4, -5);
          path.moveTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        paint
          ..color = const Color(0x457b7773)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .73,
      );
      paint.style = PaintingStyle.fill;
    } else if (surface == _Surface.wood) {
      for (var i = 0; i < 58; i++) {
        final x = at();
        final path = Path()
          ..moveTo(x, 0)
          ..cubicTo(x + at() * .07, 38, x - at() * .05, 77, x, size);
        canvas.drawPath(
          path,
          paint
            ..color = gray(145 + random.nextInt(97)).withValues(alpha: .49)
            ..style = PaintingStyle.stroke
            ..strokeWidth = .54 + random.nextDouble() * 1.1,
        );
      }
      paint.style = PaintingStyle.fill;
      for (var x = 22.0; x < size; x += 22) {
        patch(x, 0, 1.1, size, 169);
      }
    }
  }

  static Offset coordinate(_Surface surface, double u, double v) => Offset(
    (surface.index + 1) * tile +
        gutter +
        u.clamp(0.0, 1.0) * (tile - 2 * gutter),
    gutter + v.clamp(0.0, 1.0) * (tile - 2 * gutter),
  );

  void dispose() {
    shader.dispose();
    image.dispose();
  }
}

enum _SurfacePlane { ground, front }

class _SurfaceMapping {
  _SurfaceMapping(this.kind, List<_Vec3> points, _Vec3 normal)
    : plane = normal.y.abs() >= .48
          ? _SurfacePlane.ground
          : normal.z.abs() >= normal.x.abs()
          ? _SurfacePlane.front
          : null {
    final vertices = points.map(_project);
    final a = vertices.first;
    var left = a.dx, right = a.dx, top = a.dy, bottom = a.dy;
    for (final uv in vertices.skip(1)) {
      left = math.min(left, uv.dx);
      right = math.max(right, uv.dx);
      top = math.min(top, uv.dy);
      bottom = math.max(bottom, uv.dy);
    }
    origin = Offset(left, top);
    extent = Offset(math.max(.001, right - left), math.max(.001, bottom - top));
  }

  final _Surface kind;
  final _SurfacePlane? plane;
  late final Offset origin, extent;
  Offset _project(_Vec3 p) => switch (plane) {
    _SurfacePlane.ground => Offset(p.x, p.z),
    _SurfacePlane.front => Offset(p.x, -p.y),
    null => Offset(p.z, -p.y),
  };
  Offset uv(_Vec3 point) {
    final p = _project(point) - origin;
    return _SurfaceAtlas.coordinate(kind, p.dx / extent.dx, p.dy / extent.dy);
  }
}
