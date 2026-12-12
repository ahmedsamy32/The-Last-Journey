import 'dart:async';
import 'dart:ui' show ViewFocusEvent, ViewFocusState;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../game/drive_audio.dart';
import '../game/drive_game.dart';
import '../game/drive_world.dart';
import '../storage/drive_store.dart';
import '../world/city_builder.dart';
import '../world/city_map_loader.dart';
import 'drive_controls.dart';
import 'drive_settings.dart';
import 'drive_theme.dart';
import 'drive_viewport.dart';
import 'shop_overlay.dart';
import 'world_loading_overlay.dart';

class DrivingScreen extends StatefulWidget {
  const DrivingScreen({
    super.key,
    required this.save,
    this.realCity = true,
    this.freeDrive = false,
  });
  final DriveStore save;
  final bool realCity, freeDrive;

  @override
  State<DrivingScreen> createState() => _DrivingScreenState();
}

class _DrivingScreenState extends State<DrivingScreen>
    with WidgetsBindingObserver {
  static final _keys = {
    LogicalKeyboardKey.keyA: DriveInput.left,
    LogicalKeyboardKey.arrowLeft: DriveInput.left,
    LogicalKeyboardKey.keyD: DriveInput.right,
    LogicalKeyboardKey.arrowRight: DriveInput.right,
    LogicalKeyboardKey.keyW: DriveInput.up,
    LogicalKeyboardKey.arrowUp: DriveInput.up,
    LogicalKeyboardKey.keyS: DriveInput.down,
    LogicalKeyboardKey.arrowDown: DriveInput.down,
    LogicalKeyboardKey.shiftLeft: DriveInput.jog,
    LogicalKeyboardKey.shiftRight: DriveInput.jog,
    LogicalKeyboardKey.keyF: DriveInput.interact,
    LogicalKeyboardKey.keyG: DriveInput.mount,
    LogicalKeyboardKey.keyE: DriveInput.flashlight,
    LogicalKeyboardKey.keyL: DriveInput.headlight,
    LogicalKeyboardKey.keyH: DriveInput.horn,
    LogicalKeyboardKey.keyC: DriveInput.camera,
    LogicalKeyboardKey.keyM: DriveInput.map,
    LogicalKeyboardKey.escape: DriveInput.pause,
  };

  final _focus = FocusNode(debugLabel: 'Driving excursion controls');
  final _audio = DriveAudio();
  DrivingGame? _game;
  bool _foreground = true;
  bool _showSettings = false;
  final _nativeInitialized = Completer<void>();
  final _nativeFrame = Completer<void>();
  WorldLoadingStage _stage = WorldLoadingStage.map;
  bool _loading = true;
  String? _loadError;
  bool _showNative = true;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    _foreground =
        binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
    widget.save.settings.addListener(_settingsChanged);
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      await _showStage(WorldLoadingStage.map);
      if (!mounted) return;
      final data = widget.realCity ? await CityMapLoader.load() : null;
      if (!mounted) return;

      await _showStage(WorldLoadingStage.streets);
      if (!mounted) return;
      final city = data == null
          ? null
          : await compute(
              CityBuilder.new,
              data,
              debugLabel: 'El Tal city layout',
            );
      if (!mounted) return;
      final map = DriveMap(city: city);
      final progress = await widget.save.readDriveProgress(
        city: widget.realCity,
        bounds: map.progressBounds,
        initial: map.initialProgress,
      );
      if (!mounted) return;
      final game = _game = DrivingGame(
        city: city,
        freeDrive: widget.freeDrive,
        progress: progress,
        settings: widget.save.settings.value,
        onSave: (progress) =>
            widget.save.saveDriveProgress(progress, city: widget.realCity),
        onSound: _audio.play,
        onFeedback: (event) => unawaited(_vibrate(event)),
      );
      await game.prepareTerrain();
      if (!mounted) return;

      await _showStage(WorldLoadingStage.buildings);
      if (!mounted) return;
      await Future.wait([
        game.prepareWorldModels(),
        game.prepareCharacterModels(),
        _waitForNative(_nativeInitialized.future),
      ]);
      if (!mounted) return;

      game.prepareInitialView();
      await _showStage(WorldLoadingStage.vehicle);
      if (!mounted) return;
      await _waitForNative(_nativeFrame.future);
      if (!mounted) return;
      // The loaded scene has also painted underneath the full-screen overlay.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;

      if (!_foreground) game.suspend();
      game.view.addListener(_syncAudio);
      setState(() => _loading = false);
      _syncAudio();
    } catch (error, stack) {
      debugPrint('Could not initialize the driving world: $error\n$stack');
      if (mounted) {
        setState(
          () => _loadError = error is NewerDriveSave
              ? 'الحفظ ده من إصدار أحدث. حدّث اللعبة عشان تكمّل رحلتك.'
              : 'تعذّر تجهيز خريطة التل الكبير.',
        );
      }
    }
  }

  Future<void> _showStage(WorldLoadingStage stage) async {
    setState(() => _stage = stage);
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(Duration.zero);
  }

  Future<void> _waitForNative(Future<void> event) async {
    if (!_showNative) return;
    await event.timeout(
      const Duration(seconds: 15),
      onTimeout: () {
        if (mounted) setState(() => _showNative = false);
      },
    );
  }

  void _syncAudio() {
    final game = _game;
    if (game == null || _loading) return;
    final settings = widget.save.settings.value;
    _audio.sync(
      enabled: _foreground && settings.soundEnabled,
      active: game.panel == DrivePanel.playing,
      nearCanal: game.view.value.nearCanal,
      volume: settings.volume,
    );
  }

  void _settingsChanged() {
    _game?.applySettings(widget.save.settings.value);
    _syncAudio();
    setState(() {});
  }

  Future<void> _vibrate(DriveFeedback event) async {
    try {
      await switch (event) {
        DriveFeedback.interaction => HapticFeedback.selectionClick(),
        DriveFeedback.collision => HapticFeedback.mediumImpact(),
      };
    } on PlatformException {
      // Some devices do not support haptic feedback.
    } on MissingPluginException {
      // The feedback channel is optional, including in widget tests.
    }
  }

  void _openSettings(DrivingGame game) {
    game.suspend();
    setState(() => _showSettings = true);
  }

  void _closeSettings() {
    setState(() => _showSettings = false);
    _focus.requestFocus();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground && !_loading) _game?.suspend();
    _syncAudio();
  }

  @override
  void didChangeViewFocus(ViewFocusEvent event) {
    if (event.state == ViewFocusState.unfocused && !_loading) {
      _game?.suspend();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.save.settings.removeListener(_settingsChanged);
    if (!_nativeInitialized.isCompleted) _nativeInitialized.complete();
    if (!_nativeFrame.isCompleted) _nativeFrame.complete();
    if (_game case final game?) {
      game.view.removeListener(_syncAudio);
      game.disposeSession(saveProgress: !_loading);
    }
    _audio.dispose();
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final game = _game;
    if (game == null || _loading) return KeyEventResult.ignored;
    if (event is KeyUpEvent) game.release(event.physicalKey);
    final action = _keys[event.logicalKey];
    if (action == null || _showSettings) return KeyEventResult.ignored;
    if (event is KeyDownEvent) game.press(action, event.physicalKey);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final game = _game;
    final showViewport =
        game != null &&
        _stage.index >= WorldLoadingStage.buildings.index &&
        _loadError == null;
    return Scaffold(
      body: Focus(
        autofocus: !_loading,
        canRequestFocus: !_loading,
        focusNode: _focus,
        onKeyEvent: _key,
        onFocusChange: (focused) {
          if (!focused && !_loading) game?.suspend();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (showViewport)
              DriveViewport(
                game: game,
                showModels: _showNative,
                simulate: !_loading,
                onNativeInitialized: () {
                  if (!_nativeInitialized.isCompleted) {
                    _nativeInitialized.complete();
                  }
                },
                onNativeFrame: () {
                  if (!_nativeFrame.isCompleted) _nativeFrame.complete();
                },
              ),
            if (_loading)
              WorldLoadingOverlay(
                stage: _stage,
                failed: _loadError != null,
                errorMessage: _loadError,
                onBack: () => Navigator.of(context).pop(),
              )
            else if (_showSettings)
              DriveSettingsFlow(
                save: widget.save,
                embedded: true,
                onClose: _closeSettings,
              )
            else if (game != null)
              DriveOverlayLayer(
                game: game,
                builder: (context, state) => _overlay(context, game, state),
              ),
          ],
        ),
      ),
    );
  }

  Widget _overlay(BuildContext context, DrivingGame game, DriveView state) {
    NightButton close(String label) =>
        NightButton(text: label, primary: true, onPressed: game.resume);
    Widget notice() =>
        Text(state.message, style: const TextStyle(color: lanternGold));
    if (state.panel == DrivePanel.playing) {
      return DrivingHud(
        game: game,
        state: state,
        settings: widget.save.settings.value,
      );
    }

    return switch (state.panel) {
      DrivePanel.dialogue => NightDialog(
        icon: Icons.chat_bubble_outline,
        title: state.location,
        children: [
          Text(state.message),
          NightButton(
            text: 'كمّل',
            primary: true,
            onPressed: game.closeDialogue,
          ),
        ],
      ),
      DrivePanel.routes => NightDialog(
        icon: Icons.alt_route,
        title: 'تحويلة تل البلد',
        children: [
          const Text('الطريق اللي قدّامك مقفول. اختار طريق من الاتنين.'),
          const Text(
            'الممر المختصر ضلمة وفيه ألواح فوق الحفرة. محتاج تنزل وتمشي على رجلك.',
          ),
          NightButton(
            text: DriveRoute.alley.label,
            onPressed: () => game.chooseRoute(DriveRoute.alley),
          ),
          const Text(
            'الشارع الجانبي واسع للمركبات. بوابة الشارع الجانبي تفتح من صندوق الكهربا.',
          ),
          NightButton(
            text: DriveRoute.lit.label,
            primary: true,
            onPressed: () => game.chooseRoute(DriveRoute.lit),
          ),
          close('ارجع'),
        ],
      ),
      DrivePanel.shop => ShopOverlay(
        game: game,
        state: state,
        initialTab: game.shopOpenedAtGarage ? 2 : 0,
      ),
      DrivePanel.orders => NightDialog(
        icon: Icons.inventory_2_outlined,
        title: 'طلبات التوصيل',
        children: [
          if (state.message.isNotEmpty) notice(),
          if (game.order != null)
            Text(
              'عندك طلب جاري للتسليم. العنوان الجاي ${state.destination?.label ?? ''}.',
            ),
          if (game.order == null)
            for (final order in DriveOrder.values)
              Wrap(
                spacing: 9,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${order.label} · ${arabicDigits(order.capacity)} طرود · ${arabicDigits(order.pay)} ج.م',
                  ),
                  TextButton(
                    onPressed: () => game.acceptOrder(order),
                    child: const Text('استلم الطلب'),
                  ),
                ],
              ),
          close('رجوع للشارع'),
        ],
      ),
      DrivePanel.map => NightDialog(
        icon: Icons.map_outlined,
        title: 'خريطة التوصيل',
        children: [
          const Text('مغامرة خيالية مستوحاة من التل الكبير'),
          for (final stage in DriveDistrict.values)
            Row(
              children: [
                CircleAvatar(
                  radius: 11,
                  backgroundColor: stage == state.district
                      ? lanternGold
                      : nightBorder,
                  foregroundColor: stage == state.district
                      ? nightInk
                      : warmPaper,
                  child: Text(
                    arabicDigits(stage.index + 1),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    stage.label,
                    style: TextStyle(
                      color: stage == state.district ? lanternGold : warmPaper,
                    ),
                  ),
                ),
                if (stage == state.district)
                  const Icon(Icons.my_location, size: 17, color: lanternGold)
                else if (stage.index <= state.checkpoint.index)
                  const Icon(Icons.check, size: 17, color: nightMuted),
              ],
            ),
          if (state.destination case final place?)
            Text(
              'العنوان الجاي ${place.label}',
              style: const TextStyle(color: lanternGold),
            ),
          const Text('وجهات تخطيطية لمشاوير جاية'),
          Text(
            [...futureVillages, ...futureLandmarks].join(' · '),
            style: const TextStyle(color: nightMuted),
          ),
          close('رجوع للمشوار'),
        ],
      ),
      DrivePanel.paused => NightDialog(
        icon: Icons.pause,
        title: 'استراحة',
        children: [
          const Text(
            'حرّك عصاية المشي، واسحب فوق عشان تلف الكاميرا. وأنت راكب استخدم البنزين والفرامل والتوجيه.',
          ),
          close('استئناف'),
          NightButton(
            text: 'الإعدادات',
            icon: Icons.settings_outlined,
            onPressed: () => _openSettings(game),
          ),
          NightButton(
            text: 'ارجع لنقطة الأمان',
            onPressed: game.recoverCheckpoint,
          ),
          NightButton(
            text: 'القائمة الرئيسية',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      DrivePanel.results => NightDialog(
        icon: Icons.check_circle_outline,
        title: 'التوصيل تم',
        children: [
          if (state.message.isNotEmpty) Text(state.message),
          Text(
            'المكسب ${arabicDigits(state.reward)} ج.م',
            style: const TextStyle(
              color: lanternGold,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text('إجمالي الرصيد ${arabicDigits(state.money)} ج.م'),
          if (state.goldReward > 0)
            CurrencyPill(currency: ShopCurrency.gold, amount: state.goldReward),
          close('كمّل الجولة'),
        ],
      ),
      DrivePanel.playing => const SizedBox.shrink(),
    };
  }
}
