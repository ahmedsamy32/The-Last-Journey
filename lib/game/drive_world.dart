import 'dart:math' as math;
import 'dart:ui';

import '../world/city_builder.dart';

part 'drive_delivery.dart';
part 'player_inventory.dart';
part 'shop_catalog.dart';

enum DriveDistrict {
  salam('حي السلام', Offset(14, 9.5)),
  railway('خط سكة حديد', Offset(58, 9.4)),
  canal('كوبري فوق ترعة الإسماعيلية', Offset(89, 9.5)),
  hamada('الحمادة', Offset(151, 9.4)),
  balad('تل البلد', Offset(184, 8.65));

  const DriveDistrict(this.label, this.safePoint);
  final String label;
  final Offset safePoint;
}

enum DriveRailPhase { open, warning, passing }

enum DriveVehicle {
  bicycle('عجلة', 250, DeliveryTier.bicycle, 8.5, 3.5, 1.08, .46),
  motorcycle('موتوسيكل', 650, DeliveryTier.motorcycle, 15.5, 7.0, 1.38, .62),
  tukTuk('توك توك', 1400, DeliveryTier.tuktuk, 11.5, 4.7, 1.59, .85),
  car('عربية', 2400, DeliveryTier.car, 18.5, 5.5, 2.40, 1.12);

  const DriveVehicle(
    this.label,
    this.price,
    this.deliveryTier,
    this.topSpeed,
    this.acceleration,
    this.wheelbase,
    this.radius,
  );
  final String label;
  final int price;
  final DeliveryTier deliveryTier;
  int get capacity => deliveryTier.config.capacity;
  final double topSpeed, acceleration, wheelbase, radius;

  bool get motorized => this != bicycle;
}

enum DriveRoute {
  alley('الممر المختصر'),
  lit('الشارع الجانبي المنوّر');

  const DriveRoute(this.label);
  final String label;
}

enum DriveMission { pickup, carrying, delivered }

enum DriveCamera { chase, firstPerson }

enum DriveInput {
  left,
  right,
  up,
  down,
  jog,
  interact,
  mount,
  flashlight,
  headlight,
  horn,
  camera,
  map,
  pause,
}

enum DrivePanel {
  playing,
  dialogue,
  paused,
  map,
  routes,
  shop,
  orders,
  results,
}

const hamadaOldMosqueName = 'مسجد الحمادة القديم';

enum DrivePlace {
  pickup(deliveryOfficeName, Offset(20, 10)),
  orders('طلبات التوصيل', Offset(40, -10)),
  garage('معرض وورشة مركبات التل الكبير', Offset(39, 9.2)),
  railway('مزلقان السكة الحديد', Offset(68, 0)),
  bridge('كوبري عبور ترعة الإسماعيلية', Offset(115, 0)),
  hamada('الحمادة', Offset(151, 8.3)),
  hamadaOldMosquePlaque(hamadaOldMosqueName, Offset(154.62, -11.6)),
  hamadaTools('عدة عم صالح', Offset(157, 9.4)),
  fork('لافتة تحويلة تل البلد', Offset(188, 8)),
  breaker('صندوق الكهربا', Offset(198, 24)),
  plankSwitch('صفيحة فاضية', Offset(225, -19)),
  tools('عدة التصليح', Offset(243, -16)),
  baker('فرن الحارة', Offset(168, -10)),
  hardware('محل الأدوات', Offset(171, 10)),
  pharmacy('الصيدلية', Offset(334, 10)),
  stores('مخزن الحي', Offset(376, 10)),
  sign('يافطة ورشة النور', Offset(406, -11)),
  delivery('ورشة النور للكهرباء', Offset(423.3, -25.1)),
  goldCrate('صندوق ذهب', Offset.zero);

  const DrivePlace(this.label, this.point);
  final String label;
  final Offset point;
}

enum DriveOrder {
  bread('مستلزمات الفرن', 90, [DrivePlace.baker]),
  repair('علبة أدوات', 105, [DrivePlace.hardware]),
  medicine('طلب الصيدلية', 135, [DrivePlace.pharmacy]),
  pair('طلبين للحي', 210, [DrivePlace.hardware, DrivePlace.stores]),
  bulk('توصيل بالجملة', 310, [
    DrivePlace.baker,
    DrivePlace.hardware,
    DrivePlace.pharmacy,
  ]);

