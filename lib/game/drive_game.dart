import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' hide TextStyle;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show TextPainter, TextSpan, TextStyle;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart' as fw;
import 'package:thermion_flutter/thermion_flutter.dart' as th;
import 'package:vector_math/vector_math.dart' show Matrix4, Quaternion, Vector3;
import 'package:vector_math/vector_math_64.dart' as vm;

import '../world/city_builder.dart';
import '../world/city_map_loader.dart';
import 'control_settings.dart';
import 'drive_world.dart';

part 'drive_rendering.dart';
part 'drive_actors.dart';
part 'drive_native_actors.dart';
part 'drive_parcel_pose.dart';
part 'drive_vehicles.dart';
part 'drive_cockpit_hands.dart';
part 'drive_materials.dart';
part 'drive_character_assets.dart';
part 'drive_scenery.dart';
part 'drive_connectors.dart';
part 'drive_model_catalog.dart';
part 'drive_world_models.dart';
part 'drive_city_scene.dart';
part 'drive_thermion.dart';
part 'drive_native_terrain.dart';

enum DriveFeedback { interaction, collision }

typedef DriveDeliveryView = ({
  DeliveryRoute route,
  DeliveryCargo cargo,
  int packages,
  int distance,
  int bearing,
  int? seconds,
  int reward,
  int speedBonus,
  bool vip,
});

typedef DriveView = ({
  DrivePanel panel,
  DriveDistrict district,
  DriveDistrict checkpoint,
  bool nearCanal,
  DriveMission mission,
  DriveRoute? route,
  DriveVehicle? vehicle,
  DriveCamera camera,
  bool mounted,
  bool headlights,
  bool flashlight,
  int battery,
  int money,
  int gold,
  int goldReward,
  int stamina,
  bool mountNearby,
  int cargo,
  int reward,
  int speed,
  int inputRevision,
  DrivePlace? action,
  DrivePlace? destination,
  String message,
  String location,
  String? goal,
  DriveDeliveryView? delivery,
});

class DrivingGame {
  DrivingGame({
    DriveProgress? progress,
    ControlLayoutConfig settings = const ControlLayoutConfig.defaults(),
    this.onSave,
    this.onSound,
    this.onFeedback,
    this.freeDrive = false,
    CityBuilder? city,
  }) : map = DriveMap(city: city) {
    _settings = settings;
    final saved = DriveProgress.decode(
      (progress ?? map.initialProgress).encode(),
      bounds: map.progressBounds,
    );
    _inventory =
        saved.inventory ??
        PlayerInventory(
          cash: saved.money,
          vehicles: saved.owned,
          equippedVehicle: saved.vehicle?.kind,
        );
    _stamina = saved.stamina;
    _winded = _stamina < DeliveryEconomy.sprintRecoveryThreshold;
    _vehicle = saved.vehicle;
    if (_inventory.equippedVehicle case final kind? when _vehicle == null) {
      _vehicle = DriveParked(kind, map.vehicleSpawn, map.vehicleSpawnYaw);
    }
    _mounted = saved.mounted;
    _position = saved.position;
    _surfaceY = city?.elevation(_position, currentY: saved.surfaceY);
    _yaw = _angle(saved.yaw);
    _light.restore(saved.battery);
    elapsed = saved.elapsed;
    _checkpoint = saved.checkpoint;
    _mission = saved.mission;
    _route = saved.route;
    _breaker = saved.breakerOn;
    _helperPaid = saved.helperPaid;
    _hamadaHelped = saved.hamadaHelped;
    _foundSign = saved.foundSign;
    _order = saved.order;
    _orderStop = saved.stop;
    _cityJob = saved.cityJob;
    if (!_access(_position, _mounted, _radius)) {
      _mounted = false;
      _position = city?.start.point ?? _checkpoint.safePoint;
      _surfaceY = city?.elevation(_position);
      _yaw = map.spawnYaw;
    }
    if (_vehicle case final parked?) {
      if (!_access(
        parked.position,
        true,
        parked.kind.radius,
        currentY: parked.surfaceY ?? map.elevation(parked.position),
      )) {
        _vehicle = DriveParked(
          parked.kind,
          map.vehicleSpawn,
          map.vehicleSpawnYaw,
          headlights: parked.headlights,
          surfaceY: city?.elevation(map.vehicleSpawn) ?? 0,
        );
        _mounted = false;
      }
    }
    _restoreCityDelivery(saved);
    _nextSave = elapsed + 6;
    _camera.snap();
    cityPosition = ValueNotifier(_position);
    mapPose = ValueNotifier((position: _position, yaw: _yaw));
    waypoint = ValueNotifier(saved.waypoint);
    panels = ValueNotifier(_panel);
    view = ValueNotifier(_view());
  }

  final void Function(DriveProgress)? onSave;
  final void Function(DriveSound)? onSound;
  final void Function(DriveFeedback)? onFeedback;
  final bool freeDrive;
  late ControlLayoutConfig _settings;
  final DriveMap map;
  CityBuilder? get city => map.city;
  late final ValueNotifier<Offset> cityPosition;
  final _light = Flashlight();
  late final ValueNotifier<({Offset position, double yaw})> mapPose;
  late final ValueNotifier<Offset?> waypoint;
  late final ValueNotifier<DrivePanel> panels;
  late PlayerInventory _inventory;
  PlayerInventory get inventory => _inventory;
  late double _stamina;
  late bool _winded;
  bool get _hasSneakers => inventory.equippedGear.contains(ShopItem.sneakers);
  bool get hasVipContracts =>
      city != null &&
      !freeDrive &&
      inventory.equippedGear.contains(ShopItem.gps);
  bool get canSelectVipContract =>
      hasVipContracts && _mission != DriveMission.carrying;
  double get _deliveryMultiplier => inventory.outfit == ShopItem.thermal
      ? DeliveryEconomy.thermalMultiplier
      : 1;
  late final goldCrates = _createGoldCrates();
  final _held = <Object, DriveInput>{};
  final _sticks = <Object, Offset>{};
  late final _traffic = city == null
      ? _createTraffic()
      : _createCityTraffic(city!);
  final _railway = _RailCrossing();
  late final _DriveCameraRig _camera = _DriveCameraRig(this);
  _DriveScenery? _scene;
  late final _PackActors _actors = _PackActors(this);
  late final _WorldModels _worldModels = _WorldModels(this);

  Listenable get worldModelChanges => _worldModels.changes;

  /// A submitted native frame invalidates the landscape through worldModelChanges.
  bool get hasNativeFrame => _models?.ready ?? false;

  void coverWorld(bool covered) => _models?.cover(covered);

  Future<void> prepareWorldModels() => _worldModels.loaded;

  Future<void> prepareTerrain() async {
    if (_scene != null || _closed) return;
    final scene = _scene = _DriveScenery(this, preload: true);
    await scene.prepareTerrain();
  }

  void prepareInitialView() {
    _camera.snap();
    _models?.stageFrame();
    _worldModels.changes.value++;
  }

  /// Warms the same character bundle used by the display on this platform.
  Future<void> prepareCharacterModels() => _actors.loaded;
  late final ValueNotifier<DriveView> view;
  late Offset _position;
  double? _surfaceY;
  double get groundY =>
      _surfaceY ?? map.elevation(_position, driving: _mounted);

  void _moveTo(Offset next) {
    _surfaceY = city?.elevation(next, currentY: _surfaceY);
    _position = next;
  }

