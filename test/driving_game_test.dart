import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show ViewFocusDirection, ViewFocusEvent, ViewFocusState;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:last_delivery/game/control_settings.dart';
import 'package:last_delivery/game/drive_game.dart';
import 'package:last_delivery/game/drive_world.dart';
import 'package:last_delivery/main.dart';
import 'package:last_delivery/storage/drive_store.dart';
import 'package:last_delivery/ui/about_screen.dart';
import 'package:last_delivery/ui/drive_controls.dart';
import 'package:last_delivery/ui/drive_settings.dart';
import 'package:last_delivery/ui/driving_screen.dart';
import 'package:last_delivery/ui/drive_theme.dart';
import 'package:last_delivery/ui/drive_viewport.dart';
import 'package:last_delivery/ui/world_loading_overlay.dart';
import 'package:last_delivery/world/city_map_loader.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Preferences implements SharedPreferencesAsync {
  final values = <String, String>{};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void advance(DrivingGame game, double seconds) {
  for (var tick = 0; tick < (seconds * 20).round(); tick++) {
    game.update(.05);
  }
}

void mockAudioPlatform() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final streams = <String, MockStreamHandlerEventSink>{};
  messenger.setMockMethodCallHandler(
    const MethodChannel('xyz.luan/audioplayers.global'),
    (_) async => null,
  );
  messenger.setMockStreamHandler(
    const EventChannel('xyz.luan/audioplayers.global/events'),
    MockStreamHandler.inline(onListen: (_, _) {}),
  );
  messenger.setMockMethodCallHandler(
    const MethodChannel('xyz.luan/audioplayers'),
    (call) async {
      final id = (call.arguments as Map)['playerId'] as String;
      if (call.method == 'create') {
        messenger.setMockStreamHandler(
          EventChannel('xyz.luan/audioplayers/events/$id'),
          MockStreamHandler.inline(
            onListen: (_, sink) {
              streams[id] = sink;
            },
            onCancel: (_) {
              streams.remove(id);
            },
          ),
        );
      } else if (call.method == 'setSourceUrl' ||
          call.method == 'setSourceBytes') {
        streams[id]?.success({'event': 'audio.onPrepared', 'value': true});
      } else if (call.method == 'getCurrentPosition' ||
          call.method == 'getDuration') {
        return 0;
      }
      return null;
    },
  );
}