  const DriveOrder(this.label, this.pay, this.stops);
  final String label;
  final int pay;
  final List<DrivePlace> stops;
  int get capacity => stops.length;
}

class DriveParked {
  const DriveParked(
    this.kind,
    this.position,
    this.yaw, {
    this.headlights = false,
    this.surfaceY,
  });
  final DriveVehicle kind;
  final Offset position;
  final double yaw;
  final bool headlights;
  final double? surfaceY;

  Map<String, Object> encode() => {
    'kind': kind.name,
    'at': _encodePoint(position),
    'yaw': yaw,
    'headlights': headlights,
    'surfaceY': ?surfaceY,
  };

  static DriveParked? decode(Object? raw, {Rect bounds = DriveMap.bounds}) {
    if (raw is! Map<String, dynamic>) return null;
    final kind = DriveVehicle.values.asNameMap()[raw['kind']];
    final at = _parsePoint(raw['at'], bounds: bounds);
    final yaw = _finite(raw['yaw']);
    return kind == null || at == null || yaw == null
        ? null
        : DriveParked(
            kind,
            at,
            yaw,
            headlights: kind.motorized && raw['headlights'] == true,
            surfaceY: _finite(raw['surfaceY']),
          );
  }
}

class DriveProgress {
  const DriveProgress({
    this.money = 0,
    this.owned = const {},
    this.vehicle,
    this.mounted = false,
    this.position = const Offset(14, 9.5),
    this.yaw = 1.5707963267948966,
    this.battery = 100,
    this.elapsed = 0,
    this.mission = DriveMission.pickup,
    this.checkpoint = DriveDistrict.salam,
    this.route,
    this.breakerOn = false,
    this.helperPaid = false,
    this.hamadaHelped = false,
    this.foundSign = false,
    this.order,
    this.stop = 0,
    this.cityJob = 0,
    this.cityDelivery,
    this.deliverySeconds,
    this.deliveryOnFoot = false,
    this.surfaceY,
    this.inventory,
    this.stamina = 1,
    this.waypoint,
  });

  static const version = 5;
  final int money;
  final Set<DriveVehicle> owned;
  final DriveParked? vehicle;
  final bool mounted;
  final Offset position;
  final double yaw, battery, elapsed;
  final DriveMission mission;
  final DriveDistrict checkpoint;
  final DriveRoute? route;
  final bool breakerOn, helperPaid, hamadaHelped, foundSign;
  final DriveOrder? order;
  final int stop, cityJob;
  final CityDeliveryPlan? cityDelivery;
  final double? deliverySeconds;
  final bool deliveryOnFoot;
  final double? surfaceY;
  final PlayerInventory? inventory;
  final double stamina;
  final Offset? waypoint;

  Map<String, Object?> encode() => {
    'version': version,
    'wallet': money,
    'owned': owned.map((vehicle) => vehicle.name).toList(growable: false),
    'vehicle': vehicle?.encode(),
    'mounted': mounted,
    'at': _encodePoint(position),
    'yaw': yaw,
    'battery': battery,
    'elapsed': elapsed,
    'mission': mission.name,
    'checkpoint': checkpoint.name,
    'route': route?.name,
    'breaker': breakerOn,
    'helperPaid': helperPaid,
    'hamadaHelped': hamadaHelped,
    'foundSign': foundSign,
    'order': order?.name,
    'stop': stop,
    if (cityJob > 0) 'cityJob': cityJob,
    if (cityDelivery case final delivery?) 'cityDelivery': delivery.encode(),
    'deliverySeconds': ?deliverySeconds,
    if (deliveryOnFoot) 'deliveryOnFoot': true,
    'surfaceY': ?surfaceY,
    'inventory': ?inventory?.encode(),
    'stamina': stamina,
    if (waypoint case final point?) 'waypoint': _encodePoint(point),
  };