  late double _yaw, _nextSave;
  late DriveDistrict _checkpoint;
  late DriveMission _mission;
  late int _orderStop, _cityJob;
  CityDeliveryPlan? _deliveryPlan;
  double? _deliverySeconds;
  bool _deliveryOnFoot = false, _legacyCityDelivery = false;
  late bool _mounted, _breaker, _helperPaid, _hamadaHelped, _foundSign;
  DriveParked? _vehicle;
  DriveRoute? _route;
  DriveOrder? _order;
  DrivePanel _panel = DrivePanel.playing;
  bool shopOpenedAtGarage = false;
  DriveCamera _cameraMode = DriveCamera.chase;
  int _inputRevision = 0;
  bool _walking = false, _closed = false;
  bool _deliveryDialogue = false;
  double _poseClock = 0, _gestureTime = 0;
  bool _gestureParcel = false;
  double elapsed = 0, _speed = 0, _steer = 0, _wheelSpin = 0, _stride = 0;
  double _messageUntil = 0,
      _hornAt = 0,
      _bumpAt = 0,
      _barkAt = 0,
      _distractedUntil = 0;
  double _railBellAt = 0, _railJointAt = 0;
  int _lastReward = 0, _lastGoldReward = 0;
  String _message = '';

  DrivePanel get panel => _panel;
  DriveMission get mission => _mission;
  DriveDistrict get district => map.district(_position);
  DriveDistrict get checkpoint => _checkpoint;
  DriveRailPhase get railwayPhase => _railway.phase;
  bool get nearCanal => map.besideCanal(position);
  bool get nearVehicle => switch (_vehicle) {
    final parked? =>
      (parked.position - position).distanceSquared <= 3.6 * 3.6 &&
          (city == null ||
              (groundY -
                          map.elevation(
                            parked.position,
                            currentY: parked.surfaceY,
                          ))
                      .abs() <=
                  .65),
    null => false,
  };
  DriveCamera get cameraMode => _cameraMode;
  Offset get position => _position;
  DriveParked? get vehicle => _vehicle;
  DriveOrder? get order => _order;
  DriveRoute? get route => _route;
  bool get isDriving => _mounted;
  bool get _braking => _mounted && _held.containsValue(DriveInput.down);
  bool get breakerOn => _breaker;
  bool get flashlightOn => _light.isOn;
  bool get headlights => _vehicle?.headlights ?? false;
  bool get walking => _walking;
  double get walkStride => _stride;
  double get yaw => _yaw;
  double get speed => _speed;
  double get wheelSpin => _wheelSpin;
  double get steer => _steer;
  double get cameraYaw => _camera.lookYaw;
  int get inputRevision => _inputRevision;
  GraphicsQuality get _graphicsQuality => _settings.graphicsQuality;
  bool get highGraphics => _graphicsQuality == GraphicsQuality.high;
  double get battery => _light.battery;
  int get money => inventory.cash;
  int get gold => inventory.gold;
  double get stamina => _stamina;
  double get _radius => _mounted ? _vehicle!.kind.radius : .32;
  int get cargo {
    if (freeDrive) return 0;
    if (_deliveryPlan case final plan? when _mission == DriveMission.carrying) {
      return plan.packages;
    }
    return _order == null
        ? (_mission == DriveMission.carrying ? 1 : 0)
        : _order!.capacity - _orderStop;
  }

  bool owns(DriveVehicle kind) => inventory.vehicles.contains(kind);

  DriveProgress get progress => DriveProgress(
    money: money,
    owned: inventory.vehicles,
    vehicle: _vehicle,
    mounted: _mounted,
    position: _position,
    yaw: _yaw,
    battery: battery,
    elapsed: elapsed,
    mission: _mission,
    checkpoint: _checkpoint,
    route: _route,
    breakerOn: _breaker,
    helperPaid: _helperPaid,
    hamadaHelped: _hamadaHelped,
    foundSign: _foundSign,
    order: _order,
    stop: _orderStop,
    cityJob: _cityJob,
    cityDelivery: _deliveryPlan,
    deliverySeconds: _deliverySeconds,
    deliveryOnFoot: _deliveryOnFoot,
    surfaceY: _surfaceY,
    inventory: inventory,
    stamina: stamina,
    waypoint: waypoint.value,
  );

  DeliveryTier get deliveryTier => _deliveryOnFoot
      ? DeliveryTier.onFoot
      : _vehicle?.kind.deliveryTier ?? DeliveryTier.onFoot;
  CityDeliveryPlan? get cityDelivery => freeDrive ? null : _deliveryPlan;

  List<Offset> get deliveryRoadPath {
    final target = cityDestination;
    if (target == null) return const [];
    return city!.navigation.route(
      position,
      target.roadPoint,
      currentY: groundY,
    );
  }

  CityStop? get cityDestination {
    if (freeDrive || city == null) return null;
    final carrying = _mission == DriveMission.carrying;
    if (_deliveryPlan case final plan?) {
      return city!
          .deliverySite(carrying ? plan.dropOffId : plan.pickupId)
          ?.stop;
    }
    return _legacyCityDelivery
        ? city!.stopAt(_cityJob + (carrying ? 1 : 0))
        : null;
  }

  void _restoreCityDelivery(DriveProgress saved) {
    final city = this.city;
    if (city == null) return;
    _deliveryOnFoot = saved.deliveryOnFoot;
    if (saved.cityDelivery case final plan?
        when city.deliverySite(plan.pickupId)?.kind == plan.route.origin &&
            city.deliverySite(plan.dropOffId)?.kind == plan.route.destination &&
            (_mission == DriveMission.carrying || plan.tier == deliveryTier)) {
      _deliveryPlan = plan;
      if (_mission == DriveMission.carrying) {
        final time = plan.config.timeLimit?.inSeconds.toDouble();
        if (time != null) {
          _deliverySeconds = (saved.deliverySeconds ?? time).clamp(0, time);
        }
      } else {
        _mission = DriveMission.pickup;
      }
      return;
    }
    // A parcel collected before storefront jobs shipped keeps its original stop.
    _legacyCityDelivery =
        saved.cityDelivery == null && _mission == DriveMission.carrying;
    if (!_legacyCityDelivery && !freeDrive) _offerCityDelivery();
  }

  void _offerCityDelivery({int offset = 0, bool vip = false}) {
    final city = this.city;
    if (freeDrive || city == null) return;
    _mission = DriveMission.pickup;
    _legacyCityDelivery = false;
    _deliverySeconds = null;
    _deliveryPlan = CityDeliveryPlan.generate(
      city,
      deliveryTier,
      position,
      _cityJob + offset,
      vip: vip && hasVipContracts,
    );
  }

  void _changeDeliveryTier({required bool onFoot}) {
    if (city == null) return;
    _deliveryOnFoot = onFoot;
    if (_mission != DriveMission.carrying &&
        _deliveryPlan?.tier != deliveryTier) {
      _offerCityDelivery(vip: _deliveryPlan?.vip ?? false);
    }
  }

  void selectOnFootDelivery() {
    if (city == null || _mounted || _panel != DrivePanel.shop) return;
    _changeDeliveryTier(onFoot: true);
    _notice('تم اختيار التوصيل على الأقدام.');
    save();
  }

  void selectVipContract() {
    if (_panel != DrivePanel.shop || !canSelectVipContract) return;
    _offerCityDelivery(vip: true);
    _notice('تم اختيار عقد VIP. هتلاقي نقطة الاستلام على الخريطة.');
    save();
  }

  DriveDeliveryView? _deliveryView() {
    final plan = cityDelivery, target = cityDestination;
    if (plan == null || target == null) return null;
    final delta = target.point - position;
    final bearing = _angle(math.atan2(delta.dx, delta.dy) - cameraYaw);
    return (
      route: plan.route,
      cargo: plan.cargo,
      packages: plan.packages,
      distance: (delta.distance / city!.data.coordinateScale).round(),
      bearing: (bearing / (math.pi / 12)).round(),
      seconds: _deliverySeconds?.ceil() ?? plan.config.timeLimit?.inSeconds,
      reward: (plan.reward * _deliveryMultiplier).round(),
      speedBonus: (plan.config.speedBonus * _deliveryMultiplier).round(),
      vip: plan.vip,
    );
  }

