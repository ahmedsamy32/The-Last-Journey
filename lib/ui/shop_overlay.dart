import 'package:material_ui/material_ui.dart';

import '../game/drive_game.dart';
import '../game/drive_world.dart';
import 'drive_theme.dart';

class CurrencyPill extends StatelessWidget {
  const CurrencyPill({super.key, required this.currency, required this.amount});

  final ShopCurrency currency;
  final int amount;

  @override
  Widget build(BuildContext context) {
    final gold = currency == ShopCurrency.gold;
    final accent = gold ? lanternGold : const Color(0xffa5ecd0);
    final style = TextStyle(
      color: accent,
      fontSize: 12,
      fontWeight: FontWeight.w800,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xee3b4557), Color(0xed171d2b)],
        ),
        border: Border.all(color: accent.withValues(alpha: .42)),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.rtl,
          children: [
            if (gold)
              const CustomPaint(size: Size.square(16), painter: _BullionIcon())
            else
              Icon(Icons.toll_outlined, size: 16, color: accent),
            const SizedBox(width: 5),
            Text(
              arabicDigits(amount),
              textDirection: TextDirection.ltr,
              style: style,
            ),
            const SizedBox(width: 3),
            Text(
              currency.label,
              textDirection: TextDirection.rtl,
              style: style,
            ),
          ],
        ),
      ),
    );
  }
}

class _BullionIcon extends CustomPainter {
  const _BullionIcon();

  @override
  void paint(Canvas canvas, Size size) {
    final bar = Path()
      ..moveTo(1, 11)
      ..lineTo(4, 4)
      ..lineTo(12, 4)
      ..lineTo(15, 11)
      ..close();
    canvas.drawPath(bar, Paint()..color = lanternGold);
    canvas.drawLine(
      const Offset(3, 9),
      const Offset(13, 9),
      Paint()..color = const Color(0xffb77938),
    );
  }

  @override
  bool shouldRepaint(_BullionIcon oldDelegate) => false;
}

class ShopOverlay extends StatelessWidget {
  const ShopOverlay({
    super.key,
    required this.game,
    required this.state,
    this.initialTab = 0,
  });

