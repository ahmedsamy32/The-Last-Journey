part of 'drive_game.dart';

typedef _ParcelPose = ({_Vec3 point, double yaw, double pitch});
typedef _ArmJoints = ({int upper, int lower, int palm, double side});

// Metres in the normalized vehicle frame (+Z forward). The seat offsets
// account for the root-to-hips displacement in Man_Sitting.
({_Vec3 seat, _Vec3 grip, double lean}) _riderFit(int style) => switch (style) {
  0 => (
    seat: const _Vec3(-.32, .42, .02),
    grip: const _Vec3(.23, .88, .43),
    lean: .53,
  ),
  2 => (
    seat: const _Vec3(0, .66, .035),
    grip: const _Vec3(.246, .946, .434),
    lean: 1.00,
  ),
  3 => (
    seat: const _Vec3(0, .40, .025),
    grip: const _Vec3(.275, .800, .415),
    lean: .89,
  ),
  4 => (
    seat: const _Vec3(0, .40, .36),
    grip: const _Vec3(.244, 1.019, .625),
    lean: .55,
  ),
  _ => throw ArgumentError.value(style, 'style'),
};

_Vec3 _gripInActorSpace(int style, double side) {
  final fit = _riderFit(style);
  return _Vec3(-side * fit.grip.x, fit.grip.y, fit.grip.z) - fit.seat;
}

class _ParcelGrip {
  _ParcelGrip(this.torso, this.arms, this.hips, this.fingers);
  final int? hips;
  final Map<int, (int, int)> fingers;
  final int torso;
  final List<_ArmJoints> arms;

  static _ParcelGrip? fromNames(Map<String, int> joints) {
    final torso = joints['Torso'];
    if (torso == null) return null;
    final arms = <_ArmJoints>[];
    final fingers = <int, (int, int)>{};
    for (final (suffix, side) in [('L', 1.0), ('R', -1.0)]) {
      final upper = joints['UpperArm.$suffix'];
      final lower = joints['LowerArm.$suffix'];
      final palm = joints['Palm.$suffix'];
      if (upper == null || lower == null || palm == null) return null;
      arms.add((upper: upper, lower: lower, palm: palm, side: side));
      final mid = joints['MiddleHand.$suffix'], tip = joints['Fingers.$suffix'];
      if (mid != null && tip != null) fingers[palm] = (mid, tip);
    }
    return _ParcelGrip(torso, arms, joints['Hips'], fingers);
  }

  // Man.glb's torso uses +Y up and +Z forward. These socket offsets are in
  // joint-local units. Both renderers apply the GLB's own normalization.
  static vm.Vector3 boxBase(vm.Matrix4 body, {required bool backpack}) =>
      body.transformed3(
        backpack ? vm.Vector3(0, -.0050, -.0080) : vm.Vector3(0, -.0053, .0085),
      );

  static double pitch(_Vec3 front) =>
      math.atan2(-front.y, math.sqrt(front.x * front.x + front.z * front.z));

  static vm.Vector3 forward(vm.Matrix4 body) => body.getColumn(2).xyz;

  void apply({
    required vm.Matrix4 Function(int) world,
    required vm.Matrix4 Function(int) local,
    required int Function(int) parent,
    required void Function(int, vm.Matrix4) write,
    vm.Vector3 Function(_Vec3)? riderPoint,
    int? riderStyle,
  }) {
    void aim(int bone, vm.Vector3 current, vm.Vector3 wanted) {
      if (current.length2 < 1e-12 || wanted.length2 < 1e-12) return;
      final inverse = vm.Matrix4.inverted(world(parent(bone)));
      final delta = vm.Quaternion.fromTwoVectors(
        inverse.rotate3(current),
        inverse.rotate3(wanted),
      );
      final joint = local(bone);
      // Rotate the existing local basis and keep its scale and bind offset.
      final aimed = vm.Matrix4.identity()
        ..setRotation(delta.asRotationMatrix())
        ..multiply(joint)
        ..setTranslation(joint.getTranslation());
      write(bone, aimed);
    }

    final riding = riderStyle != null && riderPoint != null;
    if (riding && hips != null) {
      final lean = _riderFit(riderStyle).lean;
      final up = world(torso).getTranslation() - world(hips!).getTranslation();
      final localForward =
          riderPoint(const _Vec3(0, 0, 1)) - riderPoint(_modelOrigin);
      final forward = (localForward - up * (localForward.dot(up) / up.length2))
          .normalized();
      aim(
        hips!,
        up,
        up * math.cos(lean) + forward * (up.length * math.sin(lean)),
      );
    }
    final body = world(torso);
    final origin = body.getTranslation();
    for (final arm in arms) {
      final shoulder = world(arm.upper).getTranslation();
      final elbow = world(arm.lower).getTranslation();
      final wrist = world(arm.palm).getTranslation();
      final handle = riding ? _gripInActorSpace(riderStyle, arm.side) : null;
      final target = handle != null
          ? riderPoint!(handle + const _Vec3(0, .030, -.064))
          : body.transformed3(vm.Vector3(arm.side * .00445, -.0022, .0072));
      final toward = target - shoulder;
      final upper = (elbow - shoulder).length;
      final lower = (wrist - elbow).length;
      if (upper <= 1e-5 || lower <= 1e-5 || toward.length <= 1e-5) continue;
      final reach = toward.length.clamp(
        (upper - lower).abs() + 1e-5,
        upper + lower - 1e-5,
      );
      final direction = toward.normalized();
      final down =
          body.transformed3(vm.Vector3(arm.side * .45, -1, 0)) - origin;
      final bend = (down - direction * down.dot(direction)).normalized();
      final fromShoulder =
          (upper * upper + reach * reach - lower * lower) / (2 * reach);
      final bendHeight = math.sqrt(
        math.max(0, upper * upper - fromShoulder * fromShoulder),
      );
      final wantedElbow =
          shoulder + direction * fromShoulder + bend * bendHeight;

      aim(arm.upper, elbow - shoulder, wantedElbow - shoulder);
      final posedElbow = world(arm.lower).getTranslation();
      aim(
        arm.lower,
        world(arm.palm).getTranslation() - posedElbow,
        shoulder + direction * reach - posedElbow,
      );
      aim(
        arm.palm,
        world(arm.palm).getColumn(1).xyz,
        handle != null
            ? riderPoint!(handle + const _Vec3(0, .014, .022)) - target
            : body.transformed3(vm.Vector3(-arm.side * .30, .10, 1)) - origin,
      );
      final hand = fingers[arm.palm];
      if (handle != null && hand != null) {
        final (mid, tip) = hand;
        final knuckle = world(mid).getTranslation();
        aim(
          mid,
          world(tip).getTranslation() - knuckle,
          riderPoint!(handle + const _Vec3(0, -.028, .016)) - knuckle,
        );
        aim(
          tip,
          world(tip).getColumn(1).xyz,
          riderPoint(handle + const _Vec3(0, -.03, -.03)) -
              world(tip).getTranslation(),
        );
      }
    }
  }
}