  static DriveProgress decode(
    Object? raw, {
    Rect bounds = DriveMap.bounds,
    DriveProgress? initial,
  }) {
    if (raw is! Map<String, dynamic> ||
        !const {2, 3, 4, version}.contains(raw['version'])) {
      return initial ?? const DriveProgress();
    }
    final previousRoute = raw['version'] == 2;
    final inventory = PlayerInventory.decode(raw['inventory']);
    final owned = <DriveVehicle>{...?inventory?.vehicles};
    final garage = raw['owned'];
    if (inventory == null && garage is List) {
      for (final key in garage) {
        final vehicle = DriveVehicle.values.asNameMap()[key];
        if (vehicle != null) owned.add(vehicle);
      }
    }
    final savedVehicle = DriveParked.decode(raw['vehicle'], bounds: bounds);
    final vehicle = savedVehicle != null && owned.contains(savedVehicle.kind)
        ? (previousRoute ? _migrateVehicle(savedVehicle) : savedVehicle)
        : null;
    final wallet = raw['wallet'];
    final mission =
        DriveMission.values.asNameMap()[raw['mission']] ?? DriveMission.pickup;
    final order = DriveOrder.values.asNameMap()[raw['order']];
    final stop = raw['stop'];
    final validOrder =
        mission == DriveMission.delivered &&
        order != null &&
        stop is int &&
        stop >= 0 &&
        stop < order.stops.length &&
        (order.capacity == 1 ||
            (vehicle?.kind.capacity ?? 0) >= order.capacity);
    final mounted = vehicle != null && raw['mounted'] == true;
    final oldPoint =
        _parsePoint(raw['at'], bounds: bounds) ??
        (initial?.position ??
            (bounds == DriveMap.bounds
                ? DriveDistrict.salam.safePoint
                : bounds.center));
    final position = mounted
        ? vehicle.position
        : (previousRoute ? _migrateWalker(oldPoint) : oldPoint);
    final checkpoint = previousRoute
        ? _migrateCheckpoint(raw['checkpoint'], oldPoint, position)
        : DriveDistrict.values.asNameMap()[raw['checkpoint']] ??
              DriveDistrict.salam;
    return DriveProgress(
      money: inventory?.cash ?? (wallet is int && wallet >= 0 ? wallet : 0),
      owned: Set.unmodifiable(owned),
      vehicle: vehicle,
      mounted: mounted,
      position: position,
      surfaceY: mounted ? vehicle.surfaceY : _finite(raw['surfaceY']),
      yaw: mounted ? vehicle.yaw : _finite(raw['yaw']) ?? 1.5707963267948966,
      battery: (_finite(raw['battery']) ?? 100).clamp(0.0, 100.0).toDouble(),
      elapsed: (_finite(raw['elapsed']) ?? 0)
          .clamp(0.0, double.maxFinite)
          .toDouble(),
      mission: mission,
      checkpoint: checkpoint,
      route: DriveRoute.values.asNameMap()[raw['route']],
      breakerOn: raw['breaker'] == true,
      helperPaid: raw['helperPaid'] == true,
      hamadaHelped: raw['hamadaHelped'] == true,
      foundSign: raw['foundSign'] == true,
      order: validOrder ? order : null,
      stop: validOrder ? stop : 0,
      cityJob: raw['cityJob'] is int && (raw['cityJob'] as int) >= 0
          ? raw['cityJob'] as int
          : 0,
      cityDelivery: CityDeliveryPlan.decode(raw['cityDelivery']),
      deliverySeconds: _finite(raw['deliverySeconds']),
      deliveryOnFoot: raw['deliveryOnFoot'] == true,
      inventory: inventory,
      stamina: (_finite(raw['stamina']) ?? 1).clamp(0.0, 1.0),
      waypoint: _parsePoint(raw['waypoint'], bounds: bounds),
    );
  }

  static Offset _migrateWalker(Offset point) {
    if (const Rect.fromLTRB(108, 3, 125, 12).contains(point)) {
      return DrivePlace.garage.point;
    }
    if (point.dx >= DriveMap.railwayStart && point.dx < DriveMap.hamadaStart) {
      return DriveDistrict.hamada.safePoint;
    }
    return point;
  }

  static DriveParked _migrateVehicle(DriveParked vehicle) {
    final point = vehicle.position;
    final at = const Rect.fromLTRB(108, 3, 125, 12).contains(point)
        ? DriveMap.garageSpawn
        : point.dx >= DriveMap.railwayStart && point.dx < DriveMap.hamadaStart
        ? Offset(DriveDistrict.hamada.safePoint.dx, point.dy.clamp(-5.3, 5.3))
        : point;
    return DriveParked(
      vehicle.kind,
      at,
      vehicle.yaw,
      headlights: vehicle.headlights,
    );
  }

  static DriveDistrict _migrateCheckpoint(
    Object? old,
    Offset source,
    Offset destination,
  ) {
    if (old == 'salam' || old == 'balad' || source.dx >= DriveMap.baladStart) {
      return DriveDistrict.balad;
    }
    return destination.dx >= DriveMap.hamadaStart
        ? DriveDistrict.hamada
        : DriveDistrict.salam;
  }
}

