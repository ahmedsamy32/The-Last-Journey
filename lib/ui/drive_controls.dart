import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../game/control_settings.dart';
import '../game/drive_game.dart';
import '../game/drive_world.dart';
import 'city_radar.dart';
import 'drive_theme.dart';
import 'shop_overlay.dart';

class ControlBoardLayout {
  ControlBoardLayout(
    Size viewport,
    ControlLayoutConfig config, {
    bool editing = false,
    double centerOffset = 0,
  }) : area = Rect.fromLTRB(
         0,
         toolbarHeight(viewport),
         viewport.width,
         viewport.height,
       ),
       _config = config {
    if (area.isEmpty) {
      wallet = Rect.zero;
      statusLeft = 0;
      return;
    }
    final center = (area.center.dx + centerOffset).clamp(0.0, area.right);
    final sideWidth = math.min(center, area.right - center);
    final walletWidth = math.min(210.0, sideWidth * .64);
    final dock = _placeUtilityRow(editing, center - walletWidth / 2 - _topGap);
    final rowCenter = dock.isEmpty
        ? math.min(22.0, area.top / 2)
        : dock.values.first.center.dy - (editing ? area.top : 0);
    wallet = Rect.fromCenter(
      center: Offset(center, rowCenter),
      width: walletWidth,
      height: math.min(30.0, rowCenter * 2),
    );
    statusLeft = math.min(area.right, wallet.right + _topGap);
    _placeControls(dock, editing: editing);
  }

  final Rect area;
  final ControlLayoutConfig _config;
  final boxes = <DriveControl, Rect>{};
  static const _spacing = 4.0;
  static const _topGap = 8.0;
  late final Rect wallet;
  late final double statusLeft;

  static double toolbarHeight(Size viewport) =>
      math.min(97, viewport.height * .35);

  Map<DriveControl, Rect> _placeUtilityRow(bool editing, double maxWidth) {
    final sizes = {
      for (final id in DriveControl.utilityRow)
        if (_config.usesUtilityRow(id))
          id: id.baseSize * _config.placement(id).scale,
    };
    if (sizes.isEmpty || maxWidth <= 0) return {};
    const gap = 7.0;
    final total =
        sizes.values.fold(0.0, (width, size) => width + size.width) +
        gap * (sizes.length - 1);
    final height = sizes.values.map((size) => size.height).reduce(math.max);
    final availableHeight = editing ? area.height * .33 : area.top;
    final fit = math.min(
      1.0,
      math.min(maxWidth / total, availableHeight / height),
    );
    var left = 0.0;
    final top = editing ? area.top : 0.0;
    final row = <DriveControl, Rect>{};
    for (final entry in sizes.entries) {
      final size = entry.value * fit;
      row[entry.key] = Rect.fromLTWH(
        left,
        top + (height * fit - size.height) / 2,
        size.width,
        size.height,
      );
      left += size.width + gap * fit;
    }
    return row;
  }

  void _placeControls(Map<DriveControl, Rect> dock, {required bool editing}) {
    final movable = [
      for (final id in DriveControl.values)
        if (!dock.containsKey(id)) id,
    ];
    final density = math.min(
      1.0,
      math.min(area.width / 370, area.height / 162),
    );
    for (final fit in [1.0, .86, .72, .58, .44]) {
      boxes
        ..clear()
        ..addAll(dock);
      for (final id in movable) {
        final placement = _config.placement(id);
        final size = id.baseSize * (density * fit * placement.scale);
        final point = _point(placement.center);
        final center = _nearest(point, size, boxes.values);
        if (center == null) break;
        boxes[id] = Rect.fromCenter(
          center: center,
          width: size.width,
          height: size.height,
        );
      }
      if (boxes.length == DriveControl.values.length) return;
    }

    // The smallest browser windows use a grid so the controls stay reachable.
    boxes
      ..clear()
      ..addAll(dock);
    final start = editing && dock.isNotEmpty
        ? dock.values.map((box) => box.bottom).reduce(math.max) + _spacing
        : area.top;
    final columns = area.width >= area.height ? 4 : 3;
    final rows = (movable.length / columns).ceil();
    final width = area.width / columns;
    final height = math.max(0.0, area.bottom - start) / rows;
    for (final (index, id) in movable.indexed) {
      final scale = _config.placement(id).scale;
      final center = Offset(
        (index % columns + .5) * width,
        start + (index ~/ columns + .5) * height,
      );
      boxes[id] = Rect.fromCenter(
        center: center,
        width: math.min(width * .87, id.baseSize.width * scale),
        height: math.min(height * .87, id.baseSize.height * scale),
      );
    }
  }

