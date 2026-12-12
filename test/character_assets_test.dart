import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:last_delivery/game/drive_game.dart';
import 'package:last_delivery/game/drive_world.dart';
import 'package:last_delivery/world/city_builder.dart';
import 'package:last_delivery/world/city_map_loader.dart';

Future<Map<String, dynamic>> glb(String file) async {
  final raw = await rootBundle.load('assets/models/$file');
  expect(raw.getUint32(0, Endian.little), 0x46546c67);
  final count = raw.getUint32(12, Endian.little);
  expect(raw.getUint32(16, Endian.little), 0x4e4f534a);
  final json = raw.buffer.asUint8List(raw.offsetInBytes + 20, count);
  return jsonDecode(utf8.decode(json)) as Map<String, dynamic>;
}

Future<Uint8List> frame(DrivingGame game, {DriveVehicle? preview}) async {
  const width = 480, height = 270;
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder);
  const size = Size(width * 1.0, height * 1.0);
  if (preview == null) {
    game.paintScene(canvas, size);
  } else {
    game.paintVehiclePreview(canvas, size, preview);
  }
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(width, height);
    try {
      final bytes = (await image.toByteData())!;
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

int changedPixels(Uint8List a, Uint8List b) {
  var count = 0;
  for (var i = 0; i < a.length; i += 4) {
    if (a[i] != b[i] || a[i + 1] != b[i + 1] || a[i + 2] != b[i + 2]) count++;
  }
  return count;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'headlights and brakes belong to opposite ends of each motor vehicle',
    () async {
      // The runtime rotates the car, bus and tuk-tuk by half a turn. The
      // motorcycle already faces forward along the source file's negative Z.
      for (final (file, forward) in [
        ('Bus.glb', 1),
        ('Car.glb', 1),
        ('Motorcycle.glb', -1),
        ('tuktuk.glb', 1),
      ]) {
        final model = await glb(file);
        final nodes = model['nodes'] as List;
        List<double> lampDepth(String name) {
          final node = nodes.singleWhere((n) => n['name'] == name);
          final mesh = model['meshes'][node['mesh']];
          final primitive = (mesh['primitives'] as List).single;
          final material = model['materials'][primitive['material']];
          expect((material['emissiveFactor'] as List).first, greaterThan(0));
          final positions =
              model['accessors'][primitive['attributes']['POSITION']];
          expect(positions['count'], greaterThanOrEqualTo(3));
          return [
            for (final bound in ['min', 'max'])
              (positions[bound][2] as num).toDouble() * forward,
          ]..sort();
        }

        expect(
          lampDepth('HeadlampGlow').first,
          greaterThan(lampDepth('BrakeGlow').last),
          reason: file,
        );
      }
    },
  );

  test('the GLB fleet and road palette load in both worlds', () async {
    final roads = await glb('modular_roads.glb');
    expect(
      (roads['meshes'] as List).map((mesh) => mesh['name']),
      contains('Road1_Road1Surface_0'),
    );
    expect(roads['images'], isNotEmpty);
    final streetLight = await glb('Street Light.glb');
    expect(streetLight['meshes'], isNotEmpty);
    final city = CityBuilder(await CityMapLoader.load());
    for (final map in [null, city]) {
      final game = DrivingGame(city: map);
      addTearDown(game.disposeSession);
      final starting = frame(game);
      final previews = [
        for (final kind in DriveVehicle.values) frame(game, preview: kind),
      ];
      await game.prepareWorldModels();
      expect(
        changedPixels(await starting, await frame(game)),
        greaterThan(500),
      );
      for (final (index, kind) in DriveVehicle.values.indexed) {
        final ready = await frame(game, preview: kind);
        expect(
          changedPixels(await previews[index], ready),
          greaterThan(500),
          reason: 'The showroom should draw the bundled ${kind.name}.',
        );
      }
    }
  });

  test(
    'packed people supply the clips used by walking, traffic and seating',
    () async {
      final man = await glb('Man.glb');
      final woman = await glb('Animated Woman.glb');
      final box = await glb('Delivery Box.glb');

      Iterable<Object?> clips(Map<String, dynamic> model) =>
          (model['animations'] as List).map((clip) => clip['name']);

      final skin = (man['skins'] as List).first as Map<String, dynamic>;
      final nodes = man['nodes'] as List;
      expect(
        (skin['joints'] as List).map((index) => nodes[index]['name']),
        containsAll([
          'Torso',
          'UpperArm.L',
          'LowerArm.L',
          'Palm.L',
          'UpperArm.R',
          'LowerArm.R',
          'Palm.R',
        ]),
      );
      expect(
        clips(man),
        containsAll([
          'HumanArmature|Man_Idle',
          'HumanArmature|Man_Walk',
          'HumanArmature|Man_Run',
          'HumanArmature|Man_Sitting',
        ]),
      );
      expect(woman['skins'], isNotEmpty);
      expect(
        clips(woman),
        containsAll(['Armature|Idle', 'Armature|Walking', 'Armature|SitIdle']),
      );
      for (final (file, original) in [
        ('Senior Man.glb', man),
        ('Senior Woman.glb', woman),
      ]) {
        final senior = await glb(file);
        expect(senior['skins'], isNotEmpty, reason: file);
        expect(clips(senior), orderedEquals(clips(original)), reason: file);
      }
      expect(box['meshes'], isNotEmpty);
    },
  );

  test(
    'the mounted courier grips both handlebars in the first-person cockpit',
    () async {
      for (final kind in DriveVehicle.values) {
        const at = Offset(114, 4.3);
        final game = DrivingGame(
          progress: DriveProgress(
            position: at,
            vehicle: DriveParked(kind, at, 1.57),
            mounted: true,
            owned: {kind},
          ),
        );
        addTearDown(game.disposeSession);
        await game.prepareTerrain();
        game.tap(DriveInput.camera);
        final bare = await frame(game);
        await game.prepareCharacterModels();
        final held = await frame(game);
        // The existing cockpit paints the grips at these logical-pixel centres
        // in the 480 × 270 test viewport. Inspect each grip independently.
        final halfWidth =
            kind == DriveVehicle.tukTuk || kind == DriveVehicle.car ? 51 : 66;
        for (final side in [-1, 1]) {
          final centerX = 240 + side * halfWidth;
          var changed = 0;
          for (var y = 233; y <= 247; y++) {
            for (var x = centerX - 8; x <= centerX + 8; x++) {
              final i = (480 * y + x) * 4;
              if (held[i] != bare[i] ||
                  held[i + 1] != bare[i + 1] ||
                  held[i + 2] != bare[i + 2]) {
                changed++;
              }
            }
          }
          expect(changed, greaterThan(30), reason: '${kind.name} grip $side');
        }
      }
    },
  );

  test('picking up a box poses the packaged player on city streets', () async {
    final city = CityBuilder(await CityMapLoader.load());
    final plan = CityDeliveryPlan.generate(
      city,
      DeliveryTier.onFoot,
      city.start.point,
      0,
    )!;
    final site = city.deliverySite(plan.pickupId)!;
    final game = DrivingGame(
      city: city,
      progress: DriveProgress(
        position: site.stop.point,
        yaw: site.building.yaw + math.pi,
        cityDelivery: plan,
      ),
    );
    addTearDown(game.disposeSession);
    await game.prepareCharacterModels();
    final idle = await frame(game);

    game.tap(DriveInput.interact);
    expect(game.cargo, 1);
    final carrying = await frame(game);
    expect(changedPixels(idle, carrying), greaterThan(80));

    game.closeDialogue();
    final start = game.position;
    game.press(DriveInput.up, 'walk from the storefront toward the road');
    for (var i = 0; i < 24; i++) {
      game.update(.05);
    }
    expect(game.cargo, 1);
    expect((game.position - start).distance, greaterThan(.5));
    expect(changedPixels(carrying, await frame(game)), greaterThan(80));
  });

  test('mounted delivery gear appears on the bicycle and motorcycle', () async {
    const at = Offset(114, 4.3);
    for (final kind in [DriveVehicle.bicycle, DriveVehicle.motorcycle]) {
      Future<Uint8List> mounted(DriveMission mission) async {
        final game = DrivingGame(
          progress: DriveProgress(
            position: at,
            owned: {kind},
            vehicle: DriveParked(kind, at, 1.57),
            mounted: true,
            mission: mission,
          ),
        );
        try {
          await game.prepareTerrain();
          await Future.wait([
            game.prepareCharacterModels(),
            game.prepareWorldModels(),
          ]);
          return await frame(game);
        } finally {
          game.disposeSession();
        }
      }

      expect(
        changedPixels(
          await mounted(DriveMission.pickup),
          await mounted(DriveMission.carrying),
        ),
        greaterThan(25),
        reason: kind.name,
      );
    }
  });

  test(
    'the actual GLB people become visible and animate in the Flutter scene',
    () async {
      final game = DrivingGame();
      addTearDown(game.disposeSession);
      final loading = await frame(game);
      await game.prepareCharacterModels();
      final ready = await frame(game);
      expect(changedPixels(loading, ready), greaterThan(100));

      for (var i = 0; i < 12; i++) {
        game.update(.05);
      }
      final animated = await frame(game);
      expect(changedPixels(ready, animated), greaterThan(15));
    },
  );
}
