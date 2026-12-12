part of 'drive_game.dart';

// Draw the same skinned forearms as the seated courier on the cockpit's
// handlebar overlay. The picture and the grips share the steering transform.
Picture? _recordCockpitHands(_PackMesh mesh, int style, double span) {
  final rig = mesh._grip;
  final clip =
      mesh._clips[_packedActors[_PackActor.man]!.clips[_ActorMotion.seated]];
  if (rig == null || clip == null || clip.isEmpty) return null;
  final duration = clip.map((channel) => channel.times.last).reduce(math.max);
  final points = mesh._geometry(
    clip,
    _actorSample(_ActorMotion.seated, 0, duration),
    riderStyle: style,
  );
  final cos = math.cos(mesh._baseYaw), sin = math.sin(mesh._baseYaw);
  final fit = _riderFit(style);
  final halfBar = span.round() - 10.0;
  final pxPerMeter = halfBar / fit.grip.x.abs();
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder);
  final paint = Paint();
  final path = Path();
  for (final arm in rig.arms) {
    // Include the lower arm and the palm's finger joints, and preserve the
    // original GLB materials across the wrist and sleeve.
    final bones = <int>{arm.lower};
    for (var i = 0; i < mesh._parents.length; i++) {
      for (var parent = i; parent >= 0; parent = mesh._parents[parent]) {
        if (parent == arm.palm) {
          bones.add(i);
          break;
        }
      }
    }
    final faces = <_Face>[];
    for (var i = 0; i < mesh._primitives.length; i++) {
      final primitive = mesh._primitives[i];
      final included = [
        for (final vertex in primitive.vertices)
          [
                for (var j = 0; j < vertex.weights.length; j++)
                  if (bones.contains(primitive.joints[vertex.joints[j]]))
                    vertex.weights[j],
              ].fold(0.0, (a, b) => a + b) >=
              .45,
      ];
      final indices = primitive.indices;
      for (var tri = 0; tri < indices.length; tri += 3) {
        final a = indices[tri], b = indices[tri + 2], c = indices[tri + 1];
        if (!included[a] || !included[b] || !included[c]) continue;
        faces.add(
          _Face([
            for (final index in [a, b, c])
              mesh._toGameSpace(points[i][index] - mesh._origin, cos, sin),
          ], primitive.faceColors[tri ~/ 3]),
        );
      }
    }
    // A rider looks forward and down onto the bar. Y points up and Z forward.
    double depth(_Face f) => .64 * f.center.z - .77 * f.center.y;
    faces.sort((a, b) => depth(b).compareTo(depth(a)));
    final side = -arm.side;
    final grip =
        _Vec3(side * fit.grip.x.abs(), fit.grip.y, fit.grip.z) - fit.seat;
    for (final face in faces) {
      path.reset();
      for (final (index, vertex) in face.points.indexed) {
        final delta = vertex - grip;
        final x = side * halfBar + delta.x * pxPerMeter;
        final y = -8 - (.64 * delta.y + .77 * delta.z) * pxPerMeter;
        if (index == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      path.close();
      final light = (.85 + .12 * face.normal.y - .06 * face.normal.z).clamp(
        .62,
        1.0,
      );
      paint.color = Color.from(
        alpha: face.color.a,
        red: face.color.r * light,
        green: face.color.g * light,
        blue: face.color.b * light,
      );
      canvas.drawPath(path, paint);
    }
  }
  return recorder.endRecording();
}