  DrivePlace? get destination {
    if (freeDrive || city != null) return null;
    if (_order case final active?) return active.stops[_orderStop];
    if (_mission == DriveMission.pickup) return DrivePlace.pickup;
    if (_mission == DriveMission.delivered) return DrivePlace.orders;
    if (_route == null && _position.dx < DriveMap.closure.right) {
      return switch (_position.dx) {
        < 71 => DrivePlace.railway,
        < DriveMap.bridgeEnd => DrivePlace.bridge,
        < DriveMap.hamadaStart => DrivePlace.hamada,
        _ => DrivePlace.fork,
      };
    }
    if (_route == DriveRoute.lit &&
        !_breaker &&
        _position.dx < DriveMap.closure.right) {
      return DrivePlace.breaker;
    }
    return _foundSign ? DrivePlace.delivery : DrivePlace.sign;
  }

  void paintVehiclePreview(Canvas canvas, Size size, DriveVehicle kind) {
    if (_closed || size.isEmpty) return;
    (_scene ??= _DriveScenery(this)).paintVehiclePreview(canvas, size, kind);
  }

  _ThermionDriveScene? _models;

  void paintScene(Canvas canvas, Size size) {
    if (_closed || size.isEmpty) return;
    final scene = _scene ??= _DriveScenery(this);
    scene.draw(canvas, size);
  }

  void press(DriveInput input, Object source) {
    if (_closed) return;
    if (input.index > DriveInput.jog.index) {
      tap(input);
    } else if (_simulating) {
      _held[source] = input;
    }
  }

  void release(Object source) {
    _held.remove(source);
    _sticks.remove(source);
  }

  void setStick(Object source, Offset value) {
    if (_closed ||
        _panel != DrivePanel.playing ||
        !value.dx.isFinite ||
        !value.dy.isFinite) {
      return;
    }
    _sticks[source] = value.distance > 1 ? value / value.distance : value;
  }

  Offset get _stick =>
      _sticks.values.fold(Offset.zero, (sum, value) => sum + value);

  void applySettings(ControlLayoutConfig settings) {
    final remapped =
        settings.steeringMode != _settings.steeringMode ||
        settings.handedness != _settings.handedness;
    _settings = settings;
    if (remapped) cancelInput();
  }

  void orbit(Offset drag) {
    if (!_closed &&
        _panel == DrivePanel.playing &&
        drag.dx.isFinite &&
        drag.dy.isFinite) {
      _camera.orbit(drag * _settings.cameraSensitivity);
    }
  }

  void clearInput() {
    _held.clear();
    _sticks.clear();
    _walking = false;

    _steer = 0;
    _inputRevision++;
    _camera.clearPendingOrbit();
  }

  void cancelInput() {
    if (_closed) return;
    clearInput();
    _speed = 0;
    _publish();
  }

  void suspend() {
    if (_closed) return;
    if (_simulating) {
      _open(DrivePanel.paused);
    } else {
      cancelInput();
      save();
    }
  }

  void save() => onSave?.call(progress);

  void recoverCheckpoint() {
    if (_panel != DrivePanel.paused) return;
    final point = _checkpoint.safePoint;
    final city = this.city;
    final lane = city?.deliveryOffice?.vehicle ?? city?.garage;
    _position = _mounted
        ? lane?.point ?? Offset(point.dx, 4.9)
        : city?.start.point ?? point;
    _surfaceY = city?.elevation(_position);
    _yaw = _mounted ? lane?.yaw ?? map.spawnYaw : map.spawnYaw;
    _speed = 0;
    if (_mounted) {
      _vehicle = DriveParked(
        _vehicle!.kind,
        _position,
        _yaw,
        headlights: headlights,
        surfaceY: _surfaceY,
      );
    }
    _camera.snap();
    resume();
    save();
  }

  void tap(DriveInput input) {
    if (_closed) return;
    if (_panel != DrivePanel.playing) {
      if (_panel == DrivePanel.dialogue &&
          (input == DriveInput.interact || input == DriveInput.pause)) {
        closeDialogue();
      } else if (input == DriveInput.pause ||
          input == DriveInput.map && _panel == DrivePanel.map) {
        resume();
      }
      return;
    }
    switch (input) {
      case DriveInput.interact:
        _interact();
      case DriveInput.mount:
        _toggleMount();
      case DriveInput.flashlight:
        if (!_mounted) {
          _light.toggle();
          if (battery <= 0) {
            _hint('بطارية الكشاف خلصت. قرّب من اليافطة عشان تقراها.');
          }
        }
      case DriveInput.headlight:
        final parked = _vehicle;
        if (_mounted && parked != null && parked.kind.motorized) {
          _vehicle = DriveParked(
            parked.kind,
            _position,
            _yaw,
            headlights: !parked.headlights,
            surfaceY: _surfaceY,
          );
          save();
        }
      case DriveInput.horn:
        if (_mounted && _vehicle!.kind.motorized && elapsed >= _hornAt) {
          _hornAt = elapsed + .8;
          onSound?.call(DriveSound.horn);
        }
      case DriveInput.camera:
        _cameraMode = _cameraMode == DriveCamera.chase
            ? DriveCamera.firstPerson
            : DriveCamera.chase;
        _camera.snap(resetLook: false);
      case DriveInput.map:
        _open(DrivePanel.map);
      case DriveInput.pause:
        _open(DrivePanel.paused);
      default:
        break;
    }
    _publish();
  }

  void resume() {
    if (_closed || _panel == DrivePanel.playing) return;
    _panel = DrivePanel.playing;
    _lastReward = 0;
    _lastGoldReward = 0;
    _deliveryDialogue = false;
    _message = '';
    _publish();
  }

  void chooseRoute(DriveRoute route) {
    if (_panel != DrivePanel.routes) return;
    _route = route;
    resume();
    _hint(
      route == DriveRoute.alley
          ? 'الممر ناحية شمال الشارع. لو سايق، اركن قبل المدخل وكمّل على رجلك.'
          : 'عدّي من الشارع الجانبي على يمين الطريق. لو البوابة مقفولة، شغّل مفتاح الكهربا.',
    );
    save();
    _publish();
  }

  void openShop() {
    if (_closed || _panel != DrivePanel.playing) return;
    shopOpenedAtGarage = false;
    _open(DrivePanel.shop);
  }

  bool shopItem(ShopItem item) {
    if (_panel != DrivePanel.shop) return false;
    if (item.consumable || !inventory.ownedItems.contains(item)) {
      final paid = inventory.spend(item.price);
      if (paid == null) return _insufficientFunds(item.price);
      _inventory = item.consumable
          ? paid.copyWith(energyDrinks: paid.energyDrinks + 1)
          : paid.copyWith(ownedItems: {...paid.ownedItems, item});
    }
    if (item.isOutfit) {
      _inventory = inventory.copyWith(outfit: item);
      _models?.stageFrame();
      _worldModels.changes.value++;
    } else if (!item.consumable) {
      _inventory = inventory.copyWith(
        equippedGear: {...inventory.equippedGear, item},
      );
    }
    _notice(
      item.consumable ? 'اتضاف مشروب طاقة للشنطة.' : 'تم تجهيز ${item.label}.',
    );
    save();
    return true;
  }

  bool useEnergyDrink() {
    if (_panel != DrivePanel.shop ||
        inventory.energyDrinks == 0 ||
        stamina >= 1) {
      return false;
    }
    _inventory = inventory.copyWith(energyDrinks: inventory.energyDrinks - 1);
    _stamina = 1;
    _winded = false;
    _notice('طاقة الجري اتمَلَت.');
    save();
    return true;
  }