double? _finite(Object? input) =>
    input is num && input.isFinite ? input.toDouble() : null;
List<double> _encodePoint(Offset point) => [point.dx, point.dy];

Offset? _parsePoint(Object? raw, {Rect bounds = DriveMap.bounds}) {
  if (raw is! List || raw.length != 2) return null;
  final x = _finite(raw[0]);
  final z = _finite(raw[1]);
  return x != null && z != null && bounds.contains(Offset(x, z))
      ? Offset(x, z)
      : null;
}

enum DriveSound {
  footstep,
  shutter,
  workshop,
  dog,
  horn,
  railWarning,
  railJoint,
}

const futureLandmarks = [
  'محطة التل الكبير',
  'طابية عرابي',
  'بيت ثقافة التل الكبير',
  'مقابر الكومنولث',
];

const futureVillages = [
  'الظاهرية',
  'أبو عاشور',
  'الجزيرة الخضراء',
  'القصاصين القديمة',
  'الملاك / وادي الملاك',
];

class DriveBuilding {
  const DriveBuilding(
    this.area,
    this.height,
    this.style, {
    this.sign,
    this.nameStatus,
    this.visualStatus,
  });
  final Rect area;
  final double height;
  final int style;
  final String? sign, nameStatus, visualStatus;
}

class DriveMap {
  DriveMap({this.city}) : buildings = city == null ? _buildings() : const [];

  final CityBuilder? city;
  Rect get worldBounds => city?.data.bounds ?? bounds;
  // Accept positions from the wider v3 map on load. The game relocates
  // an out-of-town player or parked vehicle without dropping ownership.
  Rect get progressBounds => city?.data.sourceBounds ?? bounds;
  Offset constrain(Offset p, double radius) =>
      city?.clampPosition(p, radius) ?? p;
  Offset get shopPoint => city?.garage.point ?? DrivePlace.garage.point;
  Offset get vehicleSpawn => city?.garage.point ?? garageSpawn;
  double get spawnYaw => city?.start.yaw ?? math.pi / 2;
  double get vehicleSpawnYaw => city?.garage.yaw ?? spawnYaw;

  double propElevation(CityPlacement prop) => city!.elevation(prop.point);

  String locationName(Offset point, {double? currentY}) {
    final city = this.city;
    if (city == null) return district(point).label;
    final street = city.streetName(point, currentY: currentY);
    return street.isEmpty ? city.districtName(point) : street;
  }

  DriveProgress get initialProgress {
    final city = this.city;
    if (city == null) {
      return const DriveProgress(position: Offset(19, 9.35));
    }
    final vehicle = city.deliveryOffice?.vehicle ?? city.garage;
    return DriveProgress(
      position: city.start.point,
      yaw: city.start.yaw,
      deliveryOnFoot: true,
      owned: const {DriveVehicle.bicycle},
      vehicle: DriveParked(DriveVehicle.bicycle, vehicle.point, vehicle.yaw),
    );
  }

