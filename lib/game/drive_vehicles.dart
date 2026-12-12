part of 'drive_game.dart';

const _steel = Color(0xff8d9294);
const _darkSteel = Color(0xff494d50);
const _warmLamp = Color(0xfff4d4a0);

// Floor centres in the vehicle frame, in metres (+Z toward the headlight).
const _rearRack = _Vec3(0, .98, -.78);
_Vec3 _tukCargo(int index, int count) =>
    _Vec3((index - (count - 1) / 2) * .36, .64, -.82);

enum _VehicleLamp {
  head,
  brake;

  static _VehicleLamp? forNode(String? name) => switch (name) {
    'HeadlampGlow' => head,
    'BrakeGlow' => brake,
    _ => null,
  };
}

class _VehicleLights {
  _VehicleLights(this.style);

  final int style;
  // Lens centres in the normalized vehicle frame (+Z is forward).
  static List<_Vec3> emitters(int style) => switch (style) {
    0 => const [_Vec3(-.53, .420, 1.796), _Vec3(.53, .420, 1.796)],
    1 => const [_Vec3(-.27, .355, 2.135), _Vec3(.27, .355, 2.135)],
    3 => const [_Vec3(0, .779, .777)],
    4 => const [_Vec3(0, .675, 1.240)],
    _ => const [],
  };
  List<(double, double)> get axles => switch (style) {
    0 => const [(-.80, 1.12), (.80, 1.12), (-.80, -1.12), (.80, -1.12)],
    1 => const [(-.89, 1.34), (.89, 1.34), (-.89, -1.30), (.89, -1.30)],
    2 || 3 => const [(0, .75), (0, -.71)],
    _ => const [(0, .94), (-.57, -.80), (.57, -.80)],
  };
}