  bool _insufficientFunds(ShopPrice price) {
    _notice('رصيد ${price.currency.label} مش كفاية.');
    return false;
  }

  bool selectVehicle(
    DriveVehicle kind, {
    ShopCurrency currency = ShopCurrency.cash,
  }) {
    if (_panel != DrivePanel.shop) return false;
    if (_mounted) {
      _notice('اركن وانزل الأول عشان تبدّل المركبة.');
      return false;
    }
    final carried = _mission == DriveMission.carrying
        ? _deliveryPlan?.packages
        : null;
    if ((carried ?? cargo) > kind.capacity) {
      _notice('المركبة دي أصغر من الحمولة الحالية.');
      return false;
    }
    if (!owns(kind)) {
      final price = vehicleShopPrices(kind)
          .where((price) => price.currency == currency)
          .firstOrNull;
      if (price == null) return false;
      final paid = inventory.spend(price);
      if (paid == null) return _insufficientFunds(price);
      _inventory = paid.copyWith(vehicles: {...paid.vehicles, kind});
    }
    _vehicle = DriveParked(kind, map.vehicleSpawn, map.vehicleSpawnYaw);
    _inventory = inventory.copyWith(equippedVehicle: kind);
    _changeDeliveryTier(onFoot: false);
    _notice('المركبة جاهزة عند رصيف المعرض. قرّب منها واضغط ركوب.');
    save();
    return true;
  }

  bool acceptOrder(DriveOrder order) {
    if (freeDrive) return false;
    if (_panel != DrivePanel.orders ||
        _mission != DriveMission.delivered ||
        _order != null ||
        order.capacity > (_vehicle?.kind.capacity ?? 1)) {
      _notice('خلّص المشوار الحالي أو جهّز مركبة تشيل الحمولة.');
      return false;
    }
    if (order.capacity > 1 && (_vehicle!.position - _position).distance > 14) {
      _notice('اركن المركبة جنب مكتب الطلبات عشان تحمّل الطرود.');
      return false;
    }
    _order = order;
    _orderStop = 0;
    resume();
    _hint('استلمت الطلب. العنوان الجاي ظاهر فوق وفي الخريطة.');
    save();
    _publish();
    return true;
  }

  void _toggleMount() {
    final parked = _vehicle;
    if (parked == null) {
      _hint(
        city == null
            ? 'تقدر تشتري مركبة من المعرض في الحمادة.'
            : 'تقدر تشتري مركبة عند نقطة البداية.',
      );
      return;
    }
    if (_mounted) {
      if (city == null &&
          DriveMap.railStop.inflate(_radius).contains(_position)) {
        _hint('عدّي المزلقان الأول، وبعدها اركن وانزل.');
        return;
      }
      if (_speed.abs() > .65) {
        _hint('وقّف المركبة قبل النزول.');
        return;
      }
      final right = _direction(_yaw + math.pi / 2) * (parked.kind.radius + .55);
      final curb = Offset(_position.dx, _position.dy < 0 ? -7.4 : 7.4);
      final choices = [
        if (city == null && (curb - _position).distance < 3) curb,
        _position + right,
        _position - right,
        _position - _direction(_yaw) * (parked.kind.radius + .65),
      ];
      for (final location in choices) {
        if (_access(location, false, .32)) {
          _mounted = false;
          _moveTo(location);
          _speed = 0;
          clearInput();
          _camera.snap();
          save();
          return;
        }
      }
      _hint('اركن جنب رصيف فيه مساحة للنزول.');
      return;
    }
    if (!nearVehicle) {
      _hint('قرّب من المركبة المركونة عشان تركب.');
      return;
    }
    if (!_access(parked.position, true, parked.kind.radius)) {
      _hint('الممر هنا ضيّق على المركبة.');
      return;
    }
    _position = parked.position;
    _surfaceY = city?.elevation(_position, currentY: parked.surfaceY);
    _yaw = parked.yaw;
    _mounted = true;
    _changeDeliveryTier(onFoot: false);
    _speed = 0;
    if (_light.isOn) _light.toggle();
    clearInput();
    _camera.snap();
    save();
  }

  bool get _simulating =>
      _panel == DrivePanel.playing || _panel == DrivePanel.map && city != null;

  void update(double dt) {
    if (_closed || !dt.isFinite || dt <= 0) return;
    final frame = math.min(dt, .10);
    if (_simulating || _gestureTime > 0) {
      _poseClock += frame;
      _gestureTime = math.max(0, _gestureTime - frame);
    }
    if (!_simulating) {
      _models?.stageFrame();
      return;
    }
    final steps = (frame / .025).ceil();
    final before = elapsed;
    for (var i = 0; i < steps && _simulating; i++) {
      final step = frame / steps;
      final lastX = _position.dx;
      elapsed += step;
      if (city == null) _railway.advance(step, occupied: _railOccupied);
      _light.advance(step);
      if (_mounted) {
        _drive(step);
        _advanceStamina(step, sprinting: false);
      } else {
        _walk(step);
      }
      _updateTraffic(step);
      if (city == null) _railAudio(lastX);
      _camera.update(step);
    }
    _advanceDeliveryTimer(elapsed - before);
    if (waypoint.value case final target?
        when (target - position).distanceSquared <= 25) {
      setWaypoint(null);
    }
    if (city == null && district.index > _checkpoint.index) {
      _checkpoint = district;
      _hint('وصلت إلى ${district.label}. نقطة الأمان اتحفظت.');
      save();
    }
    if (elapsed >= _nextSave) {
      _nextSave = elapsed + 6;
      save();
    }
    _publish();
    _models?.stageFrame();
  }

  void _advanceDeliveryTimer(double dt) {
    final remaining = _deliverySeconds;
    if (freeDrive || remaining == null) return;
    if (remaining > dt) {
      _deliverySeconds = remaining - dt;
      return;
    }
    _inventory = inventory.copyWith(streak: 0);
    _offerCityDelivery(offset: 1);
    _hint('وقت التوصيل خلص. الطلب الجديد ظاهر في الخريطة.');
    save();
  }

  double _axis(DriveInput yes, DriveInput no) =>
      (_held.containsValue(yes) ? 1.0 : 0.0) -
      (_held.containsValue(no) ? 1.0 : 0.0);

  void _walk(double dt) {
    final raw =
        Offset(
          _axis(DriveInput.right, DriveInput.left),
          _axis(DriveInput.up, DriveInput.down),
        ) +
        _stick;
    final moving = raw.distance > .10;
    _walking = false;
    if (!moving) {
      _speed = 0;
      _advanceStamina(dt, sprinting: false);
      return;
    }
    final input = raw.distance > 1 ? raw / raw.distance : raw;
    final look = _camera.lookYaw;
    final walk =
        _direction(look) * input.dy + _direction(look + math.pi / 2) * input.dx;
    final jogging = !_winded && _held.containsValue(DriveInput.jog);
    final footwear = _hasSneakers ? DeliveryEconomy.sneakerSpeed : 1.0;
    final delta = walk * ((jogging ? 5.1 : 3.2) * footwear * dt);
    final before = _position;
    final facing = math.atan2(walk.dx, walk.dy);
    _yaw = _angle(_yaw + _angle(facing - _yaw) * (1 - math.exp(-dt * 17)));
    for (final offset in [Offset(delta.dx, 0), Offset(0, delta.dy)]) {
      if (offset.distanceSquared == 0) continue;
      final next = map.constrain(_position + offset, .32);
      if (_access(next, false, .32, jogging: jogging, cue: true)) {
        _moveTo(next);
      }
    }
    final moved = (_position - before).distance;
    _walking = moved > .001;
    _advanceStamina(dt, sprinting: jogging && _walking);
    _speed = moved / dt;
    if (_walking) {
      final old = (_stride / math.pi).floor();
      _stride += moved * 5.8;
      if ((_stride / math.pi).floor() != old) {
        onSound?.call(DriveSound.footstep);
      }
    }
  }