  Offset _point(Offset normalized) => Offset(
    area.left + normalized.dx * area.width,
    area.top + normalized.dy * area.height,
  );

  Offset normalized(Offset point) => Offset(
    ((point.dx - area.left) / area.width).clamp(0.0, 1.0).toDouble(),
    ((point.dy - area.top) / area.height).clamp(0.0, 1.0).toDouble(),
  );

  Offset? editCenter(
    DriveControl id,
    Offset wanted,
    double newScale, {
    bool snap = false,
  }) {
    final current = boxes[id];
    if (current == null) return null;
    final ratio = newScale / _config.placement(id).scale;
    if (snap) {
      wanted = Offset(
        (wanted.dx / 8).round() * 8.0,
        area.top + ((wanted.dy - area.top) / 8).round() * 8.0,
      );
    }
    return _nearest(wanted, current.size * ratio, [
      for (final entry in boxes.entries)
        if (entry.key != id) entry.value,
    ]);
  }

  Offset? _nearest(Offset wanted, Size size, Iterable<Rect> obstacles) {
    if (size.width > area.width || size.height > area.height) return null;
    final halfW = size.width / 2;
    final halfH = size.height / 2;
    final left = area.left + halfW, right = area.right - halfW;
    final top = area.top + halfH, bottom = area.bottom - halfH;
    double x(double px) => px.clamp(left, right).toDouble();
    double y(double py) => py.clamp(top, bottom).toDouble();

    final padded = obstacles.map((box) => box.inflate(_spacing)).toList();
    bool free(Offset point) {
      final rect = Rect.fromCenter(
        center: point,
        width: size.width,
        height: size.height,
      );
      return padded.every((other) => !other.overlaps(rect));
    }

    final target = Offset(x(wanted.dx), y(wanted.dy));
    if (free(target)) return target;
    final xs = <double>{left, right, target.dx};
    final ys = <double>{top, bottom, target.dy};
    for (final box in padded) {
      xs.addAll([x(box.left - halfW - .01), x(box.right + halfW + .01)]);
      ys.addAll([y(box.top - halfH - .01), y(box.bottom + halfH + .01)]);
    }

    Offset? nearest;
    var distance = double.infinity;
    for (final px in xs) {
      for (final py in ys) {
        final point = Offset(px, py);
        final gap = (point - target).distanceSquared;
        if (gap < distance && free(point)) {
          nearest = point;
          distance = gap;
        }
      }
    }
    return nearest;
  }
}

class DrivingHud extends StatelessWidget {
  const DrivingHud({
    super.key,
    required this.game,
    required this.state,
    required this.settings,
  });

  final DrivingGame game;
  final DriveView state;
  final ControlLayoutConfig settings;