  final DrivingGame game;
  final DriveView state;
  final int initialTab;

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: DefaultTabController(
      length: 3,
      initialIndex: initialTab,
      child: ColoredBox(
        color: const Color(0xbc0d111b),
        child: SafeArea(
          minimum: const EdgeInsets.all(10),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640, maxHeight: 540),
              child: Material(
                color: const Color(0xff172030),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: const BorderSide(color: nightBorder),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        14,
                        4,
                        8,
                        4,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.storefront_outlined,
                            color: lanternGold,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'المتجر',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          Flexible(
                            flex: 2,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                children: [
                                  CurrencyPill(
                                    currency: ShopCurrency.cash,
                                    amount: state.money,
                                  ),
                                  const SizedBox(width: 5),
                                  CurrencyPill(
                                    currency: ShopCurrency.gold,
                                    amount: state.gold,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'رجوع للشارع',
                            onPressed: game.resume,
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                    const TabBar(
                      tabs: [
                        Tab(text: 'الملابس'),
                        Tab(text: 'التجهيزات'),
                        Tab(text: 'المركبات'),
                      ],
                    ),
                    if (state.message.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        child: Text(
                          state.message,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: lanternGold),
                        ),
                      ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          _list(
                            ShopItem.values
                                .where((item) => item.isOutfit)
                                .map(_item),
                          ),
                          _list(
                            ShopItem.values
                                .where((item) => !item.isOutfit)
                                .map(_item),
                          ),
                          _list([
                            if (game.city != null)
                              _card(
                                'التوصيل على الأقدام',
                                'طلبات خفيفة في الحي',
                                Icons.directions_walk,
                                [
                                  _button(
                                    'جهّز',
                                    game.deliveryTier == DeliveryTier.onFoot ||
                                            state.mounted
                                        ? null
                                        : game.selectOnFootDelivery,
                                  ),
                                ],
                              ),
                            ...DriveVehicle.values.map(_vehicle),
                          ]),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _list(Iterable<Widget> rows) => ListView(
    padding: const EdgeInsets.fromLTRB(12, 9, 12, 12),
    children: rows.toList(growable: false),
  );

  Widget _item(ShopItem item) {
    final profile = game.inventory;
    final owned = profile.ownedItems.contains(item);
    final equipped =
        profile.outfit == item || profile.equippedGear.contains(item);
    final icon = switch (item) {
      ShopItem.sneakers => Icons.directions_run,
      ShopItem.gps => Icons.navigation_outlined,
      ShopItem.drink => Icons.bolt,
      ShopItem.thermal => Icons.backpack_outlined,
      _ => Icons.checkroom,
    };
    return _card(item.label, item.description, icon, [
      _button(
        equipped
            ? 'مجهّز'
            : owned
            ? 'تجهيز'
            : 'شراء · ${_price(item.price)}',
        equipped ||
                (!owned &&
                    profile.balance(item.price.currency) < item.price.amount)
            ? null
            : () => game.shopItem(item),
      ),
      if (item == ShopItem.drink && profile.energyDrinks > 0)
        _button(
          'استخدم · ${arabicDigits(profile.energyDrinks)}',
          game.stamina >= 1 ? null : game.useEnergyDrink,
        ),
      if (item == ShopItem.gps && game.hasVipContracts)
        _button(
          'اختيار عقد VIP',
          game.canSelectVipContract ? game.selectVipContract : null,
        ),
    ]);
  }

  Widget _vehicle(DriveVehicle kind) {
    final owned = game.owns(kind);
    final active =
        state.vehicle == kind &&
        (game.city == null || game.deliveryTier == kind.deliveryTier);
    return _card(
      kind.label,
      'السرعة ${arabicDigits((kind.topSpeed * 3.6).round())} كم/س · حمولة ${arabicDigits(kind.capacity)}',
      switch (kind) {
        DriveVehicle.bicycle => Icons.pedal_bike,
        DriveVehicle.motorcycle => Icons.two_wheeler,
        DriveVehicle.tukTuk => Icons.electric_rickshaw,
        DriveVehicle.car => Icons.directions_car,
      },
      [
        if (owned)
          _button(
            active ? 'جاهزة' : 'جهّز عند المعرض',
            active || state.mounted ? null : () => game.selectVehicle(kind),
          )
        else
          for (final price in vehicleShopPrices(kind))
            _button(
              'شراء · ${_price(price)}',
              state.mounted ||
                      game.inventory.balance(price.currency) < price.amount
                  ? null
                  : () => game.selectVehicle(kind, currency: price.currency),
            ),
      ],
      preview: RepaintBoundary(
        child: CustomPaint(
          size: const Size(80, 54),
          painter: _VehiclePreview(game, kind),
        ),
      ),
    );
  }

  String _price(ShopPrice price) =>
      '${arabicDigits(price.amount)} ${price.currency.label}';

  Widget _button(String text, VoidCallback? onPressed) =>
      OutlinedButton(onPressed: onPressed, child: Text(text));

  Widget _card(
    String title,
    String description,
    IconData icon,
    List<Widget> actions, {
    Widget? preview,
  }) => Card(
    margin: const EdgeInsets.only(bottom: 7),
    color: const Color(0xff222e40),
    child: Padding(
      padding: const EdgeInsets.all(10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          preview ??
              Padding(
                padding: const EdgeInsets.all(7),
                child: Icon(icon, color: lanternGold),
              ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  description,
                  style: const TextStyle(fontSize: 12, color: nightMuted),
                ),
                Wrap(spacing: 6, children: actions),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _VehiclePreview extends CustomPainter {
  const _VehiclePreview(this.game, this.kind);

  final DrivingGame game;
  final DriveVehicle kind;

  @override
  void paint(Canvas canvas, Size size) =>
      game.paintVehiclePreview(canvas, size, kind);

  @override
  bool shouldRepaint(_VehiclePreview oldDelegate) =>
      oldDelegate.game != game || oldDelegate.kind != kind;
}