  void _advanceStamina(double dt, {required bool sprinting}) {
    final rate = _hasSneakers ? DeliveryEconomy.sneakerDrain : 1.0;
    _stamina =
        (_stamina +
                (sprinting
                    ? -dt * rate / DeliveryEconomy.sprintSeconds
                    : dt / DeliveryEconomy.recoverySeconds))
            .clamp(0.0, 1.0);
    if (_stamina == 0) _winded = true;
    if (_stamina >= DeliveryEconomy.sprintRecoveryThreshold) _winded = false;
  }

  void _drive(double dt) {
    final parked = _vehicle!;
    final kind = parked.kind;
    final demand =
        ((_axis(DriveInput.right, DriveInput.left) + _stick.dx) *
                _settings.steeringSensitivity)
            .clamp(-1.0, 1.0)
            .toDouble();
    final gas =
        _held.containsValue(DriveInput.up) ||
        _held.containsValue(DriveInput.jog);
    if (_braking) {
      _speed = _speed > 0
          ? math.max(0, _speed - dt * 9.5)
          : math.max(
              -kind.topSpeed * .30,
              _speed - dt * kind.acceleration * .64,
            );
    } else if (gas) {
      _speed = math.min(kind.topSpeed, _speed + dt * kind.acceleration);
    } else {
      _speed = _approach(_speed, 0, dt * 1.6);
    }
    final steeringLimit = .56 / (1 + .94 * (_speed.abs() / kind.topSpeed));
    _steer = _ease(_steer, demand * steeringLimit, 1 - math.exp(-dt * 9));
    final turn = (_speed / kind.wheelbase) * math.tan(_steer) * dt;
    final nextYaw = _angle(_yaw + turn);
    final desired = _position + _direction(_yaw + turn / 2) * (_speed * dt);
    final next = map.constrain(desired, _radius);
    if (_access(next, true, _radius, cue: true)) {
      final rolled = (next - _position).distance * _speed.sign;
      _moveTo(next);
      _yaw = nextYaw;
      _wheelSpin = _angle(_wheelSpin + rolled / .33);
      if (next != desired) _speed = rolled / dt;
    } else {
      if (_speed.abs() > 1.8 && elapsed >= _bumpAt) {
        _bumpAt = elapsed + .95;
        _feedback(DriveFeedback.collision);
      }
      _speed *= .77;
    }
    _vehicle = DriveParked(
      kind,
      _position,
      _yaw,
      headlights: parked.headlights,
      surfaceY: _surfaceY,
    );
  }

  bool _access(
    Offset point,
    bool driving,
    double radius, {
    bool jogging = false,
    bool cue = false,
    double? currentY,
  }) {
    bool blocked(String text) {
      if (cue) _hint(text);
      return false;
    }

    final level = currentY ?? _surfaceY;
    if (city != null) {
      if (level != null &&
          (map.elevation(point, currentY: level) - level).abs() > .65) {
        return false;
      }
      if (driving && !map.drivable(point, radius, currentY: level)) {
        return blocked('خليك على الطريق.');
      }
      if (!driving && map.solid(point, radius, currentY: level)) return false;
      return _clearOfParkedVehicle(point, radius, driving);
    }
    if (map.solid(point, radius)) return false;
    if (railwayPhase == DriveRailPhase.passing &&
        DriveMap.railStop.inflate(radius).contains(point) &&
        !DriveMap.railStop.inflate(radius).contains(_position)) {
      return blocked('استنى القطر يعدّي والحاجز يفتح.');
    }
    final inWork =
        point.dx >= DriveMap.closure.left && point.dx < DriveMap.closure.right;
    if (inWork) {
      if (_route == null) {
        return blocked(
          'الطريق اللي قدّامك مقفول. ارجع للافتة وخد الطريق التاني.',
        );
      }
      if (_route == DriveRoute.alley &&
          (!DriveMap.alley.contains(point) || driving)) {
        return blocked(
          driving
              ? 'اركن وانزل. الممر ضيّق على المركبات.'
              : 'مدخل الممر المختصر ناحية البيوت على الشمال.',
        );
      }
      if (_route == DriveRoute.lit && !DriveMap.litPassage.contains(point)) {
        return blocked('لف من الشارع الجانبي ناحية اليمين.');
      }
      if (_route == DriveRoute.alley &&
          DriveMap.trench.contains(point) &&
          !DriveMap.plank.deflate(.15).contains(point)) {
        return blocked('خد اللوح الخشب اللي فوق الحفرة.');
      }
      if (_route == DriveRoute.lit &&
          !_breaker &&
          DriveMap.gate.contains(point)) {
        return blocked('ارجع لصندوق الكهربا عشان تفتح البوابة.');
      }
      if (_route == DriveRoute.alley &&
          jogging &&
          elapsed >= _distractedUntil &&
          (DriveMap.dog - point).distance < 6) {
        if (cue && elapsed >= _barkAt) {
          _barkAt = elapsed + 3.6;
          onSound?.call(DriveSound.dog);
        }
        return blocked('الكلب بينبح. سيب الجري وعدّي بالراحة.');
      }
    }
    if (driving && !map.drivable(point, radius)) {
      return blocked('خليك في الطريق، واركن عند الرصيف عشان تكمّل مشي.');
    }
    return _clearOfParkedVehicle(point, radius, driving);
  }

  bool _clearOfParkedVehicle(Offset point, double radius, bool driving) {
    if (_vehicle case final parked? when !driving && !_mounted) {
      if (city != null &&
          (groundY - map.elevation(parked.position, currentY: parked.surfaceY))
                  .abs() >
              .9) {
        return true;
      }
      final oldGap = (_position - parked.position).distance;
      final nextGap = (point - parked.position).distance;
      if (nextGap < parked.kind.radius + radius && nextGap < oldGap) {
        return false;
      }
    }
    return true;
  }

