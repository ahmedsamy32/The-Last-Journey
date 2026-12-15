part of 'drive_game.dart';

enum _ModelAxis { height, width, length }

class _DriveModelSpec {
  const _DriveModelSpec(
    this.file, {
    required this.meters,
    this.axis = _ModelAxis.height,
    this.dimensions,
    this.baseYaw = 0,
  });

  final String file;
  final double meters;
  final _ModelAxis axis;
  final (double, double, double)? dimensions;
  final double baseYaw;

  String get uri => 'asset://assets/models/$file';
}

const _carModel = _DriveModelSpec(
  'Car.glb',
  axis: _ModelAxis.length,
  meters: 3.82,
  baseYaw: math.pi,
);

// DriveVehicle supplies the price, capacity and physics tuning.
const _driveVehicleModels = {
  DriveVehicle.car: (style: 0, model: _carModel),
  DriveVehicle.bicycle: (
    style: 2,
    model: _DriveModelSpec(
      'Bicycle.glb',
      axis: _ModelAxis.width,
      meters: 1.80,
      baseYaw: math.pi / 2,
    ),
  ),
  DriveVehicle.motorcycle: (
    style: 3,
    model: _DriveModelSpec(
      'Motorcycle.glb',
      axis: _ModelAxis.length,
      meters: 2.06,
    ),
  ),
  DriveVehicle.tukTuk: (
    style: 4,
    model: _DriveModelSpec(
      'tuktuk.glb',
      axis: _ModelAxis.length,
      meters: 2.67,
      baseYaw: math.pi,
    ),
  ),
};

const _trafficVehicleModels = [
  _carModel,
  _DriveModelSpec(
    'Bus.glb',
    axis: _ModelAxis.length,
    meters: 7.8,
    // The windshield and front lamps are on the GLB's +Z end.
    baseYaw: math.pi,
  ),
];

final _vehicleModelsByStyle = {
  for (final (style, spec) in _trafficVehicleModels.indexed) style: spec,
  for (final config in _driveVehicleModels.values) config.style: config.model,
};

const _oldMosqueModel = _DriveModelSpec(
  'mosque.glb',
  meters: 10.6,
  dimensions: (21, 10.6, 15.8),
  baseYaw: math.pi,
);

const _streetLightModel = _DriveModelSpec('Street Light.glb', meters: 4.78);
const _treeModel = _DriveModelSpec('Tree.glb', meters: 4.25);
const _breakerModel = _DriveModelSpec('Power Box.glb', meters: 1.6);
const _shovelModel = _DriveModelSpec(
  'Shovel.glb',
  meters: 1.12,
  axis: _ModelAxis.length,
  baseYaw: math.pi,
);
const _storyBarrel = _DriveModelSpec('Barrel.glb', meters: .92);
const _storyBoxes = _DriveModelSpec('Cardboard Boxes.glb', meters: .53);

const _homeModel = _DriveModelSpec(
  'Brown Building.glb',
  meters: 1,
  dimensions: (1, 1, 1),
);
const _cornerModel = _DriveModelSpec(
  'Building Red.glb',
  meters: 1,
  dimensions: (1, 1, 1),
);
const _blockModel = _DriveModelSpec(
  'Building Green.glb',
  meters: 1,
  dimensions: (1, 1, 1),
);

const _cityMeshes = <CityProp, (_DriveModelSpec, int)>{
  CityProp.home: (_homeModel, 24),
  CityProp.corner: (_cornerModel, 20),
  CityProp.block: (_blockModel, 20),
  CityProp.shop: (
    _DriveModelSpec('TalMarket.glb', meters: 1, dimensions: (1, 1, 1)),
    12,
  ),
  CityProp.deliveryOffice: (
    _DriveModelSpec('TalOffice.glb', meters: 1, dimensions: (1, 1, 1)),
    1,
  ),
  CityProp.terrace: (
    _DriveModelSpec('TalTerrace.glb', meters: 1, dimensions: (1, 1, 1)),
    18,
  ),
  CityProp.apartment: (
    _DriveModelSpec('TalApartments.glb', meters: 1, dimensions: (1, 1, 1)),
    16,
  ),
  CityProp.tree: (
    _DriveModelSpec('Tree.glb', meters: 1, dimensions: (1, 1, 1)),
    12,
  ),
  CityProp.mosque: (
    _DriveModelSpec('mosque.glb', meters: 1, dimensions: (1, 1, 1)),
    2,
  ),
  CityProp.bench: (
    _DriveModelSpec('Bench.glb', meters: 1, dimensions: (1, 1, 1)),
    5,
  ),
  CityProp.shelter: (
    // The authored awning opens along +Z; the renderer reflects GLB Z.
    _DriveModelSpec(
      'Bus Stop.glb',
      meters: 1,
      dimensions: (1, 1, 1),
      baseYaw: math.pi,
    ),
    4,
  ),
  CityProp.planter: (
    _DriveModelSpec('Planter & Bushes.glb', meters: 1, dimensions: (1, 1, 1)),
    5,
  ),
  CityProp.hydrant: (
    _DriveModelSpec('Fire hydrant.glb', meters: 1, dimensions: (1, 1, 1)),
    4,
  ),
  CityProp.barrel: (
    _DriveModelSpec('Barrel.glb', meters: 1, dimensions: (1, 1, 1)),
    5,
  ),
  CityProp.streetLight: (
    _DriveModelSpec('Street Light.glb', meters: 1, dimensions: (1, 1, 1)),
    12,
  ),
  CityProp.boxes: (
    _DriveModelSpec('Cardboard Boxes.glb', meters: 1, dimensions: (1, 1, 1)),
    5,
  ),
};
