part of 'drive_world.dart';

class PlayerInventory {
  const PlayerInventory({
    this.cash = 0,
    this.gold = 0,
    this.streak = 0,
    this.ownedItems = const {ShopItem.casual},
    this.outfit = ShopItem.casual,
    this.equippedGear = const {},
    this.energyDrinks = 0,
    this.collectedCrates = const {},
    this.vehicles = const {},
    this.equippedVehicle,
  });

  final int cash, gold, streak, energyDrinks;
  final Set<ShopItem> ownedItems, equippedGear;
  final ShopItem outfit;
  final Set<String> collectedCrates;
  final Set<DriveVehicle> vehicles;
  final DriveVehicle? equippedVehicle;

  PlayerInventory copyWith({
    int? cash,
    int? gold,
    int? streak,
    Set<ShopItem>? ownedItems,
    ShopItem? outfit,
    Set<ShopItem>? equippedGear,
    int? energyDrinks,
    Set<String>? collectedCrates,
    Set<DriveVehicle>? vehicles,
    DriveVehicle? equippedVehicle,
  }) => PlayerInventory(
    cash: cash ?? this.cash,
    gold: gold ?? this.gold,
    streak: streak ?? this.streak,
    ownedItems: ownedItems == null
        ? this.ownedItems
        : Set.unmodifiable(ownedItems),
    outfit: outfit ?? this.outfit,
    equippedGear: equippedGear == null
        ? this.equippedGear
        : Set.unmodifiable(equippedGear),
    energyDrinks: energyDrinks ?? this.energyDrinks,
    collectedCrates: collectedCrates == null
        ? this.collectedCrates
        : Set.unmodifiable(collectedCrates),
    vehicles: vehicles == null ? this.vehicles : Set.unmodifiable(vehicles),
    equippedVehicle: equippedVehicle ?? this.equippedVehicle,
  );

  int balance(ShopCurrency currency) =>
      currency == ShopCurrency.gold ? gold : cash;

  PlayerInventory? spend(ShopPrice price) {
    if (balance(price.currency) < price.amount) return null;
    return price.currency == ShopCurrency.gold
        ? copyWith(gold: gold - price.amount)
        : copyWith(cash: cash - price.amount);
  }

  Map<String, Object?> encode() => {
    'cash': cash,
    'gold': gold,
    'streak': streak,
    'items': ownedItems.map((item) => item.name).toList(),
    'outfit': outfit.name,
    'gear': equippedGear.map((item) => item.name).toList(),
    'drinks': energyDrinks,
    'crates': collectedCrates.toList(),
    'vehicles': vehicles.map((kind) => kind.name).toList(),
    'equippedVehicle': equippedVehicle?.name,
  };

  static PlayerInventory? decode(Object? raw) {
    if (raw is! Map) return null;
    int count(String key) {
      final value = raw[key];
      return value is int && value >= 0 ? value : 0;
    }

    Iterable<String> names(String key) => switch (raw[key]) {
      final List values => values.whereType<String>(),
      _ => const [],
    };

    final items = ShopItem.values.asNameMap();
    final owned = {
      ShopItem.casual,
      ...names('items')
          .map((name) => items[name])
          .nonNulls
          .where((item) => !item.consumable),
    };
    final outfit = items[raw['outfit']];
    final vehicles = names('vehicles')
        .map((name) => DriveVehicle.values.asNameMap()[name])
        .nonNulls
        .toSet();
    final equipped = DriveVehicle.values.asNameMap()[raw['equippedVehicle']];
    return PlayerInventory(
      cash: count('cash'),
      gold: count('gold'),
      streak: count('streak'),
      ownedItems: Set.unmodifiable(owned),
      outfit: outfit != null && outfit.isOutfit && owned.contains(outfit)
          ? outfit
          : ShopItem.casual,
      equippedGear: Set.unmodifiable(
        names('gear')
            .map((name) => items[name])
            .nonNulls
            .where(
              (item) =>
                  !item.isOutfit && !item.consumable && owned.contains(item),
            ),
      ),
      energyDrinks: count('drinks'),
      collectedCrates: Set.unmodifiable(names('crates')),
      vehicles: Set.unmodifiable(vehicles),
      equippedVehicle: vehicles.contains(equipped) ? equipped : null,
    );
  }
}