  void _interact() {
    final place = _nearPlace;
    if (place == null) return;
    if (place == DrivePlace.goldCrate) {
      final crate = _nearGoldCrate;
      if (crate == null) return;
      _inventory = inventory.copyWith(
        gold: gold + DeliveryEconomy.crateGold,
        collectedCrates: {...inventory.collectedCrates, crate.id},
      );
      _feedback(DriveFeedback.interaction);
      _hint('جمعت صندوق ذهب!');
      save();
      return;
    }
    if (city != null && place != DrivePlace.garage) {
      _interactCity();
      return;
    }
    if (_mounted && place != DrivePlace.fork && place != DrivePlace.sign) {
      _hint('اركن وانزل الأول عشان تقدر تتفاعل.');
      return;
    }
    _feedback(DriveFeedback.interaction);
    if (!_mounted && place != DrivePlace.hamadaOldMosquePlaque) {
      _gestureTime = .76;
      _gestureParcel = cargo > 0 || place == DrivePlace.pickup;
    }
    if (_order case final active? when place == active.stops[_orderStop]) {
      if (active.capacity > 1 &&
          (_vehicle!.position - _position).distance > 14) {
        _hint('المركبة اللي فيها باقي الطرود لازم تكون عند الرصيف القريب.');
        return;
      }
      _orderStop++;
      if (_orderStop == active.stops.length) {
        _order = null;
        _orderStop = 0;
        _pay(active.pay);
      } else {
        _say('الطرد اتسلّم. شوف العنوان الجاي في الخريطة.');
      }
      save();
      return;
    }
    switch (place) {
      case DrivePlace.pickup:
        if (_mission != DriveMission.pickup) return;
        _mission = DriveMission.carrying;
        onSound?.call(DriveSound.shutter);
        _say('آخر مشوار النهارده. قطع الغيار دي لازم توصل للورشة في تل البلد.');
      case DrivePlace.orders:
        if (_mission != DriveMission.delivered) {
          _say('خلّص طلب الورشة الأول، وبعدها تعالى استلم طلبات تانية.');
        } else {
          _open(DrivePanel.orders);
        }
      case DrivePlace.garage:
        shopOpenedAtGarage = true;
        _open(DrivePanel.shop);
      case DrivePlace.fork:
        _open(DrivePanel.routes);
      case DrivePlace.breaker:
        if (_breaker) return;
        _breaker = true;
        onSound?.call(DriveSound.shutter);
        _help('رجّعت الكهربا وفتحت بوابة الشارع الجانبي.');
      case DrivePlace.hamadaOldMosquePlaque:
        _say('${place.label}\nالحمادة · التل الكبير');
        return;
      case DrivePlace.hamadaTools:
        if (_hamadaHelped) return;
        _hamadaHelped = true;
        _addCash(30);
        _say('تسلم يا ابني. دي العدة اللي وقعت مني. ليك ٣٠ ج.م.');
      case DrivePlace.tools:
        if (_helperPaid) return;
        _help('ناولْت صاحب المحل العدة اللي وقعت منه.');
      case DrivePlace.plankSwitch:
        _distractedUntil = elapsed + 7;
        onSound?.call(DriveSound.shutter);
        _hint('صوت الصفيحة شتّت الكلب شوية. عدّي على مهلك.');
      case DrivePlace.sign:
        _foundSign = true;
        _say(
          'ورشة النور للكهرباء في تل البلد، عند رقم ١٨. اركن جنب الرصيف وادخل الورشة للأسطى محمود.',
        );
      case DrivePlace.delivery:
        if (_mission != DriveMission.carrying) return;
        if (!_foundSign) {
          _say('اقرأ يافطة رقم ١٨ عند مدخل الزقاق الأول.');
          return;
        }
        _mission = DriveMission.delivered;
        _rewardDelivery(150);
        _deliveryDialogue = true;
        onSound?.call(DriveSound.workshop);
        _say('تسلم إيدك. كنت مستني القطعة دي عشان أكمّل التصليح.');
      case DrivePlace.baker ||
          DrivePlace.hardware ||
          DrivePlace.pharmacy ||
          DrivePlace.stores ||
          DrivePlace.railway ||
          DrivePlace.bridge ||
          DrivePlace.goldCrate ||
          DrivePlace.hamada:
        break;
    }
    save();
  }

  void _help(String message) {
    if (!_helperPaid) {
      _addCash(30);
      _helperPaid = true;
      message = '$message ليك ٣٠ ج.م.';
    }
    _say(message);
  }

  void _addCash(int amount) =>
      _inventory = inventory.copyWith(cash: money + amount);

  void _rewardDelivery(int amount, {bool fast = false}) {
    final streak = inventory.streak + 1;
    _lastReward = (amount * _deliveryMultiplier).round();
    _lastGoldReward =
        (fast ? 1 : 0) + (streak % DeliveryEconomy.streakLength == 0 ? 1 : 0);
    _inventory = inventory.copyWith(
      cash: money + _lastReward,
      gold: gold + _lastGoldReward,
      streak: streak,
    );
  }

  void _pay(int amount, {bool fast = false}) {
    _rewardDelivery(amount, fast: fast);
    _message = 'طلب التوصيل اتسلّم.';
    _open(DrivePanel.results);
  }

  void _interactCity() {
    if (_mounted) {
      _hint('اركن وانزل عشان تسلّم أو تستلم الطلب.');
      return;
    }
    final plan = cityDelivery;
    if (plan == null && !_legacyCityDelivery) return;
    if (plan != null && plan.cargo.bulky) {
      final parked = _vehicle;
      if (parked == null ||
          parked.kind.capacity < plan.packages ||
          (parked.position - cityDestination!.point).distance >
              DeliveryTierConfig.loadingRange ||
          (map.elevation(parked.position, currentY: parked.surfaceY) - groundY)
                  .abs() >
              .65) {
        _hint('اركن مركبة تشيل الحمولة جنب منطقة التوصيل.');
        return;
      }
    }
    _feedback(DriveFeedback.interaction);
    _gestureTime = .76;
    _gestureParcel = true;
    if (_mission == DriveMission.carrying) {
      final int payout;
      var fast = false;
      if (plan == null) {
        final distance =
            (city!.stopAt(_cityJob).roadPoint -
                    city!.stopAt(_cityJob + 1).roadPoint)
                .distance;
        payout = (80 + distance / 8).clamp(80, 180).round();
      } else {
        final limit = plan.config.timeLimit?.inSeconds;
        fast =
            limit != null &&
            (_deliverySeconds ?? 0) >=
                limit * DeliveryEconomy.speedGoldThreshold;
        final bonus = limit == null
            ? 0
            : ((_deliverySeconds ?? 0) / limit * plan.config.speedBonus)
                  .round();
        payout = plan.reward + bonus;
      }
      _cityJob++;
      _offerCityDelivery();
      onSound?.call(DriveSound.workshop);
      _pay(payout, fast: fast);
    } else {
      _mission = DriveMission.carrying;
      _deliverySeconds = plan?.config.timeLimit?.inSeconds.toDouble();
      onSound?.call(DriveSound.shutter);
      _say('استلمت الطلب. سلّمه عند ${cityDestination!.name}.');
    }
    save();
  }

  DrivePlace? get _nearPlace {
    if (city != null || freeDrive) {
      final target = cityDestination;
      if (target != null &&
          _canReachStreet(
            _legacyCityDelivery ? target.roadPoint : target.point,
            _legacyCityDelivery ? 6 : CityDeliverySite.zoneRadius,
          )) {
        return _mission == DriveMission.carrying
            ? DrivePlace.delivery
            : DrivePlace.pickup;
      }
      if (_nearGoldCrate != null) return DrivePlace.goldCrate;
      return _canReachStreet(map.shopPoint, 8) ? DrivePlace.garage : null;
    }
    final candidates = <DrivePlace>[
      if (_mission == DriveMission.pickup) DrivePlace.pickup,
      DrivePlace.orders,
      DrivePlace.garage,
      DrivePlace.fork,
      if (!_hamadaHelped) DrivePlace.hamadaTools,
      if (!_mounted && district == DriveDistrict.hamada)
        DrivePlace.hamadaOldMosquePlaque,
      if (!_breaker) DrivePlace.breaker,
      if (_route == DriveRoute.alley) DrivePlace.plankSwitch,
      if (_route == DriveRoute.alley && !_helperPaid) DrivePlace.tools,
      if (!_foundSign) DrivePlace.sign,
      if (_mission == DriveMission.carrying &&
          !_mounted &&
          DriveMap.workshopInterior.contains(_position))
        DrivePlace.delivery,
      if (_order case final active?) active.stops[_orderStop],
    ];
    DrivePlace? result;
    var closest = double.infinity;
    for (final place in candidates) {
      final gap = (place.point - _position).distance;
      final range =
          place == DrivePlace.sign && (flashlightOn || isDriving && headlights)
          ? 9.5
          : 3.4;
      if (gap < closest && gap <= range) {
        closest = gap;
        result = place;
      }
    }
    return result;
  }

