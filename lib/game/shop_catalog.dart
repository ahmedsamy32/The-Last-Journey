part of 'drive_world.dart';

enum ShopCurrency {
  cash('ج.م'),
  gold('ذهب');

  const ShopCurrency(this.label);
  final String label;
}

class ShopPrice {
  const ShopPrice(this.amount, [this.currency = ShopCurrency.cash]);
  final int amount;
  final ShopCurrency currency;
}

enum ShopItem {
  casual('ملابس الشارع', 'الملابس الأساسية', ShopPrice(0), isOutfit: true),
  deliveryJacket(
    'جاكيت التوصيل',
    'زي توصيل أزرق',
    ShopPrice(180),
    isOutfit: true,
  ),
  traditional(
    'زيّ بلدي',
    'ألوان قماش رملية وبنّية',
    ShopPrice(3, ShopCurrency.gold),
    isOutfit: true,
  ),
  thermal(
    'حقيبة توصيل حرارية',
    'زي توصيل وحقيبة ترفع مكافآت التوصيل ١٥٪',
    ShopPrice(5, ShopCurrency.gold),
    isOutfit: true,
  ),
  sneakers('حذاء رياضي', 'مشي وجري أسرع مع استهلاك أقل للطاقة', ShopPrice(280)),
  gps(
    'GPS مطوّر',
    'يفتح عقود VIP الأعلى أجرًا',
    ShopPrice(4, ShopCurrency.gold),
  ),
  drink(
    'مشروب طاقة',
    'يملأ طاقة الجري فورًا عند استخدامه',
    ShopPrice(45),
    consumable: true,
  );

  const ShopItem(
    this.label,
    this.description,
    this.price, {
    this.isOutfit = false,
    this.consumable = false,
  });

  final String label, description;
  final ShopPrice price;
  final bool isOutfit, consumable;
}

List<ShopPrice> vehicleShopPrices(DriveVehicle kind) => [
  ShopPrice(kind.price),
  if (kind == DriveVehicle.tukTuk) const ShopPrice(8, ShopCurrency.gold),
  if (kind == DriveVehicle.car) const ShopPrice(12, ShopCurrency.gold),
];

abstract final class DeliveryEconomy {
  static const thermalMultiplier = 1.15;
  static const vipMultiplier = 1.35;
  static const speedGoldThreshold = .40;
  static const streakLength = 3;
  static const crateGold = 1;
  static const sneakerSpeed = 1.12;
  static const sneakerDrain = .72;
  static const sprintSeconds = 10.0;
  static const recoverySeconds = 8.0;
  static const sprintRecoveryThreshold = .2;
}