  static const bounds = Rect.fromLTRB(2, -37, 464, 38);
  static const mainRoad = Rect.fromLTRB(1, -6.4, 465, 6.4);
  static const litRoad = Rect.fromLTRB(185, 18, 281, 26);
  static const westTurn = Rect.fromLTRB(180, 2, 189, 26);
  static const eastTurn = Rect.fromLTRB(276, 2, 285, 26);
  static const garageParking = Rect.fromLTRB(32, 3, 49, 8.9);
  static const garageSpawn = Offset(39, 6.25);
  static const railwayStart = 55.0;
  static const canalStart = 82.0;
  static const hamadaStart = 145.0;
  static const baladStart = 181.0;
  static const hamadaOldMosque = DriveBuilding(
    Rect.fromLTRB(142, -29, 163, -13.2),
    5.45,
    5,
    sign: hamadaOldMosqueName,
    nameStatus: 'ownerConfirmed',
    visualStatus: 'unverifiedNeedsLocalReference',
  );
  static const railX = 68.0;
  static const railBed = Rect.fromLTRB(65, -41, 71, 42);
  static const crossingHalfWidth = 10.55;
  static const railStop = Rect.fromLTRB(
    63.6,
    -crossingHalfWidth,
    72.4,
    crossingHalfWidth,
  );
  static const bridgeStart = 93.0;
  static const bridgeEnd = 138.0;
  static const bridgeHalfWidth = 10.15;
  static const deckHeight = 2.65;
  static const canalLeft = 105.0;
  static const canalRight = 124.0;
  static const waterHeight = -2.22;
  static const canalWater = Rect.fromLTRB(canalLeft, -52, canalRight, 52);
  static const bridgeFootprint = Rect.fromLTRB(
    bridgeStart,
    -bridgeHalfWidth,
    bridgeEnd,
    bridgeHalfWidth,
  );
  static const closure = Rect.fromLTRB(207, -32, 265, 34);
  static const alley = Rect.fromLTRB(205, -22, 267, -15);
  static const trench = Rect.fromLTRB(225, -22, 233, -15);
  static const roadworks = Rect.fromLTRB(223, -4.8, 251, 4.8);
  static const plank = Rect.fromLTRB(224, -20, 234, -18.45);
  static const litPassage = Rect.fromLTRB(205, 16.3, 267, 27.8);
  static const gate = Rect.fromLTRB(229, 16.3, 231, 27.8);
  static const dog = Offset(246, -19.3);
  static const curbHeight = .17;
  static const finishWalk = Rect.fromLTRB(410, -27, 437, -8);
  static const workshopInterior = Rect.fromLTRB(420.45, -26.2, 426.0, -22.3);

  static const roads = [mainRoad, litRoad, westTurn, eastTurn, garageParking];
  static const parkedStreetVehicles = [
    (0, Offset(150.4, 5.56)),
    (3, Offset(162.5, -5.48)),
    (4, Offset(352.0, 5.52)),
  ];

  final List<DriveBuilding> buildings;
  List<(int, Offset)> get streetVehicles =>
      city == null ? parkedStreetVehicles : const [];

  DriveDistrict district(Offset point) => switch (point.dx) {
    < railwayStart => DriveDistrict.salam,
    < canalStart => DriveDistrict.railway,
    < hamadaStart => DriveDistrict.canal,
    < baladStart => DriveDistrict.hamada,
    _ => DriveDistrict.balad,
  };

  bool besideCanal(Offset point) =>
      city?.nearWater(point) ??
      (point.dx >= bridgeStart - 5 && point.dx <= bridgeEnd + 4);

  static double bridgeHeight(double x) {
    if (x <= bridgeStart || x >= bridgeEnd) return 0;
    final grade = math.min(
      (x - bridgeStart) / (canalLeft - bridgeStart),
      (bridgeEnd - x) / (bridgeEnd - canalRight),
    );
    return deckHeight * grade.clamp(0.0, 1.0);
  }

  bool connectorBlocks(Offset point, double radius) {
    final x = point.dx, z = point.dy.abs();
    if (x > railBed.left - radius &&
        x < railBed.right + radius &&
        z > crossingHalfWidth - radius) {
      return true;
    }
    if (x > canalLeft - radius &&
        x < canalRight + radius &&
        z > bridgeHalfWidth - radius) {
      return true;
    }
    return bridgeHeight(x) > .14 &&
        z < bridgeHalfWidth + radius &&
        z > bridgeHalfWidth - radius;
  }

  bool onRoad(Offset point) => city != null
      ? city!.roadAt(point) != null
      : roads.any((rect) => rect.contains(point));

  bool drivable(Offset point, double radius, {double? currentY}) {
    if (city case final data?) {
      final clearance = math.min(.55, radius);
      final road = data.roadAt(point, margin: -clearance, currentY: currentY);
      final supported =
          road != null &&
          (currentY == null || (road.heightAt(point) - currentY).abs() <= .65);
      final nearGround =
          currentY == null || (currentY - citySidewalkHeight).abs() <= .65;
      return (supported || nearGround && data.supportsCurb(point, clearance)) &&
          !data.blocked(point, radius, currentY: currentY);
    }
    return onRoad(point) &&
        !finishWalk.contains(point) &&
        !alley.contains(point) &&
        !connectorBlocks(point, radius) &&
        !buildings.any(
          (building) => building.area.inflate(radius).contains(point),
        );
  }

