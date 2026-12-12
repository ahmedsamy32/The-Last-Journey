part of 'drive_world.dart';

enum DeliveryRoute {
  shopToHouse(
    'من متجر إلى منزل',
    CityDeliverySiteKind.shop,
    CityDeliverySiteKind.house,
  ),
  depotToShop(
    'توريد من المخزن',
    CityDeliverySiteKind.depot,
    CityDeliverySiteKind.shop,
  ),
  shopToShop(
    'نقل بين المتاجر',
    CityDeliverySiteKind.shop,
    CityDeliverySiteKind.shop,
  );

  const DeliveryRoute(this.label, this.origin, this.destination);
  final String label;
  final CityDeliverySiteKind origin, destination;
}

enum DeliveryCargo {
  parcel('طرد صغير'),
  expressFood('طلب ساخن'),
  crates('صناديق بضائع', bulky: true),
  wholesale('صناديق جملة', bulky: true);

  const DeliveryCargo(this.label, {this.bulky = false});
  final String label;
  final bool bulky;
}

enum DeliveryTier {
  onFoot,
  bicycle,
  motorcycle,
  tuktuk,
  car;

  DeliveryTierConfig get config => _deliveryTiers[this]!;
}

class DeliveryTierConfig {
  static const loadingRange = 24.0;

  const DeliveryTierConfig({
    required this.distance,
    required this.capacity,
    required this.baseReward,
    required this.distanceRate,
    required this.rewardPerPackage,
    required this.routes,
    this.minimumCargo = 1,
    this.timeLimit,
    this.speedBonus = 0,
  });

  final (double, double) distance;
  final int capacity, minimumCargo, baseReward, rewardPerPackage, speedBonus;
  final double distanceRate;
  final Duration? timeLimit;
  final Map<DeliveryRoute, DeliveryCargo> routes;
}

const _deliveryTiers = {
  DeliveryTier.onFoot: DeliveryTierConfig(
    distance: (40, 110),
    capacity: 1,
    baseReward: 64,
    distanceRate: .26,
    rewardPerPackage: 8,
    timeLimit: Duration(minutes: 2),
    routes: {DeliveryRoute.shopToHouse: DeliveryCargo.parcel},
  ),
  DeliveryTier.bicycle: DeliveryTierConfig(
    distance: (100, 220),
    capacity: 2,
    baseReward: 90,
    distanceRate: .28,
    rewardPerPackage: 17,
    timeLimit: Duration(seconds: 115),
    routes: {
      DeliveryRoute.shopToHouse: DeliveryCargo.parcel,
      DeliveryRoute.shopToShop: DeliveryCargo.parcel,
    },
  ),
  DeliveryTier.motorcycle: DeliveryTierConfig(
    distance: (180, 420),
    capacity: 2,
    baseReward: 118,
    distanceRate: .31,
    rewardPerPackage: 19,
    timeLimit: Duration(seconds: 80),
    speedBonus: 95,
    routes: {
      DeliveryRoute.shopToHouse: DeliveryCargo.expressFood,
      DeliveryRoute.shopToShop: DeliveryCargo.expressFood,
    },
  ),
  DeliveryTier.tuktuk: DeliveryTierConfig(
    distance: (150, 350),
    capacity: 4,
    minimumCargo: 2,
    baseReward: 170,
    distanceRate: .34,
    rewardPerPackage: 27,
    timeLimit: Duration(seconds: 140),
    routes: {
      DeliveryRoute.shopToShop: DeliveryCargo.crates,
      DeliveryRoute.shopToHouse: DeliveryCargo.crates,
      DeliveryRoute.depotToShop: DeliveryCargo.crates,
    },
  ),
  DeliveryTier.car: DeliveryTierConfig(
    distance: (300, 750),
    capacity: 7,
    minimumCargo: 3,
    baseReward: 275,
    distanceRate: .39,
    rewardPerPackage: 38,
    routes: {
      DeliveryRoute.depotToShop: DeliveryCargo.wholesale,
      DeliveryRoute.shopToShop: DeliveryCargo.wholesale,
    },
  ),
};

class CityDeliveryPlan {
  const CityDeliveryPlan({
    required this.tier,
    required this.route,
    required this.pickupId,
    required this.dropOffId,
    required this.packages,
    required this.reward,
    this.vip = false,
  });

  final DeliveryTier tier;
  final DeliveryRoute route;
  final String pickupId, dropOffId;
  final int packages, reward;
  final bool vip;
  DeliveryTierConfig get config => tier.config;
  DeliveryCargo get cargo => config.routes[route]!;

  Map<String, Object> encode() => {
    'tier': tier.name,
    'route': route.name,
    'pickup': pickupId,
    'dropOff': dropOffId,
    'packages': packages,
    'reward': reward,
    if (vip) 'vip': true,
  };

  static CityDeliveryPlan? decode(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final tier = DeliveryTier.values.asNameMap()[raw['tier']];
    final route = DeliveryRoute.values.asNameMap()[raw['route']];
    final pickup = raw['pickup'], dropOff = raw['dropOff'];
    final packages = raw['packages'], reward = raw['reward'];
    if (tier == null ||
        route == null ||
        !tier.config.routes.containsKey(route) ||
        pickup is! String ||
        dropOff is! String ||
        pickup == dropOff ||
        packages is! int ||
        packages < tier.config.minimumCargo ||
        packages > tier.config.capacity ||
        reward is! int ||
        reward <= 0) {
      return null;
    }
    return CityDeliveryPlan(
      tier: tier,
      route: route,
      pickupId: pickup,
      dropOffId: dropOff,
      packages: packages,
      reward: reward,
      vip: raw['vip'] == true,
    );
  }

  static CityDeliveryPlan? generate(
    CityBuilder city,
    DeliveryTier tier,
    Offset position,
    int sequence, {
    bool vip = false,
  }) {
    final config = tier.config;
    final (min, max) = config.distance;
    final routes = config.routes.keys.toList(growable: false);
    for (var i = 0; i < routes.length; i++) {
      final route = routes[(sequence + i) % routes.length];
      final pickups =
          city.deliverySites.where((site) => site.kind == route.origin).toList()
            ..sort((a, b) => _byDistance(a, b, position));
      for (final pickup in pickups) {
        final origin = pickup.stop.point;
        final drops = city.nearbyDeliverySites(origin, max).where((site) {
          final distanceSquared = (site.stop.point - origin).distanceSquared;
          return site.kind == route.destination &&
              site.id != pickup.id &&
              distanceSquared >= min * min &&
              distanceSquared <= max * max;
        }).toList();
        if (drops.isEmpty) continue;
        drops.sort((a, b) => _byDistance(a, b, origin));
        final drop = drops[sequence ~/ routes.length % drops.length];
        final packages =
            config.minimumCargo +
            sequence % (config.capacity - config.minimumCargo + 1);
        final distance = (drop.stop.point - origin).distance;
        final reward =
            config.baseReward +
            packages * config.rewardPerPackage +
            (distance * config.distanceRate).round();
        return CityDeliveryPlan(
          tier: tier,
          route: route,
          pickupId: pickup.id,
          dropOffId: drop.id,
          packages: packages,
          reward: vip
              ? (reward * DeliveryEconomy.vipMultiplier).round()
              : reward,
          vip: vip,
        );
      }
    }
    return null;
  }

  static int _byDistance(
    CityDeliverySite a,
    CityDeliverySite b,
    Offset origin,
  ) {
    final distance = (a.stop.point - origin).distanceSquared.compareTo(
      (b.stop.point - origin).distanceSquared,
    );
    return distance == 0 ? a.id.compareTo(b.id) : distance;
  }
}