  List<({String id, Offset point})> _createGoldCrates() {
    final city = this.city;
    if (city == null) return const [];
    final sites =
        city.deliverySites
            .where((site) => site.kind == CityDeliverySiteKind.shop)
            .toList()
          ..sort(
            (a, b) => (a.stop.point - city.start.point).distanceSquared
                .compareTo((b.stop.point - city.start.point).distanceSquared),
          );
    final crates = <({String id, Offset point})>[];
    for (final site in sites) {
      final point = site.stop.point;
      if ((point - city.start.point).distanceSquared < 35 * 35 ||
          crates.any(
            (crate) => (crate.point - point).distanceSquared < 175 * 175,
          )) {
        continue;
      }
      crates.add((id: site.id, point: point));
      if (crates.length == 14) break;
    }
    return List.unmodifiable(crates);
  }

  ({String id, Offset point})? get _nearGoldCrate => _mounted
      ? null
      : goldCrates
            .where(
              (crate) =>
                  !inventory.collectedCrates.contains(crate.id) &&
                  _canReachStreet(crate.point, 2.7),
            )
            .firstOrNull;

  void setWaypoint(Offset? target) {
    if (_closed ||
        target != null && (!target.dx.isFinite || !target.dy.isFinite)) {
      return;
    }
    final city = this.city;
    if (target != null && city != null && !city.data.bounds.contains(target)) {
      final pin = target;
      var distance = double.infinity;
      for (final road in city.spans) {
        if (road.line.layer != CityLayer.road) continue;
        final point = road.nearest(pin);
        final gap = (point - pin).distanceSquared;
        if (gap < distance) {
          distance = gap;
          target = point;
        }
      }
      target = map.constrain(target!, 1);
    }
    if (target == waypoint.value) return;
    waypoint.value = target;
    save();
  }

  bool _canReachStreet(Offset point, double radius) =>
      (point - _position).distanceSquared <= radius * radius &&
      (city == null ||
          (groundY - map.elevation(point, currentY: 0)).abs() <= .65);

  void _feedback(DriveFeedback event) {
    if (_settings.hapticsEnabled) onFeedback?.call(event);
  }

  void _say(String message) {
    _message = message;
    _open(DrivePanel.dialogue);
  }

  void closeDialogue() {
    if (_panel != DrivePanel.dialogue) return;
    if (_deliveryDialogue) {
      _deliveryDialogue = false;
      _open(DrivePanel.results);
    } else {
      resume();
    }
  }

  void _notice(String message) {
    _message = message;
    _publish();
  }

  void _hint(String message) {
    _message = message;
    _messageUntil = elapsed + 2.8;
  }

  void _open(DrivePanel panel) {
    clearInput();
    _speed = 0;
    _panel = panel;
    if (panel != DrivePanel.dialogue && panel != DrivePanel.results) {
      _message = '';
    }
    if (panel == DrivePanel.paused) save();
    _publish();
  }

  DriveView _view() => (
    panel: _panel,
    district: district,
    checkpoint: checkpoint,
    nearCanal: nearCanal,
    mission: _mission,
    route: _route,
    vehicle: _vehicle?.kind,
    camera: _cameraMode,
    mounted: _mounted,
    headlights: headlights,
    flashlight: flashlightOn,
    battery: battery.ceil(),
    money: money,
    gold: gold,
    goldReward: _lastGoldReward,
    stamina: (stamina * 100).round(),
    mountNearby: _mounted || nearVehicle,
    cargo: cargo,
    reward: _lastReward,
    speed: (_speed.abs() * 3.6).round(),
    inputRevision: _inputRevision,
    action: _panel == DrivePanel.playing ? _nearPlace : null,
    destination: destination,
    location: map.locationName(position, currentY: groundY),
    goal: cityDestination?.name ?? destination?.label,
    delivery: _deliveryView(),
    message: _panel == DrivePanel.playing && elapsed >= _messageUntil
        ? ''
        : _message,
  );

  void _publish() {
    if (_closed) return;
    if (panels.value != _panel) panels.value = _panel;
    if (city != null &&
        (cityPosition.value - position).distanceSquared >= .12) {
      cityPosition.value = position;
    }
    final pose = mapPose.value;
    if ((pose.position - position).distanceSquared >= .04 ||
        _angle(pose.yaw - yaw).abs() >= .035) {
      mapPose.value = (position: position, yaw: yaw);
    }
    final value = _view();
    if (view.value != value) view.value = value;
  }

  void disposeSession({bool saveProgress = true}) {
    if (_closed) return;
    if (saveProgress) save();
    _closed = true;
    clearInput();
    _scene?.dispose();
    _worldModels.dispose();
    view.dispose();
    cityPosition.dispose();
    mapPose.dispose();
    waypoint.dispose();
    panels.dispose();
  }

  bool get _railOccupied =>
      DriveMap.railStop.inflate(_radius).contains(_position) ||
      _traffic.any(
        (vehicle) =>
            !vehicle.detour &&
            DriveMap.railStop
                .inflate(vehicle.radius + .05)
                .contains(vehicle.position),
      );

  void _railAudio(double lastX) {
    final nearby = (_position.dx - DriveMap.railX).abs() < 29;
    if (nearby &&
        railwayPhase == DriveRailPhase.warning &&
        elapsed >= _railBellAt) {
      _railBellAt = elapsed + 1.55;
      onSound?.call(DriveSound.railWarning);
      if ((_position.dx - DriveMap.railX).abs() < 13) {
        _hint('المزلقان بينبّه. استنى ورا الحاجز.');
      }
    }
    if (elapsed < _railJointAt || lastX == _position.dx) return;
    for (final offset in [-.74, .74]) {
      final rail = DriveMap.railX + offset;
      if ((lastX < rail) != (_position.dx < rail)) {
        _railJointAt = elapsed + .12;
        onSound?.call(DriveSound.railJoint);
        break;
      }
    }
  }

  static const _trafficRange = 95.0;
  final _awakeCityTraffic = <_DriveTraffic>[];

  bool _trafficAwake(_DriveTraffic vehicle) =>
      !vehicle.realCity ||
      (_position - vehicle.position).distanceSquared <=
          _trafficRange * _trafficRange;