  bool solid(Offset point, double radius, {double? currentY}) =>
      city?.blocked(point, radius, currentY: currentY) ??
      (!bounds.contains(point) ||
          connectorBlocks(point, radius) ||
          parkedStreetVehicles.any((entry) {
            final (style, at) = entry;
            final body = Rect.fromCenter(
              center: at,
              width: style == 0 ? 3.75 : 2.06,
              height: style == 0 ? 1.40 : .90,
            );
            return body.inflate(radius).contains(point);
          }) ||
          buildings.any(
            (building) => building.area.inflate(radius).contains(point),
          ));

  double elevation(Offset point, {bool driving = false, double? currentY}) {
    if (city case final data?) {
      return data.elevation(point, driving: driving, currentY: currentY);
    }
    if (plank.contains(point)) return .19;
    if (finishWalk.contains(point)) {
      return curbHeight + ((-point.dy - 9) / 9).clamp(0.0, 1.0) * .40;
    }
    final deck = point.dy.abs() <= bridgeHalfWidth
        ? bridgeHeight(point.dx)
        : 0.0;
    return deck + (driving || onRoad(point) ? 0 : curbHeight);
  }

  bool cameraBlocked(Offset point, double elevation) =>
      city?.cameraBlocked(point, elevation) ??
      buildings.any(
        (building) =>
            elevation < building.height + .25 &&
            building.area.inflate(.28).contains(point),
      );

  static List<DriveBuilding> _buildings() {
    const landmarks = <DriveBuilding>[
      DriveBuilding(
        Rect.fromLTRB(11, 13.3, 31, 22),
        5.8,
        1,
        sign: deliveryOfficeName,
      ),
      DriveBuilding(
        Rect.fromLTRB(29, -23, 51, -13),
        5.2,
        2,
        sign: 'طلبات التوصيل',
      ),
      DriveBuilding(
        Rect.fromLTRB(166, -23, 180, -13.2),
        5.1,
        3,
        sign: 'فرن الحارة',
      ),
      hamadaOldMosque,
      DriveBuilding(
        Rect.fromLTRB(33, 12.7, 51, 23.5),
        6,
        4,
        sign: 'معرض وورشة مركبات التل الكبير',
      ),
      DriveBuilding(
        Rect.fromLTRB(165, 13.2, 177, 22),
        5.9,
        1,
        sign: 'محل الأدوات',
      ),
      DriveBuilding(
        Rect.fromLTRB(325, 13.2, 341, 24),
        5.3,
        2,
        sign: 'الصيدلية',
      ),
      DriveBuilding(
        Rect.fromLTRB(366, 13.6, 386, 24),
        5.9,
        3,
        sign: 'مخزن الحي',
      ),
      DriveBuilding(Rect.fromLTRB(415, -28, 420, -19.5), 5.8, 4),
      DriveBuilding(Rect.fromLTRB(426.45, -28, 435, -19.5), 5.8, 4),
      DriveBuilding(Rect.fromLTRB(420, -28, 426.45, -26.6), 3.7, 4),
    ];
    final result = <DriveBuilding>[...landmarks];
    for (var i = 0; i < 23; i++) {
      final x = 4.0 + i * 20;
      final front = 13.1 + (i % 3) * 1.2;
      final width = 13.2 + (i % 4) * .85;
      for (final side in [-1, 1]) {
        final back = front + 8 + (i % 3);
        final area = Rect.fromLTRB(
          x,
          side < 0 ? -back : front,
          x + width,
          side < 0 ? -front : back,
        );
        if (area.overlaps(closure.inflate(2)) ||
            area.overlaps(railBed.inflate(5)) ||
            area.overlaps(Rect.fromLTRB(98, -40, 132, 41)) ||
            (side > 0 && roads.any((road) => road.inflate(2).overlaps(area))) ||
            area.overlaps(finishWalk.inflate(2)) ||
            landmarks.any(
              (building) => building.area.inflate(2).overlaps(area),
            )) {
          continue;
        }
        result.add(
          DriveBuilding(area, 6.3 + (i * 19 % 10) * .82, (i + side) % 5),
        );
      }
    }
    return result;
  }
}

class Flashlight {
  static const drainPerSecond = .5;
  double battery = 100;
  bool isOn = false;

  void toggle() => isOn = !isOn && battery > 0;

  void advance(double seconds) {
    if (!isOn) return;
    battery = math.max(0, battery - seconds * drainPerSecond);
    if (battery <= 1e-9) {
      battery = 0;
      isOn = false;
    }
  }

  void restore(double percentage) {
    battery = percentage;
    isOn = false;
  }
}