  @override
  Widget build(BuildContext context) {
    const inset = 8.0;
    final padding = MediaQuery.paddingOf(context);
    final centerOffset =
        (math.max(inset, padding.right) - math.max(inset, padding.left)) / 2;
    return SafeArea(
      minimum: const EdgeInsets.all(inset),
      child: LayoutBuilder(
        builder: (context, box) {
          final layout = ControlBoardLayout(
            box.biggest,
            settings,
            centerOffset: centerOffset,
          );
          return Stack(
            children: [
              if (!layout.area.isEmpty)
                Positioned.fromRect(
                  rect: layout.area,
                  child: _OrbitSurface(game: game),
                ),
              if (game.city != null && box.maxHeight >= 215)
                Positioned(
                  top: ((layout.boxes[DriveControl.map]?.bottom ?? 48) + 7)
                      .clamp(
                        0.0,
                        box.maxHeight - (box.maxHeight < 300 ? 75 : 104),
                      ),
                  left: 0,
                  width: box.maxWidth < 550 ? 105 : 156,
                  height: box.maxHeight < 300 ? 75 : 104,
                  child: Semantics(
                    button: true,
                    label: 'افتح الخريطة',
                    child: GestureDetector(
                      onTap: () => game.tap(DriveInput.map),
                      child: RepaintBoundary(child: CityRadar(game: game)),
                    ),
                  ),
                ),
              if (!layout.wallet.isEmpty)
                Positioned.fromRect(
                  rect: layout.wallet,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        textDirection: TextDirection.rtl,
                        children: [
                          CurrencyPill(
                            currency: ShopCurrency.cash,
                            amount: state.money,
                          ),
                          const SizedBox(width: 7),
                          CurrencyPill(
                            currency: ShopCurrency.gold,
                            amount: state.gold,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (layout.statusLeft < box.maxWidth)
                Positioned(
                  top: 0,
                  left: layout.statusLeft,
                  right: 0,
                  child: IgnorePointer(
                    child: FittedBox(
                      alignment: Alignment.topRight,
                      fit: BoxFit.scaleDown,
                      child: SizedBox(
                        width: (box.maxWidth - layout.statusLeft).clamp(
                          185.0,
                          310.0,
                        ),
                        child: _DriveStatus(
                          state: state,
                          compact: box.maxHeight < 340,
                        ),
                      ),
                    ),
                  ),
                ),
              for (final entry in layout.boxes.entries)
                if (_isVisible(entry.key))
                  Positioned.fromRect(
                    key: ValueKey(entry.key),
                    rect: entry.value,
                    child: Opacity(
                      opacity: settings.placement(entry.key).opacity,
                      child: _control(entry.key),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }

  bool _isVisible(DriveControl id) => switch (id) {
    DriveControl.brake => state.mounted,
    DriveControl.interact => state.action != null,
    DriveControl.mount => state.vehicle != null,
    DriveControl.flashlight => !state.mounted,
    DriveControl.horn || DriveControl.headlight =>
      state.mounted && (state.vehicle?.motorized ?? false),
    _ => true,
  };

  Widget _control(DriveControl id) {
    if (id == DriveControl.steering) {
      final mode = state.mounted
          ? settings.steeringMode
          : SteeringMode.joystick;
      if (mode == SteeringMode.buttons) {
        return Listener(
          behavior: HitTestBehavior.opaque,
          child: _SteeringButtons(
            button: (left) => _PointerButton(
              key: ValueKey(left ? DriveInput.left : DriveInput.right),
              game: game,
              revision: state.inputRevision,
              spec: _ControlSpec(
                left ? 'يسار' : 'يمين',
                left ? Icons.chevron_left : Icons.chevron_right,
                left ? DriveInput.left : DriveInput.right,
                hold: true,
              ),
              showHint: settings.showHints,
            ),
          ),
        );
      }
      return _AnalogControl(
        key: ValueKey(mode),
        game: game,
        revision: state.inputRevision,
        wheel: mode == SteeringMode.wheel,
        driving: state.mounted,
        showHint: settings.showHints,
      );
    }
    return _PointerButton(
      game: game,
      revision: state.inputRevision,
      spec: _spec(id, driving: state.mounted, state: state),
      showHint: settings.showHints,
      compact: DriveControl.utilityRow.contains(id),
      onActivate: id == DriveControl.shop ? game.openShop : null,
    );
  }
}

class ControlPreview extends StatelessWidget {
  const ControlPreview({
    super.key,
    required this.id,
    required this.settings,
    required this.driving,
  });
  final DriveControl id;
  final ControlLayoutConfig settings;
  final bool driving;

  @override
  Widget build(BuildContext context) {
    if (id == DriveControl.steering) {
      final mode = driving ? settings.steeringMode : SteeringMode.joystick;
      if (mode == SteeringMode.buttons) {
        return _SteeringButtons(
          button: (left) => _ControlFace(
            icon: left ? Icons.chevron_left : Icons.chevron_right,
            label: settings.showHints ? (left ? 'يسار' : 'يمين') : '',
          ),
        );
      }
      return _AnalogFace(
        wheel: mode == SteeringMode.wheel,
        knob: Offset.zero,
        label: settings.showHints ? (driving ? 'توجيه' : 'مشي') : '',
      );
    }
    final spec = _spec(id, driving: driving);
    return _ControlFace(
      icon: spec.icon,
      label: settings.showHints ? spec.label : '',
      active: spec.highlight,
      compact: DriveControl.utilityRow.contains(id),
      circular: spec.circular,
      progress: spec.progress,
    );
  }
}

class _DriveStatus extends StatelessWidget {
  const _DriveStatus({required this.state, required this.compact});
  final bool compact;
  final DriveView state;

  @override
  Widget build(BuildContext context) {
    final vehicle = state.vehicle;
    final speed = state.mounted ? '${arabicDigits(state.speed)} كم/س' : 'ماشي';
    final distance = compact && state.delivery != null
        ? ' · ${arabicDigits(state.delivery!.distance)} م'
        : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: nightPanel,
            border: Border.all(color: nightBorder),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!compact || state.delivery == null)
                  Text(
                    state.location,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                Text(
                  '${state.mounted && vehicle != null ? '${vehicle.label} · ' : ''}$speed$distance',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: lanternGold, fontSize: 12),
                ),
                if (state.delivery case final delivery?)
                  _DeliveryGuidance(
                    delivery: delivery,
                    goal: state.goal ?? '',
                    droppingOff: state.mission == DriveMission.carrying,
                    compact: compact,
                  )
                else if (state.goal case final label?)
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: nightMuted, fontSize: 11),
                  ),
              ],
            ),
          ),
        ),
        if (state.message.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: nightPanel,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Text(
                  state.message,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _DeliveryGuidance extends StatelessWidget {
  const _DeliveryGuidance({
    required this.delivery,
    required this.goal,
    required this.droppingOff,
    required this.compact,
  });
  final bool compact;

  final DriveDeliveryView delivery;
  final String goal;
  final bool droppingOff;

  @override
  Widget build(BuildContext context) {
    final color = droppingOff ? lanternGold : const Color(0xff78e7cc);
    final phase = droppingOff ? 'تسليم' : 'استلام';
    final seconds = delivery.seconds;
    final urgent = droppingOff && seconds != null && seconds <= 15;
    final load = '${delivery.cargo.label} × ${arabicDigits(delivery.packages)}';
    final reward = '${arabicDigits(delivery.reward)} ج.م';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Transform.rotate(
              angle: delivery.bearing * math.pi / 12,
              child: Icon(Icons.navigation, size: 15, color: color),
            ),
            const SizedBox(width: 5),
            Flexible(
              flex: 3,
              child: Text(
                '${delivery.vip ? 'VIP · ' : ''}$phase · $goal',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ),
            if (!compact) const SizedBox(width: 5),
            if (!compact)
              Flexible(
                flex: 2,
                child: Text(
                  '${arabicDigits(delivery.distance)} م',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
          ],
        ),
        if (!compact)
          Text(
            load,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: nightMuted, fontSize: 11),
          ),
        Text(
          [
            if (seconds != null)
              '${urgent ? "⚠ " : ""}${arabicDigits(seconds)} ث',
            reward,
            if (delivery.speedBonus > 0)
              'حتى +${arabicDigits(delivery.speedBonus)} ج.م',
          ].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: urgent ? const Color(0xffff9385) : lanternGold,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _OrbitSurface extends StatefulWidget {
  const _OrbitSurface({required this.game});
  final DrivingGame game;

  @override
  State<_OrbitSurface> createState() => _OrbitSurfaceState();
}

class _OrbitSurfaceState extends State<_OrbitSurface> {
  int? _pointer;
  int _revision = -1;

  bool _owns(PointerEvent event) =>
      _pointer == event.pointer && _revision == widget.game.inputRevision;

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: (event) {
      if (_pointer != null && _revision == widget.game.inputRevision) return;
      _pointer = event.pointer;
      _revision = widget.game.inputRevision;
    },
    onPointerMove: (event) {
      if (_owns(event)) widget.game.orbit(event.delta);
    },
    onPointerUp: (event) {
      if (_pointer == event.pointer) _pointer = null;
    },
    onPointerCancel: (event) {
      if (_owns(event)) widget.game.cancelInput();
      if (_pointer == event.pointer) _pointer = null;
    },
  );
}

class _ControlSpec {
  const _ControlSpec(
    this.label,
    this.icon,
    this.action, {
    this.hold = false,
    this.highlight = false,
    this.circular = false,
    this.progress,
  });
  final String label;
  final IconData icon;
  final DriveInput action;
  final bool hold, highlight, circular;
  final double? progress;
}

_ControlSpec _spec(DriveControl id, {required bool driving, DriveView? state}) {
  switch (id) {
    case DriveControl.steering:
      throw ArgumentError('Steering uses an analog or direction control.');
    case DriveControl.gas:
      return driving
          ? const _ControlSpec(
              'بنزين',
              Icons.keyboard_arrow_up,
              DriveInput.up,
              hold: true,
            )
          : _ControlSpec(
              'اجري',
              Icons.directions_run,
              DriveInput.jog,
              hold: true,
              circular: true,
              progress: (state?.stamina ?? 100) / 100,
            );
    case DriveControl.brake:
      return const _ControlSpec(
        'فرامل / رجوع',
        Icons.keyboard_arrow_down,
        DriveInput.down,
        hold: true,
      );
    case DriveControl.interact:
      return _ControlSpec(
        switch (state?.action) {
          DrivePlace.pickup => 'استلام',
          DrivePlace.delivery => 'تسليم',
          DrivePlace.goldCrate => 'جمع ذهب',
          DrivePlace.sign || DrivePlace.fork => 'اقرأ اليافطة',
          DrivePlace.hamadaOldMosquePlaque => 'اقرأ لوحة المسجد',
          DrivePlace.breaker => 'شغّل الكهربا',
          DrivePlace.garage => 'افتح المعرض',
          DrivePlace.orders => 'شوف الطلبات',
          DrivePlace.plankSwitch => 'حرّك الصفيحة',
          DrivePlace.tools => 'رجّع العدة',
          null => 'تفاعل',
          _ => 'سلّم الطلب',
        },
        switch (state?.action) {
          DrivePlace.pickup => Icons.inventory_2_outlined,
          DrivePlace.delivery => Icons.move_to_inbox_outlined,
          DrivePlace.goldCrate => Icons.view_in_ar,
          DrivePlace.garage => Icons.storefront_outlined,
          _ => Icons.touch_app_outlined,
        },
        DriveInput.interact,
        highlight: state?.action != null,
        circular: true,
      );
    case DriveControl.mount:
      return _ControlSpec(
        driving ? 'نزول' : 'ركوب',
        driving
            ? Icons.directions_walk
            : switch (state?.vehicle) {
                DriveVehicle.bicycle => Icons.pedal_bike,
                DriveVehicle.car => Icons.directions_car,
                DriveVehicle.tukTuk => Icons.electric_rickshaw,
                _ => Icons.two_wheeler,
              },
        DriveInput.mount,
        highlight: state?.mountNearby ?? false,
        circular: true,
      );
    case DriveControl.flashlight:
      final lit = state?.flashlight ?? false;
      final battery = state?.battery;
      return _ControlSpec(
        lit && battery != null ? 'كشاف ${arabicDigits(battery)}٪' : 'كشاف',
        lit ? Icons.flashlight_on : Icons.flashlight_off,
        DriveInput.flashlight,
        highlight: lit,
        circular: true,
      );
    case DriveControl.horn:
      return const _ControlSpec(
        'كلاكس',
        Icons.campaign_outlined,
        DriveInput.horn,
      );
    case DriveControl.headlight:
      final lit = state?.headlights ?? false;
      return _ControlSpec(
        'نور',
        lit ? Icons.light_mode : Icons.light_mode_outlined,
        DriveInput.headlight,
        highlight: lit,
      );
    case DriveControl.camera:
      return const _ControlSpec(
        'كاميرا',
        Icons.videocam_outlined,
        DriveInput.camera,
      );
    case DriveControl.map:
      return const _ControlSpec('خريطة', Icons.map_outlined, DriveInput.map);
    case DriveControl.pause:
      return const _ControlSpec('إيقاف', Icons.pause, DriveInput.pause);
    case DriveControl.shop:
      return const _ControlSpec(
        'المتجر',
        Icons.storefront_outlined,
        DriveInput.interact,
        highlight: true,
      );
  }
}

class _SteeringButtons extends StatelessWidget {
  const _SteeringButtons({required this.button});
  final Widget Function(bool left) button;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Center(
      child: SizedBox(
        height: constraints.maxHeight * 0.52,
        child: Row(
          textDirection: TextDirection.ltr,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: button(true)),
            const SizedBox(width: 5),
            Expanded(child: button(false)),
          ],
        ),
      ),
    ),
  );
}

class _PointerButton extends StatefulWidget {
  const _PointerButton({
    super.key,
    required this.game,
    required this.revision,
    required this.spec,
    required this.showHint,
    this.compact = false,
    this.onActivate,
  });
  final DrivingGame game;
  final int revision;
  final _ControlSpec spec;
  final bool showHint, compact;
  final VoidCallback? onActivate;

  @override
  State<_PointerButton> createState() => _PointerButtonState();
}

class _PointerButtonState extends State<_PointerButton> {
  final _pointers = <int, int>{};
  final _inside = <int>{};

  void _activate() {
    final callback = widget.onActivate;
    if (callback != null) {
      callback();
    } else {
      widget.game.tap(widget.spec.action);
    }
  }

  @override
  void didUpdateWidget(covariant _PointerButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.revision != oldWidget.revision ||
        widget.spec.action != oldWidget.spec.action) {
      for (final pointer in _pointers.keys) {
        oldWidget.game.release(pointer);
      }
      _pointers.clear();
      _inside.clear();
    }
  }

  bool _inButton(PointerEvent event) =>
      (Offset.zero & (context.size ?? Size.zero)).contains(event.localPosition);

  @override
  void dispose() {
    for (final pointer in _pointers.keys) {
      widget.game.release(pointer);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.spec.label,
    value: widget.spec.progress == null
        ? null
        : '${arabicDigits((widget.spec.progress! * 100).round())}٪',
    onTap: widget.spec.hold ? null : _activate,
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if (widget.game.panel != DrivePanel.playing) return;
        setState(() {
          _pointers[event.pointer] = widget.game.inputRevision;
          _inside.add(event.pointer);
        });
        if (widget.spec.hold) {
          widget.game.press(widget.spec.action, event.pointer);
        }
      },
      onPointerMove: (event) {
        if (widget.spec.hold || !_pointers.containsKey(event.pointer)) return;
        final inside = _inButton(event);
        if (_inside.contains(event.pointer) == inside) return;
        setState(() {
          if (inside) {
            _inside.add(event.pointer);
          } else {
            _inside.remove(event.pointer);
          }
        });
      },
      onPointerUp: (event) {
        final revision = _pointers[event.pointer];
        if (revision == null) return;
        setState(() {
          _pointers.remove(event.pointer);
          _inside.remove(event.pointer);
        });
        widget.game.release(event.pointer);
        if (!widget.spec.hold &&
            revision == widget.game.inputRevision &&
            _inButton(event)) {
          _activate();
        }
      },
      onPointerCancel: (event) {
        if (_pointers[event.pointer] == widget.game.inputRevision) {
          widget.game.cancelInput();
        }
      },
      child: AnimatedScale(
        scale: _inside.isNotEmpty ? .88 : 1,
        duration: const Duration(milliseconds: 95),
        curve: Curves.easeOut,
        child: _ControlFace(
          icon: widget.spec.icon,
          label: widget.showHint ? widget.spec.label : '',
          active: _inside.isNotEmpty || widget.spec.highlight,
          compact: widget.compact,
          circular: widget.spec.circular,
          progress: widget.spec.progress,
        ),
      ),
    ),
  );
}

class _ControlFace extends StatelessWidget {
  const _ControlFace({
    required this.icon,
    required this.label,
    this.active = false,
    this.compact = false,
    this.circular = false,
    this.progress,
  });
  final IconData icon;
  final String label;
  final bool active, compact, circular;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    if (circular) {
      final accent = progress != null
          ? Color.lerp(
              const Color(0xffff8079),
              const Color(0xff7bf2cd),
              progress!,
            )!
          : lanternGold;
      return Center(
        child: AspectRatio(
          aspectRatio: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  active ? const Color(0xe5483c2b) : const Color(0xd9364154),
                  const Color(0xe9141927),
                ],
              ),
              border: Border.all(
                color: accent.withValues(alpha: active ? .95 : .48),
              ),
              boxShadow: [
                if (active || progress != null)
                  BoxShadow(
                    color: accent.withValues(alpha: .42),
                    blurRadius: 9,
                  ),
              ],
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (progress case final value?)
                  Padding(
                    padding: const EdgeInsets.all(2),
                    child: CircularProgressIndicator(
                      value: value,
                      strokeWidth: 2.5,
                      color: accent,
                      backgroundColor: Colors.white12,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(6),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          icon,
                          color: active ? accent : warmPaper,
                          size: 23,
                        ),
                        if (progress case final value?)
                          Text(
                            '${arabicDigits((value * 100).round())}٪',
                            style: TextStyle(
                              color: accent,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          )
                        else if (label.isNotEmpty)
                          Text(
                            label,
                            style: const TextStyle(
                              color: warmPaper,
                              fontSize: 10,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: active ? lanternGold : nightPanel,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: active ? lanternGold : nightBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Flex(
              direction: compact ? Axis.vertical : Axis.horizontal,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  textDirection: TextDirection.ltr,
                  color: active ? nightInk : warmPaper,
                  size: 20,
                ),
                if (label.isNotEmpty) ...[
                  SizedBox(width: compact ? 0 : 3, height: compact ? 1 : 0),
                  Text(
                    label,
                    style: TextStyle(
                      color: active ? nightInk : warmPaper,
                      fontSize: 11,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AnalogControl extends StatefulWidget {
  const _AnalogControl({
    super.key,
    required this.game,
    required this.revision,
    required this.driving,
    required this.wheel,
    required this.showHint,
  });
  final DrivingGame game;
  final int revision;
  final bool driving, wheel, showHint;

  @override
  State<_AnalogControl> createState() => _AnalogControlState();
}

class _AnalogControlState extends State<_AnalogControl> {
  int? _pointer;
  int _revision = -1;
  Offset _knob = Offset.zero;
  double? _lastAngle;

  @override
  void didUpdateWidget(covariant _AnalogControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.revision != oldWidget.revision ||
        widget.driving != oldWidget.driving) {
      _clear();
    }
  }

  bool _owns(PointerEvent event) =>
      _pointer == event.pointer && _revision == widget.game.inputRevision;

  void _clear() {
    if (_pointer case final pointer?) widget.game.release(pointer);
    _pointer = null;
    _lastAngle = null;
    _knob = Offset.zero;
  }

  void _move(PointerEvent event) {
    if (!_owns(event)) return;
    final box = context.size;
    if (box == null) return;
    final centered = event.localPosition - box.center(Offset.zero);
    if (widget.wheel) {
      if (centered.distance < 8) {
        _lastAngle = null;
        return;
      }
      final angle = math.atan2(centered.dx, -centered.dy);
      final delta = angle - (_lastAngle ?? angle);
      _lastAngle = angle;
      final turn = math.atan2(math.sin(delta), math.cos(delta));
      setState(
        () => _knob = Offset(
          (_knob.dx + turn / 1.35).clamp(-1.0, 1.0).toDouble(),
          0,
        ),
      );
    } else {
      final raw = centered / math.max(1, box.shortestSide * .35);
      setState(() => _knob = raw.distance > 1 ? raw / raw.distance : raw);
    }
    widget.game.setStick(event.pointer, Offset(_knob.dx, -_knob.dy));
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.wheel ? 'دركسيون لمس' : 'عصا الحركة والتوجيه',
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if (_pointer != null || widget.game.panel != DrivePanel.playing) return;
        _pointer = event.pointer;
        _revision = widget.game.inputRevision;
        _move(event);
      },
      onPointerMove: _move,
      onPointerUp: (event) {
        if (_pointer == event.pointer) setState(_clear);
      },
      onPointerCancel: (event) {
        if (_owns(event)) widget.game.cancelInput();
        if (_pointer == event.pointer) setState(_clear);
      },
      child: _AnalogFace(
        wheel: widget.wheel,
        knob: _knob,
        label: widget.showHint ? (widget.driving ? 'توجيه' : 'مشي') : '',
      ),
    ),
  );
}

class _AnalogFace extends StatelessWidget {
  const _AnalogFace({
    required this.wheel,
    required this.knob,
    required this.label,
  });
  final bool wheel;
  final Offset knob;
  final String label;

  @override
  Widget build(BuildContext context) => Center(
    child: AspectRatio(
      aspectRatio: 1,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: CustomPaint(painter: _AnalogPainter(wheel, knob)),
          ),
          if (label.isNotEmpty)
            Align(
              alignment: const Alignment(0, .58),
              child: Text(
                label,
                style: const TextStyle(color: warmPaper, fontSize: 11),
              ),
            ),
        ],
      ),
    ),
  );
}

class _AnalogPainter extends CustomPainter {
  const _AnalogPainter(this.wheel, this.knob);
  final bool wheel;
  final Offset knob;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * .46;
    final fill = Paint()..color = nightPanel;
    canvas.drawCircle(center, radius, fill);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = nightBorder
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    if (wheel) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(knob.dx * 1.35);
      final rim = Paint()
        ..color = warmPaper
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * .13
        ..strokeCap = StrokeCap.round;
      canvas.drawCircle(Offset.zero, radius * .69, rim);
      for (final angle in [math.pi / 2, -math.pi / 6, -math.pi * 5 / 6]) {
        canvas.drawLine(
          Offset.zero,
          Offset(math.cos(angle), math.sin(angle)) * radius * .66,
          rim,
        );
      }
      canvas.restore();
    } else {
      canvas.drawCircle(
        center + knob * (radius * .51),
        radius * .33,
        Paint()..color = lanternGold.withValues(alpha: .83),
      );
    }
  }

  @override
  bool shouldRepaint(_AnalogPainter oldDelegate) =>
      oldDelegate.wheel != wheel || oldDelegate.knob != knob;
}