Future<void> pumpWorldReady(
  WidgetTester tester, {
  Set<WorldLoadingStage>? stages,
}) async {
  final loading = find.byType(WorldLoadingOverlay);
  final viewport = find.byType(DriveViewport);
  for (var i = 0; i < 200; i++) {
    if (loading.evaluate().isNotEmpty) {
      final overlay = tester.widget<WorldLoadingOverlay>(loading);
      expect(overlay.failed, isFalse);
      stages?.add(overlay.stage);
      if (viewport.evaluate().isNotEmpty) {
        expect(tester.widget<DriveViewport>(viewport).simulate, isFalse);
      }
    } else if (viewport.evaluate().isNotEmpty) {
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 12)),
    );
    await tester.pump(const Duration(milliseconds: 32));
  }
  final phase = loading.evaluate().isEmpty
      ? 'no loading screen'
      : tester.widget<WorldLoadingOverlay>(loading).stage.name;
  fail('The driving world did not finish loading ($phase).');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('city save recovery uses the office and preserves saves from newer versions', () async {
    final prefs = _Preferences();
    final store = await DriveStore.open(preferences: prefs);
    addTearDown(store.dispose);
    const point = Offset(-80, -40);
    const bounds = Rect.fromLTRB(-100, -100, 100, 100);
    const initial = DriveProgress(
      position: point,
      owned: {DriveVehicle.bicycle},
      vehicle: DriveParked(DriveVehicle.bicycle, Offset(-79, -40), 0),
    );
    for (final invalid in ['[]', '{', '{"version":1}']) {
      prefs.values[DriveStore.cityKey] = invalid;
      final recovered = await store.readDriveProgress(
        city: true,
        bounds: bounds,
        initial: initial,
      );
      expect(recovered.position, point);
      expect(recovered.vehicle?.kind, DriveVehicle.bicycle);
    }
    final brokenPosition = initial.encode()
      ..['at'] = ['bad']
      ..['wallet'] = 150;
    prefs.values[DriveStore.cityKey] = jsonEncode(brokenPosition);
    final recovered = await store.readDriveProgress(
      city: true,
      bounds: bounds,
      initial: initial,
    );
    expect(recovered.position, point);
    expect(recovered.money, 150);
    prefs.values[DriveStore.cityKey] = jsonEncode(initial.encode());
    final migrated = await store.readDriveProgress(city: true, bounds: bounds);
    expect(migrated.position, point * .72);
    expect(migrated.vehicle!.position, const Offset(-79, -40) * .72);
    store.saveDriveProgress(migrated, city: true);
    final reloaded = await store.readDriveProgress(city: true, bounds: bounds);
    expect(reloaded.position, migrated.position);
    expect(reloaded.vehicle!.position, migrated.vehicle!.position);
    final newer = jsonEncode({
      'version': DriveProgress.version + 1,
      'wallet': 300,
    });
    prefs.values[DriveStore.cityKey] = newer;
    await expectLater(
      store.readDriveProgress(city: true, bounds: bounds, initial: initial),
      throwsA(isA<NewerDriveSave>()),
    );
    expect(prefs.values[DriveStore.cityKey], newer);
  });

  testWidgets('viewport suspends its clock while out of view', (tester) async {
    final game = DrivingGame();
    addTearDown(game.disposeSession);
    Widget viewport(bool enabled) => TickerMode(
      enabled: enabled,
      child: DriveViewport(game: game, showModels: false),
    );

    await tester.pumpWidget(viewport(true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    final beforePause = game.elapsed;
    expect(beforePause, closeTo(.032, .00001));

    await tester.pumpWidget(viewport(false));
    await tester.pump(const Duration(seconds: 5));
    expect(game.elapsed, beforePause);

    await tester.pumpWidget(viewport(true));
    await tester.pump();
    expect(game.elapsed, beforePause);
    await tester.pump(const Duration(milliseconds: 24));
    expect(game.elapsed - beforePause, closeTo(.024, .00001));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'control settings clamp invalid saved values and reset only the layout',
    () {
      final config = ControlLayoutConfig.decode({
        'version': 1,
        'steeringMode': 'wheel',
        'steeringSensitivity': 7,
        'cameraSensitivity': .2,
        'volume': .63,
        'hapticsEnabled': false,
        'placements': {
          'gas': {'x': -3, 'y': 4, 'scale': 2.1, 'opacity': .1},
          'unknown': {'x': .2, 'y': .2},
        },
      });
      final gas = config.placement(DriveControl.gas);
      expect(gas.center, const Offset(0, 1));
      expect(gas.scale, 1.4);
      expect(gas.opacity, .4);
      expect(config.steeringSensitivity, 2);
      expect(config.cameraSensitivity, .5);
      expect(config.graphicsQuality, GraphicsQuality.medium);

      final saved = ControlLayoutConfig.decode(
        jsonDecode(jsonEncode(config.encode())),
      );
      expect(saved.steeringMode, SteeringMode.wheel);
      expect(saved.placements.length, 1);
      expect(saved.placement(DriveControl.gas).center, gas.center);
      final mirrored = saved.copyWith(handedness: ControlHandedness.reversed);
      expect(mirrored.placement(DriveControl.gas).center, const Offset(1, 1));

      final reset = mirrored.resetLayout();
      expect(reset.placements, isEmpty);
      expect(reset.placement(DriveControl.gas).scale, 1);
      expect(reset.placement(DriveControl.gas).opacity, 1);
      expect(reset.handedness, ControlHandedness.reversed);
      expect(reset.volume, .63);
      expect(reset.hapticsEnabled, isFalse);
    },
  );

  test('controls are saved separately from the existing Salam drive', () async {
    final prefs = _Preferences();
    prefs.values[DriveStore.settingsKey] = jsonEncode({
      'sound': false,
      'version': 3,
    });
    final store = await DriveStore.open(preferences: prefs);
    addTearDown(store.dispose);
    expect(store.settings.value.soundEnabled, isFalse);

    const at = Offset(330, 4.5);
    store.saveDriveProgress(
      const DriveProgress(
        money: 1360,
        owned: {DriveVehicle.tukTuk},
        vehicle: DriveParked(DriveVehicle.tukTuk, at, 1.52),
        position: at,
        mounted: true,
        mission: DriveMission.carrying,
        checkpoint: DriveDistrict.salam,
        battery: 31,
      ),
    );
    await store.flush();
    final before = prefs.values[DriveStore.driveKey];
    final oldSettings = prefs.values[DriveStore.settingsKey];
    store.saveSettings(
      store.settings.value.copyWith(
        steeringMode: SteeringMode.joystick,
        soundEnabled: true,
        volume: .45,
        graphicsQuality: GraphicsQuality.low,
        placements: const {
          DriveControl.brake: ControlPlacement(
            center: Offset(.2, .7),
            scale: 1.22,
            opacity: .66,
          ),
        },
      ),
    );
    await store.flush();

    expect(prefs.values[DriveStore.driveKey], before);
    expect(prefs.values[DriveStore.settingsKey], oldSettings);
    final reopened = await DriveStore.open(preferences: prefs);
    addTearDown(reopened.dispose);
    expect(reopened.settings.value.steeringMode, SteeringMode.joystick);
    expect(reopened.settings.value.placement(DriveControl.brake).opacity, .66);
    expect(reopened.settings.value.volume, .45);
    expect(reopened.settings.value.graphicsQuality, GraphicsQuality.low);
    reopened.saveSettings(reopened.settings.value.resetLayout());
    final progress = await reopened.readDriveProgress();
    expect(progress.money, 1360);
    expect(progress.owned, {DriveVehicle.tukTuk});
    expect(progress.vehicle!.position, at);
    expect(progress.mission, DriveMission.carrying);
    expect(progress.checkpoint, DriveDistrict.salam);
    expect(progress.battery, 31);
    expect(prefs.values[DriveStore.driveKey], before);
  });

  test(
    'the placement engine protects the status bar and neighboring buttons',
    () {
      final crowded = const ControlLayoutConfig.defaults().copyWith(
        placements: {
          for (final id in DriveControl.values)
            id: const ControlPlacement(center: Offset(1, 0), scale: 1.4),
        },
      );
      for (final size in [const Size(960, 410), const Size(340, 206)]) {
        final layout = ControlBoardLayout(size, crowded);
        expect(layout.boxes.length, DriveControl.values.length);
        final boxes = layout.boxes.values.toList();
        for (final (i, rect) in boxes.indexed) {
          expect(rect.left, greaterThanOrEqualTo(layout.area.left - .001));
          expect(rect.top, greaterThanOrEqualTo(layout.area.top - .001));
          expect(rect.right, lessThanOrEqualTo(layout.area.right + .001));
          expect(rect.bottom, lessThanOrEqualTo(layout.area.bottom + .001));
          expect(
            boxes.skip(i + 1).any((other) => other.overlaps(rect)),
            isFalse,
          );
        }
      }
    },
  );

  test('the default utility row sits in the upper left at every viewport', () {
    final defaults = const ControlLayoutConfig.defaults();
    for (final size in [
      const Size(1560, 690),
      const Size(784, 344),
      const Size(340, 206),
    ]) {
      final board = ControlBoardLayout(size, defaults);
      final controls = [
        for (final id in DriveControl.utilityRow) board.boxes[id]!,
      ];
      expect(controls.first.topLeft, Offset.zero);
      expect(
        board.wallet.center,
        Offset(size.width / 2, controls.first.center.dy),
      );
      expect(board.wallet.right, lessThan(board.statusLeft));
      for (final (index, rect) in controls.indexed) {
        expect(rect.bottom, lessThanOrEqualTo(board.area.top));
        expect(rect.center.dy, controls.first.center.dy);
        expect(rect.right, lessThan(board.wallet.left));
        if (index > 0) {
          expect(rect.left, greaterThan(controls[index - 1].right));
        }
      }
      final preview = ControlBoardLayout(size, defaults, editing: true);
      expect(preview.boxes[DriveControl.camera]!.top, preview.area.top);
      expect(
        preview.boxes[DriveControl.camera]!.left,
        board.boxes[DriveControl.camera]!.left,
      );
    }
    final withCutout = ControlBoardLayout(
      const Size(760, 344),
      defaults,
      centerOffset: -12,
    );
    expect(withCutout.wallet.center.dx + 32, 400);
  });

  test(
    'version one moves the old automatic row and preserves edited positions',
    () {
      final old = {
        'version': 1,
        'placements': {
          for (final id in DriveControl.values)
            id.name: {
              'x': id == DriveControl.camera ? .71 : id.defaultCenter.dx,
              'y': id == DriveControl.camera ? .48 : .105,
              'scale': id == DriveControl.map ? .90 : 1.0,
              'opacity': .8,
            },
        },
      };
      final config = ControlLayoutConfig.decode(old);
      expect(config.usesUtilityRow(DriveControl.map), isTrue);
      expect(config.placement(DriveControl.map).scale, .90);
      expect(config.placement(DriveControl.map).opacity, .8);
      expect(config.usesUtilityRow(DriveControl.camera), isFalse);
      expect(
        config.placement(DriveControl.camera).center,
        const Offset(.71, .48),
      );
      final moved = config.copyWith(
        placements: {
          ...config.placements,
          DriveControl.map: const ControlPlacement(center: Offset(.20, .105)),
        },
      );
      final reloaded = ControlLayoutConfig.decode(moved.encode());
      expect(reloaded.usesUtilityRow(DriveControl.map), isFalse);
    },
  );

  testWidgets('camera and map work from the top row while walking', (
    tester,
  ) async {
    final game = DrivingGame();
    addTearDown(game.disposeSession);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: DrivingHud(
              game: game,
              state: game.view.value,
              settings: const ControlLayoutConfig.defaults(),
            ),
          ),
        ),
      ),
    );
    final map = find.byKey(const ValueKey(DriveControl.map));
    final camera = find.byKey(const ValueKey(DriveControl.camera));
    expect(tester.getTopLeft(map).dy, closeTo(8, .1));
    expect(tester.getTopLeft(camera).dy, closeTo(8, .1));
    await tester.tap(camera);
    expect(game.cameraMode, DriveCamera.firstPerson);
    await tester.tap(map);
    expect(game.panel, DrivePanel.map);
    game.resume();
    await tester.tap(find.byKey(const ValueKey(DriveControl.shop)));
    expect(game.panel, DrivePanel.shop);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('forward walking follows the camera that the player is turning', () {
    final main = DrivingGame(settings: const ControlLayoutConfig.defaults());
    final sensitive = DrivingGame(
      settings: const ControlLayoutConfig.defaults().copyWith(
        cameraSensitivity: 2,
      ),
    );
    addTearDown(main.disposeSession);
    addTearDown(sensitive.disposeSession);
    const drag = Offset(25, 0);
    main.orbit(drag);
    sensitive.orbit(drag);
    advance(main, 1);
    advance(sensitive, 1);
    expect(sensitive.cameraYaw, lessThan(main.cameraYaw - .1));

    final start = main.position;
    final yaw = main.cameraYaw;
    main.press(DriveInput.up, 'forward');
    advance(main, .40);
    expect(main.position.dx, greaterThan(start.dx));
    final actualDirection = main.position - start;
    expect(
      actualDirection.direction,
      closeTo(Offset(math.sin(yaw), math.cos(yaw)).direction, .05),
    );
  });

  testWidgets(
    'touch steering, gas and horn stay independent until cancellation',
    (tester) async {
      tester.view.physicalSize = const Size(960, 430);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const at = Offset(90, .15);
      final sounds = <DriveSound>[];
      final game = DrivingGame(
        progress: const DriveProgress(
          position: at,
          vehicle: DriveParked(DriveVehicle.motorcycle, at, 1.5707963267948966),
          owned: {DriveVehicle.motorcycle},
          mounted: true,
        ),
        onSound: sounds.add,
      );
      addTearDown(game.disposeSession);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: ValueListenableBuilder<DriveView>(
                valueListenable: game.view,
                builder: (context, view, _) => DrivingHud(
                  game: game,
                  state: view,
                  settings: const ControlLayoutConfig.defaults(),
                ),
              ),
            ),
          ),
        ),
      );

      expect(
        tester.getCenter(find.text('يسار')).dx,
        lessThan(tester.getCenter(find.text('يمين')).dx),
      );
      final gas = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey(DriveControl.gas))),
        pointer: 11,
      );
      final right = await tester.startGesture(
        tester.getCenter(find.text('يمين')),
        pointer: 12,
      );
      final horn = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey(DriveControl.horn))),
        pointer: 13,
      );
      await horn.up();
      expect(sounds, contains(DriveSound.horn));
      advance(game, .4);
      expect(game.speed, greaterThan(1));
      expect(game.steer, greaterThan(0));

      await right.cancel();
      await tester.pump();
      final cancelledAt = game.position;
      await gas.moveBy(const Offset(3, -2));
      advance(game, .2);
      expect(game.position, cancelledAt);
      expect(game.steer, 0);
      await gas.up();

      final yaw = game.cameraYaw;
      final camera = await tester.startGesture(
        const Offset(467, 137),
        pointer: 14,
      );
      await camera.moveBy(const Offset(45, 0));
      await camera.up();
      advance(game, .6);
      expect(game.cameraYaw, lessThan(yaw - .15));

      final active = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey(DriveControl.gas))),
        pointer: 15,
      );
      game.press(DriveInput.right, 'keyboard-steer');
      advance(game, .2);
      expect(game.speed, greaterThan(0));
      game.suspend();
      expect(game.panel, DrivePanel.paused);
      game.resume();
      final pausedAt = game.position;
      advance(game, .2);
      expect(game.position, pausedAt);
      expect(game.steer, 0);
      await active.up();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'the layout editor moves a control and only applies a saved draft',
    (tester) async {
      tester.view.physicalSize = const Size(960, 430);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final saved = <ControlLayoutConfig>[];
      var cancelled = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: ControlLayoutEditorOverlay(
                config: const ControlLayoutConfig.defaults(),
                onSave: saved.add,
                onCancel: () => cancelled++,
              ),
            ),
          ),
        ),
      );

      final gas = find.byKey(const ValueKey('editor-gas'));
      final start = tester.getCenter(gas);
      await tester.drag(gas, const Offset(-145, -55));
      await tester.pump();
      expect((tester.getCenter(gas) - start).distance, greaterThan(25));
      expect(saved, isEmpty);
      await tester.tap(find.text('حفظ التخطيط'));
      expect(saved.single.placements, contains(DriveControl.gas));

      await tester.tap(find.text('استعادة الافتراضي'));
      await tester.pump();
      expect(tester.getCenter(gas), start);
      await tester.tap(find.text('إلغاء'));
      expect(cancelled, 1);
      expect(saved, hasLength(1));
    },
  );

  testWidgets('the Old Hamada Mosque plaque opens a read-only dialogue', (
    tester,
  ) async {
    final save = await DriveStore.open(preferences: _Preferences());
    final plaque = DrivePlace.hamadaOldMosquePlaque;
    save.saveDriveProgress(
      DriveProgress(
        position: plaque.point,
        battery: 62,
        money: 380,
        checkpoint: DriveDistrict.hamada,
        mission: DriveMission.carrying,
        owned: const {DriveVehicle.bicycle},
      ),
    );
    mockAudioPlatform();
    await tester.pumpWidget(
      MaterialApp(home: DrivingScreen(save: save, realCity: false)),
    );
    await pumpWorldReady(tester);
    await tester.pump(const Duration(milliseconds: 400));
    final game = tester.widget<DriveViewport>(find.byType(DriveViewport)).game;
    final landmark = game.map.buildings.singleWhere(
      (site) => site.sign == 'مسجد الحمادة القديم',
    );
    expect(landmark.nameStatus, 'ownerConfirmed');
    expect(landmark.visualStatus, 'unverifiedNeedsLocalReference');
    expect(game.district, DriveDistrict.hamada);
    expect(game.view.value.action, plaque);

    final progress = game.progress.encode();
    await tester.tap(find.text('اقرأ لوحة المسجد'));
    await tester.pump();
    expect(game.panel, DrivePanel.dialogue);
    expect(
      find.text('مسجد الحمادة القديم\nالحمادة · التل الكبير'),
      findsOneWidget,
    );
    advance(game, 2);
    expect(game.progress.encode(), progress);
    await tester.tap(find.text('كمّل'));
    await tester.pump();
    expect(game.panel, DrivePanel.playing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('chapter one runs through all five stages and pays at the workshop', () {
    final game = DrivingGame(progress: const DriveProgress(battery: 0));
    addTearDown(game.disposeSession);
    final visited = <DriveDistrict>[game.district];
    void walk(DriveInput input, bool Function() arrived, {double budget = 45}) {
      const walker = 'chapter-walk';
      game.press(input, walker);
      for (var i = 0; i < budget * 20 && !arrived(); i++) {
        game.update(.05);
        if (visited.last != game.district) visited.add(game.district);
      }
      game.release(walker);
      expect(arrived(), isTrue, reason: 'Stopped too soon at ${game.position}');
    }

    expect(game.district, DriveDistrict.salam);
    expect(game.destination, DrivePlace.pickup);
    game.tap(DriveInput.camera);
    walk(DriveInput.up, () => game.position.dx >= 19);
    game.tap(DriveInput.interact);
    expect(game.mission, DriveMission.carrying);
    expect(game.view.value.message, contains('تل البلد'));
    expect(game.destination, DrivePlace.railway);
    game.closeDialogue();

    walk(DriveInput.up, () => game.position.dx >= 114.9);
    expect(game.district, DriveDistrict.canal);
    expect(game.nearCanal, isTrue);
    expect(game.map.elevation(game.position), greaterThan(2.6));
    expect(game.map.solid(const Offset(114, 15), .32), isTrue);
    walk(DriveInput.up, () => game.position.dx >= 156.4);
    expect(game.checkpoint, DriveDistrict.hamada);
    game.tap(DriveInput.interact);
    expect(game.money, 30);
    game.closeDialogue();
    game.tap(DriveInput.interact);
    expect(game.money, 30);

    walk(DriveInput.up, () => game.position.dx >= 188);
    expect(visited, DriveDistrict.values);
    expect(game.checkpoint, DriveDistrict.balad);
    game.tap(DriveInput.interact);
    expect(game.panel, DrivePanel.routes);
    game.chooseRoute(DriveRoute.lit);
    walk(DriveInput.left, () => game.position.dy >= 22.3);
    walk(DriveInput.up, () => game.position.dx >= 197.5);
    game.tap(DriveInput.interact);
    expect(game.breakerOn, isTrue);
    expect(game.money, 60);
    game.closeDialogue();

    walk(DriveInput.up, () => game.position.dx >= 279, budget: 38);
    walk(DriveInput.right, () => game.position.dy <= 9.25);
    walk(DriveInput.up, () => game.position.dx >= 406, budget: 48);
    walk(DriveInput.right, () => game.position.dy <= -11.0);
    expect(game.view.value.action, DrivePlace.sign);
    game.tap(DriveInput.interact);
    game.closeDialogue();
    walk(DriveInput.up, () => game.position.dx >= 423.2);
    expect(game.view.value.action, isNot(DrivePlace.delivery));
    walk(DriveInput.right, () => game.position.dy <= -24.9);
    expect(DriveMap.workshopInterior.contains(game.position), isTrue);
    game.tap(DriveInput.interact);
    expect(game.mission, DriveMission.delivered);
    expect(game.money, 210);
    game.closeDialogue();
    expect(game.view.value.reward, 150);
    game.resume();
    game.tap(DriveInput.interact);
    expect(game.money, 210);
  });

  test('railway waits for the crossing to clear then blocks entry while the train passes', () {
    final sounds = <DriveSound>[];
    final crossing = DrivingGame(
      progress: const DriveProgress(position: Offset(67.1, 9.45)),
      onSound: sounds.add,
    );
    addTearDown(crossing.disposeSession);
    crossing.tap(DriveInput.camera);
    advance(crossing, 19);
    expect(crossing.railwayPhase, DriveRailPhase.warning);
    expect(crossing.position.dx, 67.1);
    expect(sounds, contains(DriveSound.railWarning));

    crossing.press(DriveInput.up, 'cross');
    advance(crossing, 2.4);
    crossing.release('cross');
    expect(crossing.position.dx, greaterThan(73));
    expect(crossing.railwayPhase, DriveRailPhase.passing);
    expect(sounds, contains(DriveSound.railJoint));
    crossing.press(DriveInput.down, 'return');
    advance(crossing, 1.5);
    crossing.release('return');
    expect(
      crossing.position.dx,
      greaterThanOrEqualTo(DriveMap.railStop.right + .32 - .001),
    );
    advance(crossing, 8);
    expect(crossing.railwayPhase, DriveRailPhase.open);
  });

  test('the bridge accepts vehicles while the canal blocks bypasses on either bank', () {
    final map = DriveMap();
    expect(
      map.elevation(const Offset(115, 4), driving: true),
      DriveMap.deckHeight,
    );
    expect(map.drivable(const Offset(115, 4), .85), isTrue);
    expect(map.solid(const Offset(115, 18), .32), isTrue);
    expect(map.solid(const Offset(68, -16), .32), isTrue);
    const at = Offset(96, 4.7);
    final game = DrivingGame(
      progress: const DriveProgress(
        position: at,
        vehicle: DriveParked(DriveVehicle.tukTuk, at, 1.5707963267948966),
        owned: {DriveVehicle.tukTuk},
        mounted: true,
      ),
    );
    addTearDown(game.disposeSession);
    game.press(DriveInput.up, 'cross-bridge');
    for (var i = 0; i < 190 && game.position.dx < 142; i++) {
      game.update(.05);
    }
    game.release('cross-bridge');
    expect(game.position.dx, greaterThanOrEqualTo(142));
    expect(game.isDriving, isTrue);
  });

  test('version two delivery progress survives the new chapter geography', () {
    const oldGarage = Offset(116, 6.1);
    final raw = const DriveProgress(
      money: 855,
      owned: {DriveVehicle.motorcycle},
      vehicle: DriveParked(
        DriveVehicle.motorcycle,
        oldGarage,
        1.57,
        headlights: true,
      ),
      mounted: true,
      position: oldGarage,
      battery: 42,
      mission: DriveMission.carrying,
      checkpoint: DriveDistrict.hamada,
      helperPaid: true,
    ).encode()..['version'] = 2;
    final migrated = DriveProgress.decode(raw);
    expect(migrated.money, 855);
    expect(migrated.owned, {DriveVehicle.motorcycle});
    expect(migrated.mounted, isTrue);
    expect(migrated.position, DriveMap.garageSpawn);
    expect(migrated.vehicle?.headlights, isTrue);
    expect(migrated.mission, DriveMission.carrying);
    expect(migrated.battery, 42);
    expect(migrated.helperPaid, isTrue);
    final finished = DriveProgress.decode({
      ...raw,
      'version': 2,
      'at': [423.4, -21],
      'mounted': false,
      'mission': 'delivered',
      'checkpoint': 'salam',
      'foundSign': true,
    });
    expect(finished.checkpoint, DriveDistrict.balad);
    expect(finished.mission, DriveMission.delivered);
    expect(finished.foundSign, isTrue);
    expect(DriveProgress.decode(finished.encode()).money, 855);
  });

  test('handheld battery only drains in play and shuts off at zero', () {
    final game = DrivingGame(progress: const DriveProgress(battery: 5));
    addTearDown(game.disposeSession);
    advance(game, 3);
    expect(game.battery, 5);
    game.tap(DriveInput.flashlight);
    advance(game, 4);
    expect(game.battery, closeTo(3, .001));
    game.tap(DriveInput.map);
    advance(game, 10);
    expect(game.battery, closeTo(3, .001));
    game.resume();
    game.tap(DriveInput.pause);
    advance(game, 6);
    expect(game.battery, closeTo(3, .001));
    game.resume();
    advance(game, 6);
    expect(game.battery, 0);
    expect(game.flashlightOn, isFalse);
  });

  test('workshop pays once even when the battery is empty', () {
    final game = DrivingGame(
      progress: DriveProgress(
        position: DrivePlace.delivery.point,
        mission: DriveMission.carrying,
        foundSign: true,
        battery: 0,
      ),
    );
    addTearDown(game.disposeSession);
    game.tap(DriveInput.interact);
    expect(game.money, 150);
    expect(game.mission, DriveMission.delivered);
    game.tap(DriveInput.interact);
    expect(game.panel, DrivePanel.results);
    expect(game.view.value.reward, 150);
    game.resume();
    game.tap(DriveInput.interact);
    expect(game.money, 150);
    final restored = DrivingGame(progress: game.progress);
    addTearDown(restored.disposeSession);
    restored.tap(DriveInput.interact);
    expect(restored.money, 150);
  });

  test('the showroom deducts each purchase once and the rider can park', () {
    final game = DrivingGame(
      progress: DriveProgress(money: 900, position: DrivePlace.garage.point),
    );
    addTearDown(game.disposeSession);
    game.tap(DriveInput.interact);
    expect(game.panel, DrivePanel.shop);
    expect(game.selectVehicle(DriveVehicle.tukTuk), isFalse);
    expect(game.selectVehicle(DriveVehicle.motorcycle), isTrue);
    expect(game.money, 250);
    expect(game.selectVehicle(DriveVehicle.motorcycle), isTrue);
    expect(game.money, 250);
    game.resume();
    game.press(DriveInput.right, 'step-to-curb');
    advance(game, .45);
    game.release('step-to-curb');
    game.tap(DriveInput.mount);
    expect(game.isDriving, isTrue);
    game.tap(DriveInput.headlight);
    expect(game.headlights, isTrue);
    expect(game.battery, 100);
    final parked = game.position;
    game.tap(DriveInput.mount);
    expect(game.isDriving, isFalse);
    expect(game.vehicle!.position, parked);
    expect(game.position, isNot(parked));
    game.tap(DriveInput.mount);
    expect(game.isDriving, isTrue);
    expect(game.position, parked);
  });

  test('vehicle drives forward, turns and reverses after braking', () {
    const at = Offset(90, .15);
    final game = DrivingGame(
      progress: const DriveProgress(
        position: at,
        vehicle: DriveParked(DriveVehicle.motorcycle, at, 1.5707963267948966),
        owned: {DriveVehicle.motorcycle},
        mounted: true,
      ),
    );
    addTearDown(game.disposeSession);
    game.press(DriveInput.up, 'gas');
    advance(game, .55);
    expect(game.position.dx, greaterThan(at.dx));
    final originalYaw = game.yaw;
    game.press(DriveInput.right, 'steer');
    advance(game, .20);
    expect(game.yaw, isNot(closeTo(originalYaw, .017)));
    game.release('steer');
    game.release('gas');
    game.press(DriveInput.down, 'brake');
    advance(game, 1.3);
    expect(game.speed, lessThan(0));
  });

  test('bulk orders require capacity and only pay after the last stop', () {
    final unsupported = DrivingGame(
      progress: DriveProgress(
        position: DrivePlace.orders.point,
        mission: DriveMission.delivered,
      ),
    );
    addTearDown(unsupported.disposeSession);
    unsupported.tap(DriveInput.interact);
    expect(unsupported.acceptOrder(DriveOrder.bulk), isFalse);
    expect(unsupported.acceptOrder(DriveOrder.bread), isTrue);

    const cargoVehicle = DriveParked(
      DriveVehicle.tukTuk,
      Offset(43, -5.9),
      1.57,
    );
    final player = DrivingGame(
      progress: DriveProgress(
        position: DrivePlace.orders.point,
        mission: DriveMission.delivered,
        vehicle: cargoVehicle,
        owned: const {DriveVehicle.tukTuk},
      ),
    );
    addTearDown(player.disposeSession);
    player.tap(DriveInput.interact);
    expect(player.acceptOrder(DriveOrder.bulk), isTrue);
    expect(player.cargo, 3);
    expect(player.money, 0);

    final paid = DrivingGame(
      progress: DriveProgress(
        position: DrivePlace.pharmacy.point,
        mission: DriveMission.delivered,
        vehicle: const DriveParked(DriveVehicle.tukTuk, Offset(334, 5.9), 1.57),
        owned: const {DriveVehicle.tukTuk},
        order: DriveOrder.bulk,
        stop: 2,
        battery: 0,
      ),
    );
    addTearDown(paid.disposeSession);
    paid.tap(DriveInput.interact);
    expect(paid.money, 310);
    expect(paid.order, isNull);
    expect(paid.cargo, 0);
  });

  test(
    'a 3D drive save and settings coexist with the archived fantasy save',
    () async {
      final prefs = _Preferences();
      final legacy = jsonEncode({
        'version': 1,
        'checkpoint': {'energy': 34},
      });
      prefs.values[DriveStore.legacyKey] = legacy;
      prefs.values[DriveStore.settingsKey] = jsonEncode({
        'version': 3,
        'checkpoint': {'scene': 'hamada'},
      });
      final store = await DriveStore.open(preferences: prefs);
      addTearDown(store.dispose);
      store.setSound(false);
      const at = Offset(168, 5.2);
      store.saveDriveProgress(
        const DriveProgress(
          money: 475,
          owned: {DriveVehicle.bicycle},
          vehicle: DriveParked(DriveVehicle.bicycle, at, 1.52),
          position: at,
          mounted: true,
          yaw: 1.52,
          battery: 68,
          mission: DriveMission.carrying,
          checkpoint: DriveDistrict.balad,
          route: DriveRoute.lit,
          breakerOn: true,
        ),
      );
      await store.flush();
      expect(prefs.values[DriveStore.archiveKey], legacy);
      final settings = jsonDecode(prefs.values[DriveStore.settingsKey]!);
      expect(settings['checkpoint'], {'scene': 'hamada'});
      final reopened = await DriveStore.open(preferences: prefs);
      addTearDown(reopened.dispose);
      final progress = await reopened.readDriveProgress();
      expect(reopened.settings.value.soundEnabled, isFalse);
      expect(progress.money, 475);
      expect(progress.owned, {DriveVehicle.bicycle});
      expect(progress.mounted, isTrue);
      expect(progress.vehicle?.position, at);
      expect(progress.battery, 68);
      expect(progress.checkpoint, DriveDistrict.balad);
      expect(progress.mission, DriveMission.carrying);
      expect(progress.breakerOn, isTrue);

      final invalid = DriveProgress.decode({
        'version': 2,
        'wallet': -7,
        'owned': ['unknown'],
        'vehicle': {
          'kind': 'tukTuk',
          'at': [20, 2],
          'yaw': 0,
        },
        'mounted': true,
        'battery': -1,
        'at': [20, 'invalid'],
      });
      expect(invalid.money, 0);
      expect(invalid.owned, isEmpty);
      expect(invalid.vehicle, isNull);
      expect(invalid.mounted, isFalse);
      expect(invalid.battery, 0);
    },
  );

  test('footpath crosses the plank and vehicles need the lit gate opened', () {
    final walker = DrivingGame(
      progress: const DriveProgress(
        position: Offset(206, -19.2),
        mission: DriveMission.carrying,
        route: DriveRoute.alley,
        battery: 0,
      ),
    );
    addTearDown(walker.disposeSession);
    walker.press(DriveInput.up, 'walk');
    advance(walker, 20);
    expect(walker.position.dx, greaterThan(265));
    expect(walker.battery, 0);

    const at = Offset(226, 22);
    for (final open in [false, true]) {
      final driver = DrivingGame(
        progress: DriveProgress(
          position: at,
          vehicle: const DriveParked(
            DriveVehicle.tukTuk,
            at,
            1.5707963267948966,
          ),
          mounted: true,
          owned: const {DriveVehicle.tukTuk},
          route: DriveRoute.lit,
          breakerOn: open,
        ),
      );
      addTearDown(driver.disposeSession);
      driver.press(DriveInput.up, 'drive');
      advance(driver, 2);
      expect(driver.position.dx, open ? greaterThan(231) : lessThan(229));
    }
  });

  testWidgets('the start menu lists both city driving modes', (tester) async {
    final save = await DriveStore.open(preferences: _Preferences());
    await tester.pumpWidget(LastDeliveryApp(save: save));
    await tester.pump();

    final entries = tester.widgetList<NightButton>(find.byType(NightButton));
    expect(entries.map((entry) => entry.text), [
      'ابدأ الرحلة',
      'قيادة حرة',
      'الإعدادات',
      'عن اللعبة',
    ]);
    expect(
      find.image(const AssetImage('assets/branding/last_journey.png')),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('mapped city loads in stages before enabling the driving HUD', (
    tester,
  ) async {
    final save = await DriveStore.open(preferences: _Preferences());
    await tester.pumpWidget(LastDeliveryApp(save: save));
    mockAudioPlatform();
    await tester.tap(find.text('ابدأ الرحلة'));
    await tester.pump();
    final stages = <WorldLoadingStage>{};
    await pumpWorldReady(tester, stages: stages);
    expect(stages, containsAll(WorldLoadingStage.values));
    final viewport = tester.widget<DriveViewport>(find.byType(DriveViewport));
    expect(viewport.simulate, isTrue);
    expect(viewport.game.city!.deliveryOffice, isNotNull);
    expect(viewport.game.cityDelivery?.route, DeliveryRoute.shopToHouse);
    expect(find.textContaining('استلام ·'), findsOneWidget);
    expect(find.byType(DrivingHud), findsOneWidget);

    final journey = viewport.game;
    final city = journey.city!;
    final offer = journey.cityDelivery!;
    journey.tap(DriveInput.pause);
    await tester.pump();
    await tester.tap(find.text('القائمة الرئيسية'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('قيادة حرة'));
    await tester.pump();
    await pumpWorldReady(tester);
    final free = tester.widget<DriveViewport>(find.byType(DriveViewport)).game;
    expect(free.freeDrive, isTrue);
    expect(free.city!.data.bounds, city.data.bounds);
    expect(free.city!.spans.length, city.spans.length);
    expect(free.city!.deliveryOffice!.vehicle, city.deliveryOffice!.vehicle);
    expect(free.cityDestination, isNull);
    expect(free.view.value.goal, isNull);
    expect(free.view.value.action, anyOf(isNull, DrivePlace.garage));
    expect(free.cargo, 0);
    expect(free.owns(DriveVehicle.bicycle), isTrue);

    free.tap(DriveInput.map);
    await tester.pump();
    expect(find.text('خريطة التل الكبير'), findsOneWidget);
    expect(find.textContaining('التسليم عند'), findsNothing);
    await tester.tap(find.text('موقعي'));
    await tester.tapAt(const Offset(555, 325));
    expect(free.waypoint.value, isNotNull);
    await tester.tap(find.byTooltip('إغلاق الخريطة'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey(DriveControl.shop)));
    await tester.pump();
    expect(find.text('الملابس'), findsOneWidget);
    await tester.tap(find.text('المركبات'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('عجلة'), findsOneWidget);
    free.save();
    final shared = await save.readDriveProgress(
      city: true,
      bounds: city.data.bounds,
    );
    expect(shared.mission, DriveMission.pickup);
    expect(shared.cityDelivery!.encode(), offer.encode());
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Arabic About opens from the menu and settings with resource notices',
    (tester) async {
      final save = await DriveStore.open(preferences: _Preferences());
      await tester.pumpWidget(LastDeliveryApp(save: save));
      final aboutButton = find.widgetWithText(NightButton, 'عن اللعبة');
      await tester.ensureVisible(aboutButton);
      await tester.tap(aboutButton);
      await tester.pumpAndSettle();

      expect(find.byType(AboutScreen), findsOneWidget);
      expect(find.text('0.1.0'), findsOneWidget);
      expect(find.text('أحمد سامي (Ahmed Samy)'), findsOneWidget);
      final licences = find.widgetWithText(TextButton, 'تراخيص الموارد');
      await tester.scrollUntilVisible(licences, 260);
      await tester.tap(licences);
      await tester.pump();
      final noticeText = find.byType(SelectableText);
      for (var i = 0; i < 50 && noticeText.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }
      expect(noticeText, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      final notice = tester.widget<SelectableText>(noticeText);
      expect(notice.data, contains('OpenStreetMap contributors'));
      expect(notice.data, contains('CC BY 4.0'));

      await tester.tap(find.byTooltip('رجوع').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('رجوع').hitTestable());
      await tester.pumpAndSettle();
      final settings = find.widgetWithText(NightButton, 'الإعدادات');
      await tester.ensureVisible(settings);
      await tester.tap(settings);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'عن اللعبة'));
      await tester.pumpAndSettle();
      expect(find.byType(AboutScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('settings open from both menus and view focus clears the keys', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(960, 430);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final save = await DriveStore.open(preferences: _Preferences());
    const lane = Offset(-294.75, -1508.05);
    const yaw = -1.9784202489;
    save.saveDriveProgress(
      const DriveProgress(
        position: lane,
        yaw: yaw,
        vehicle: DriveParked(DriveVehicle.motorcycle, lane, yaw),
        owned: {DriveVehicle.motorcycle},
        mounted: true,
      ),
      city: true,
    );
    await tester.pumpWidget(LastDeliveryApp(save: save));
    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();
    expect(find.text('نوع توجيه المركبات'), findsOneWidget);
    await tester.tap(find.text('رجوع'));
    await tester.pumpAndSettle();

    rootBundle.evict(CityMapLoader.asset);
    mockAudioPlatform();
    final freeDrive = find.widgetWithText(NightButton, 'قيادة حرة');
    await tester.ensureVisible(freeDrive);
    await tester.tap(freeDrive);
    await tester.pump();
    await pumpWorldReady(tester);
    await tester.pump(const Duration(milliseconds: 400));
    final game = tester.widget<DriveViewport>(find.byType(DriveViewport)).game;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
    advance(game, .2);
    expect(game.speed, greaterThan(0));

    tester.binding.handleViewFocusChanged(
      ViewFocusEvent(
        viewId: tester.view.viewId,
        state: ViewFocusState.unfocused,
        direction: ViewFocusDirection.undefined,
      ),
    );
    expect(game.panel, DrivePanel.paused);
    await tester.pump();
    await tester.tap(find.text('الإعدادات').hitTestable());
    await tester.pump();
    expect(find.text('نوع توجيه المركبات'), findsOneWidget);
    await tester.tap(find.text('رجوع'));
    await tester.pump();
    await tester.tap(find.text('استئناف'));
    final stoppedAt = game.position;
    advance(game, .2);
    expect(game.panel, DrivePanel.playing);
    expect(game.position, stoppedAt);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
    game.tap(DriveInput.map);
    await tester.pump();
    expect(find.text('خريطة التل الكبير'), findsOneWidget);
    expect(find.textContaining('الاستلام من'), findsNothing);
    expect(find.textContaining('OpenStreetMap contributors'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final kind in DriveVehicle.values) {
    testWidgets('textured streets and ${kind.name} render in both cameras', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(920, 430);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const at = Offset(114, 4.3);
      final game = DrivingGame(
        progress: DriveProgress(
          position: at,
          vehicle: DriveParked(
            kind,
            at,
            math.pi / 2,
            headlights: kind.motorized,
          ),
          owned: {kind},
          mounted: true,
        ),
        settings: ControlLayoutConfig.defaults().copyWith(
          graphicsQuality: switch (kind) {
            DriveVehicle.bicycle => GraphicsQuality.low,
            DriveVehicle.motorcycle => GraphicsQuality.medium,
            DriveVehicle.tukTuk => GraphicsQuality.high,
            DriveVehicle.car => GraphicsQuality.high,
          },
        ),
      );
      addTearDown(game.disposeSession);
      await tester.pumpWidget(DriveViewport(game: game, showModels: false));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 34));
      expect(game.isDriving, isTrue);
      expect(game.elapsed, greaterThan(0));
      expect(tester.takeException(), isNull);
      game.press(DriveInput.up, 'accelerate');
      advance(game, .30);
      await tester.pump(const Duration(milliseconds: 17));
      expect(game.speed, greaterThan(0));
      expect(tester.takeException(), isNull);
      game.tap(DriveInput.camera);
      await tester.pump(const Duration(milliseconds: 17));
      expect(game.cameraMode, DriveCamera.firstPerson);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('the story viewport draws in both cameras without Thermion', (
    tester,
  ) async {
    final game = DrivingGame();
    addTearDown(game.disposeSession);
    await tester.pumpWidget(DriveViewport(game: game, showModels: false));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 34));
    expect(game.elapsed, greaterThan(0));
    expect(tester.takeException(), isNull);
    game.tap(DriveInput.camera);
    await tester.pump(const Duration(milliseconds: 17));
    expect(game.cameraMode, DriveCamera.firstPerson);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