  void _updateTraffic(double dt) {
    final active = city == null ? _traffic : _awakeCityTraffic;
    if (city != null) {
      _awakeCityTraffic
        ..clear()
        ..addAll(_traffic.where(_trafficAwake));
    }
    final playerOnRoad = map.onRoad(_position);
    for (final vehicle in active) {
      if (!breakerOn && vehicle.detour) continue;
      final toPlayer = _position - vehicle.position;
      final distanceSquared = toPlayer.distanceSquared;
      final forward = _direction(vehicle.yaw);
      ({double x, bool eastbound})? stopLine;
      if (!vehicle.realCity &&
          !vehicle.detour &&
          railwayPhase != DriveRailPhase.open) {
        final westStop = DriveMap.railStop.left - vehicle.radius - .32;
        final eastStop = DriveMap.railStop.right + vehicle.radius + .32;
        if (forward.dx > .6 && vehicle.position.dx <= westStop) {
          stopLine = (x: westStop, eastbound: true);
        } else if (forward.dx < -.6 && vehicle.position.dx >= eastStop) {
          stopLine = (x: eastStop, eastbound: false);
        }
      }
      final railObstacle = stopLine == null
          ? double.infinity
          : (stopLine.x - vehicle.position.dx).abs() + 2.7;
      if (distanceSquared > 95 * 95) {
        vehicle.update(dt, railObstacle, stopLine: stopLine);
        continue;
      }

      final distance = math.sqrt(distanceSquared);
      final side = _direction(vehicle.yaw + math.pi / 2);
      final playerInLane =
          (vehicle.surfaceY - groundY).abs() < .9 &&
          playerOnRoad &&
          toPlayer.dot(forward) > 0 &&
          toPlayer.dot(side).abs() < 1.9;
      var obstacle = playerInLane ? distance : double.infinity;
      final signal =
          city?.redSignalDistance(vehicle.position, forward, elapsed) ??
          double.infinity;
      obstacle = math.min(obstacle, signal);
      for (final ahead in active) {
        if (identical(ahead, vehicle) || ahead.detour != vehicle.detour) {
          continue;
        }
        final difference = ahead.position - vehicle.position;
        final gap = difference.dot(forward);
        if (gap > 0 && gap < obstacle && difference.dot(side).abs() < 1.45) {
          obstacle = gap;
        }
      }
      vehicle.update(
        dt,
        math.min(obstacle, railObstacle),
        stopLine: stopLine,
        maxAdvance: math.max(0, signal - vehicle.radius - .4),
      );
      final sample = vehicle._elevationSample;
      if (sample == null ||
          (vehicle.position - sample).distanceSquared >= .25) {
        vehicle.surfaceY = map.elevation(
          vehicle.position,
          driving: true,
          currentY: vehicle.surfaceY,
        );
        vehicle._elevationSample = vehicle.position;
      }
      if (playerInLane &&
          distance < 9 &&
          vehicle.style != 2 &&
          elapsed >= _hornAt) {
        _hornAt = elapsed + 3.6;
        onSound?.call(DriveSound.horn);
      }
      if ((vehicle.surfaceY - groundY).abs() >= .9 ||
          !playerOnRoad ||
          distance > _radius + vehicle.radius ||
          elapsed < _bumpAt) {
        continue;
      }
      _bumpAt = elapsed + .95;
      _feedback(DriveFeedback.collision);
      _speed *= .26;
      final difference = _position - vehicle.position;
      final push = distance > .01
          ? difference / distance * .7
          : const Offset(0, .7);
      final next = _position + push;
      if (_access(next, _mounted, _radius)) {
        _moveTo(next);
        if (_mounted) {
          _vehicle = DriveParked(
            _vehicle!.kind,
            next,
            _yaw,
            headlights: headlights,
            surfaceY: _surfaceY,
          );
        }
      }
      _hint('خد بالك من الطريق.');
    }
  }
}

extension _DriveOffset on Offset {
  double dot(Offset other) => dx * other.dx + dy * other.dy;
}

Offset _direction(double yaw) => Offset(math.sin(yaw), math.cos(yaw));
double _ease(double from, double to, double t) => from + (to - from) * t;
double _angle(double yaw) => (yaw + math.pi) % (math.pi * 2) - math.pi;
double _approach(double from, double to, double amount) =>
    from < to ? math.min(from + amount, to) : math.max(from - amount, to);

class _RailCrossing {
  static const _warningSeconds = 5.5;
  static const _passSeconds = 8.0;

  DriveRailPhase phase = DriveRailPhase.open;
  double _remaining = 12;

  double get trainLead => _ease(-42, 58, 1 - _remaining / _passSeconds);
  double get armDrop => phase == DriveRailPhase.passing
      ? math.min(1.0, math.min((_passSeconds - _remaining) * 2, _remaining * 2))
      : 0;

  void advance(double dt, {required bool occupied}) {
    _remaining = math.max(0.0, _remaining - dt);
    if (_remaining > 0) return;
    switch (phase) {
      case DriveRailPhase.open:
        phase = DriveRailPhase.warning;
        _remaining = _warningSeconds;
      case DriveRailPhase.warning:
        if (occupied) return;
        phase = DriveRailPhase.passing;
        _remaining = _passSeconds;
      case DriveRailPhase.passing:
        phase = DriveRailPhase.open;
        _remaining = 23;
    }
  }
}

class _DriveTraffic {
  _DriveTraffic(
    this.style,
    this.path,
    this.position,
    this.target,
    this.yaw,
    this.speed, {
    this.realCity = false,
  });
  final int style;
  final bool realCity;
  final List<Offset> path;
  Offset position;
  int target;
  double yaw, speed, wheel = 0;
  double surfaceY = 0;
  Offset? _elevationSample;
  bool warning = false;

  bool get detour => !realCity && path.first.dy > 16;

  double get radius => switch (style) {
    0 => 1.02,
    1 => 1.18,
    2 => .45,
    3 => .61,
    _ => .84,
  };

  void update(
    double dt,
    double obstacle, {
    ({double x, bool eastbound})? stopLine,
    double maxAdvance = double.infinity,
  }) {
    final delta = path[target] - position;
    if (delta.distance < .45) {
      target = (target + 1) % path.length;
      return;
    }
    final intended = math.atan2(delta.dx, delta.dy);
    final turn = _angle(intended - yaw);
    yaw = _angle(yaw + turn.clamp(-dt * 2.7, dt * 2.7));
    final targetSpeed = switch (style) {
      0 => 9.1,
      1 => 7.8,
      2 => 4.4,
      3 => 10.3,
      _ => 6.6,
    };
    final corner =
        (delta.distance / 4).clamp(.30, 1.0) * (turn.abs() > .8 ? .48 : 1);
    warning = obstacle < 11;
    final space = ((obstacle - 2.7) / 8).clamp(0.0, 1.0);
    speed = _approach(
      speed,
      targetSpeed * corner * space,
      dt * (warning ? 8 : 2.9),
    );
    // A sharp waypoint can be behind the nose. Turn towards it before
    // advancing along the lane; wheel rotation follows the actual travel.
    final alignment = math.max(0.0, math.cos(intended - yaw));
    final next =
        position +
        delta /
            delta.distance *
            math.min(
              maxAdvance,
              math.min(delta.distance, speed * dt * alignment),
            );
    final clipped = stopLine == null
        ? next
        : Offset(
            stopLine.eastbound
                ? math.min(next.dx, stopLine.x)
                : math.max(next.dx, stopLine.x),
            next.dy,
          );
    final rolled = (clipped - position).distance;
    if (rolled < (.015 * dt)) speed = 0;
    position = clipped;
    wheel = _angle(wheel + rolled / .32);
  }
}

List<_DriveTraffic> _createTraffic() {
  final vehicles = <_DriveTraffic>[];
  for (final (left, right, center, count) in [
    (7.0, 201.0, 0.0, 8),
    (269.0, 456.0, 0.0, 7),
    (190.0, 274.0, 22.0, 4),
  ]) {
    final path = [
      Offset(left, center + 2.5),
      Offset(right, center + 2.5),
      Offset(right, center - 2.5),
      Offset(left, center - 2.5),
    ];
    for (var i = 0; i < count; i++) {
      final side = i.isEven;
      final fraction = (i ~/ 2 + .8) / ((count + 1) ~/ 2 + .7);
      vehicles.add(
        _DriveTraffic(
          (i + vehicles.length ~/ 3) % 5,
          path,
          Offset(_ease(left, right, fraction), center + (side ? 2.5 : -2.5)),
          side ? 1 : 3,
          side ? math.pi / 2 : -math.pi / 2,
          2.6,
        ),
      );
    }
  }
  return vehicles;
}

List<_DriveTraffic> _createCityTraffic(CityBuilder city) {
  final cars = <_DriveTraffic>[];
  for (final path in city.trafficPaths()) {
    var index = 0, nearest = double.infinity;
    for (var i = 0; i < path.length; i++) {
      final distance = (path[i] - city.start.point).distance;
      if (distance < 14 ||
          distance >= nearest ||
          cars.any((car) => (car.position - path[i]).distance < 5)) {
        continue;
      }
      index = i;
      nearest = distance;
    }
    if (!nearest.isFinite) continue;
    final target = (index + 1) % path.length;
    final delta = path[target] - path[index];
    cars.add(
      _DriveTraffic(
        cars.length % 5,
        path,
        path[index],
        target,
        math.atan2(delta.dx, delta.dy),
        2.6,
        realCity: true,
      ),
    );
    if (cars.length == 12) break;
  }
  return cars;
}
