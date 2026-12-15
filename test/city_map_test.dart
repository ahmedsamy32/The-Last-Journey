import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:last_delivery/game/drive_game.dart';
import 'package:last_delivery/game/drive_world.dart';
import 'package:last_delivery/world/city_builder.dart';
import 'package:last_delivery/world/city_map_loader.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CityBuilder city;

  setUpAll(() async {
    city = CityBuilder(await CityMapLoader.load());
  });

  test(
    'render tiles contain baked triangles and obey spatial cell rejection',
    () {
      final tiles = city.nearbyRenderTiles(city.start.point, 105);
      expect(tiles, isNotEmpty);
      for (final tile in tiles) {
        expect(tile.area.width, lessThanOrEqualTo(CityBuilder.renderTileSize));
        expect(tile.area.height, lessThanOrEqualTo(CityBuilder.renderTileSize));
        expect(tile.ground.length % 9, 0);
        expect(tile.ground.every((value) => value.isFinite), isTrue);
        expect(city.renderChunk(tile), contains(tile));
        expect(city.renderChunk(tile).length, lessThanOrEqualTo(9));
      }
      final inspected = <Rect>[];
      expect(
        city.nearbyRenderTiles(
          city.start.point,
          105,
          visibleCell: (cell) {
            inspected.add(cell);
            return false;
          },
        ),
        isEmpty,
      );
      expect(inspected, isNotEmpty);
      expect(
        inspected.every((cell) => cell.width == 72 && cell.height == 72),
        isTrue,
      );
    },
  );

  test(
    'a deck does not join ground roads or grant street-level interactions',
    () {
      final town = CityBuilder(
        const CityMapData(
          name: 'التل الكبير',
          bounds: Rect.fromLTRB(-130, -130, 130, 130),
          neighborhoods: [],
          buildings: [],
          landmarks: [
            (
              name: 'المحطة',
              type: 'station',
              religion: '',
              point: Offset.zero,
              approximate: false,
            ),
          ],
          lines: [
            CityLine(
              layer: CityLayer.road,
              name: 'الرئيسي',
              type: 'primary',
              width: 12,
              points: [Offset(-100, 0), Offset.zero, Offset(100, 0)],
            ),
            CityLine(
              layer: CityLayer.road,
              name: 'فرعي',
              width: 7,
              points: [Offset.zero, Offset(35, 40)],
            ),
            CityLine(
              layer: CityLayer.road,
              bridge: true,
              width: 8,
              points: [Offset(0, -80), Offset.zero, Offset(0, 80)],
            ),
            CityLine(
              layer: CityLayer.rail,
              width: 3,
              points: [Offset(-50, 24), Offset(50, 24)],
            ),
          ],
        ),
      );
      expect(
        town.navigation.route(Offset.zero, const Offset(60, 0), currentY: 2.4),
        isEmpty,
        reason: 'An isolated bridge cannot turn onto the road beneath it',
      );
      expect(
        town.navigation.route(Offset.zero, const Offset(60, 0)).last,
        const Offset(60, 0),
      );
      expect(town.junctionAt(Offset.zero)?.intersection, isTrue);
      expect(town.junctionAt(Offset.zero, currentY: 2.4), isNull);
      expect(town.cameraBlocked(Offset.zero, 2.4), isTrue);
      expect(town.cameraBlocked(Offset.zero, 1.6), isFalse);
      expect(town.blocked(const Offset(0, 24), .32, currentY: 0), isTrue);
      expect(town.blocked(const Offset(0, 24), .32, currentY: 2.4), isFalse);
      final station = town.stops.indexWhere((s) => s.name == 'المحطة');
      expect(station, isNonNegative);
      for (final level in [2.4, 0.0]) {
        final game = DrivingGame(
          city: town,
          progress: DriveProgress(
            position: Offset.zero,
            surfaceY: level,
            mission: DriveMission.carrying,
            cityJob: (station - 1) % town.stops.length,
          ),
        );
        addTearDown(game.disposeSession);
        expect(game.cityDestination!.roadPoint, Offset.zero);
        game.tap(DriveInput.interact);
        expect(game.money > 0, level == 0);
        expect(game.mission == DriveMission.carrying, level > 0);
      }
    },
  );

  test(
    'vehicles can reach the raised sidewalk and stay out of unpaved ground',
    () {
      final town = CityBuilder(
        const CityMapData(
          name: 'اختبار',
          bounds: Rect.fromLTRB(-200, -100, 200, 100),
          neighborhoods: [],
          landmarks: [],
          buildings: [],
          lines: [
            CityLine(
              layer: CityLayer.road,
              width: 10,
              points: [
                Offset(-100, 0),
                Offset(25, 0),
                Offset(32, 2),
                Offset(100, 25),
              ],
            ),
          ],
        ),
      );
      final map = DriveMap(city: town);
      const curb = Offset(-54, 5.8);
      expect(map.drivable(curb, .46, currentY: 0), isTrue);
      expect(map.drivable(const Offset(-54, 7.8), .46, currentY: 0), isFalse);
      expect(map.drivable(curb, .46, currentY: 2.4), isFalse);
      final game = DrivingGame(
        city: town,
        progress: const DriveProgress(
          owned: {DriveVehicle.bicycle},
          vehicle: DriveParked(DriveVehicle.bicycle, curb, 0),
          mounted: true,
          position: curb,
        ),
      );
      addTearDown(game.disposeSession);
      expect(game.isDriving, isTrue);
      expect(game.groundY, closeTo(citySidewalkHeight, .001));
    },
  );

  test('overpass levels persist across walking, driving and reload', () {
    const at = Offset.zero;
    final town = CityBuilder(
      const CityMapData(
        name: 'اختبار',
        bounds: Rect.fromLTRB(-120, -120, 120, 120),
        neighborhoods: [],
        landmarks: [
          (
            name: '',
            type: 'traffic_signals',
            religion: '',
            point: Offset(45, 0),
            approximate: false,
          ),
        ],
        buildings: [],
        lines: [
          CityLine(
            layer: CityLayer.road,
            type: 'primary',
            name: 'أرضي',
            width: 14,
            points: [Offset(-100, 0), Offset(100, 0)],
          ),
          CityLine(
            layer: CityLayer.road,
            bridge: true,
            name: 'كوبري',
            width: 9,
            points: [Offset(0, -55), Offset(0, 55)],
          ),
          CityLine(
            layer: CityLayer.road,
            name: 'حارة',
            width: 4,
            points: [Offset(10, 10), Offset(60, 10)],
          ),
        ],
      ),
    );
    expect(town.streetName(const Offset(28, 6.7)), 'أرضي');
    expect(
      town.redSignalDistance(const Offset(35, 0), const Offset(1, 0), 13),
      10,
    );
    expect(
      town.redSignalDistance(const Offset(35, 0), const Offset(1, 0), 0),
      double.infinity,
    );
    for (final level in [0.0, 2.4]) {
      expect(town.roadAt(at, currentY: level)!.line.bridge, level > 0);
      expect(
        town.elevation(at, driving: true, currentY: level),
        closeTo(level, .001),
      );
      final walker = DrivingGame(
        city: town,
        progress: DriveProgress(
          position: at,
          surfaceY: level,
          yaw: level == 0 ? math.pi / 2 : 0,
        ),
      );
      addTearDown(walker.disposeSession);
      walker.press(DriveInput.up, 'walk across');
      for (var i = 0; i < 12; i++) {
        walker.update(.05);
      }
      expect(walker.position.distance, greaterThan(.5));
      expect(walker.groundY, closeTo(level, .001));
      final bike = DriveParked(
        DriveVehicle.bicycle,
        at,
        level == 0 ? math.pi / 2 : 0,
        surfaceY: level,
      );
      final game = DrivingGame(
        city: town,
        progress: DriveProgress(
          position: at,
          mounted: true,
          owned: const {DriveVehicle.bicycle},
          vehicle: bike,
        ),
      );
      addTearDown(game.disposeSession);
      game.press(DriveInput.up, 'go');
      for (var i = 0; i < 18; i++) {
        game.update(.05);
      }
      expect(game.position.distance, greaterThan(.3));
      expect(game.groundY, closeTo(level, .001));
      final resumed = DrivingGame(city: town, progress: game.progress);
      addTearDown(resumed.disposeSession);
      expect(resumed.groundY, closeTo(level, .001));
      expect(resumed.vehicle!.surfaceY, closeTo(level, .001));
    }
  });

  test(
    'reversed short ways form a populated avenue with no interior U-turn',
    () {
      CityLine section(int x, bool reversed) {
        final points = [Offset(x.toDouble(), 0), Offset(x + 6.0, 0)];
        return CityLine(
          layer: CityLayer.road,
          name: 'الشارع',
          width: 8,
          points: reversed ? points.reversed.toList() : points,
        );
      }

      final town = CityBuilder(
        CityMapData(
          name: 'اختبار',
          bounds: const Rect.fromLTRB(-150, -100, 150, 100),
          neighborhoods: const [],
          landmarks: const [],
          buildings: const [],
          lines: [for (var i = 0; i < 30; i++) section(-90 + i * 6, i.isOdd)],
        ),
      );
      final route = town.trafficPaths().single;
      expect(route.map((p) => p.dx).reduce(math.min), closeTo(-90, .01));
      expect(route.map((p) => p.dx).reduce(math.max), closeTo(90, .01));
      for (var i = 1; i < route.length; i++) {
        if (route[i].dy.sign != route[i - 1].dy.sign) {
          expect(route[i].dx.abs(), closeTo(90, .01));
        }
      }
      expect(
        town.nearbyProps(Offset.zero, 110).where((p) => p.solid).length,
        greaterThan(5),
      );
      final row =
          town
              .nearbyProps(Offset.zero, 110)
              .where(
                (p) =>
                    [
                      CityProp.home,
                      CityProp.corner,
                      CityProp.block,
                    ].contains(p.kind) &&
                    p.point.dy > 0,
              )
              .toList()
            ..sort((a, b) => a.point.dx.compareTo(b.point.dx));
      expect(row.length, greaterThan(14));
      for (final house in row) {
        expect(
          house.point.dy - house.depth / 2,
          closeTo(4 + citySidewalkWidth + .35, .001),
        );
      }
      expect(
        row[2].point.dx - row[1].point.dx - row[1].width,
        closeTo(.5, .001),
      );
      final shelters = town
          .nearbyProps(Offset.zero, 110)
          .where((p) => p.kind == CityProp.shelter);
      expect(shelters, isEmpty);
      final benches = town
          .nearbyProps(Offset.zero, 110)
          .where((p) => p.kind == CityProp.bench);
      expect(benches, isNotEmpty);
      for (final bench in benches) {
        final waiting = bench.shelterWaitingPoint;
        expect(math.cos(bench.yaw) * bench.point.dy, lessThan(0));
        expect(bench.contains(waiting, -.20), isTrue);
        expect(town.roadAt(waiting), isNull);
        expect(town.blocked(waiting, .28), isFalse);
        expect(town.elevation(waiting), citySidewalkHeight);
      }
      for (final lamp
          in town
              .nearbyProps(Offset.zero, 110)
              .where((p) => p.kind == CityProp.streetLight)) {
        expect(-math.cos(lamp.yaw) * lamp.point.dy, lessThan(0));
      }
      const exit = CityExit(Offset(100, 0), Offset(95, 0), Offset(1, 0), 8);
      expect(exit.blocks(const Offset(110, 0), .5), isTrue);
      expect(exit.blocks(const Offset(110, 6), .5), isFalse);
      expect(exit.blocks(const Offset(93, 0), .5), isFalse);
    },
  );

  test(
    'footprint filtering includes polygons crossing or surrounding town',
    () {
      final parsed = CityMapLoader.parse(
        jsonEncode({
          'bounds_meters': {'width': 100, 'depth': 100},
          'roads': [
            {
              'points': [
                [-40, 0],
                [40, 0],
              ],
            },
          ],
          'buildings': [
            {
              'levels': 1,
              'points': [
                [-70, -2],
                [70, -2],
                [70, 2],
                [-70, 2],
              ],
            },
            {
              'levels': 2,
              'points': [
                [-70, -70],
                [70, -70],
                [70, 70],
                [-70, 70],
              ],
            },
            {
              'levels': 3,
              'points': [
                [60, 70],
                [70, 60],
                [70, 70],
              ],
            },
          ],
        }),
      );
      expect(parsed.buildings.map((p) => p.levels), [1, 2]);
    },
  );

  test('city asset supplies the station, canal, railway and bridge decks', () {
    final data = city.data;
    expect(data.name, 'التل الكبير');
    final station = data.landmarks.singleWhere((p) => p.type == 'station');
    expect((station.point - city.start.point).distance, lessThan(150));
    expect(data.lines.any((p) => p.layer == CityLayer.water), isTrue);
    expect(data.lines.any((p) => p.layer == CityLayer.rail), isTrue);
    expect(
      city.spans.any(
        (span) => span.line.bridge && (span.yA > 0 || span.yB > 0),
      ),
      isTrue,
    );
    expect(city.roadAt(city.deliveryOffice!.vehicle.point), isNotNull);
    expect(city.blocked(city.start.point, .32), isFalse);
    expect(city.stops.length, greaterThanOrEqualTo(2));
    expect(city.stops.any((stop) => stop.name == station.name), isTrue);
  });

  test(
    'tuk-tuk payment is charged once and survives reloading with a route',
    () {
      final game = DrivingGame(
        city: city,
        progress: DriveProgress(position: city.start.point, money: 1600),
      );
      addTearDown(game.disposeSession);
      game.tap(DriveInput.interact);
      expect(game.selectVehicle(DriveVehicle.tukTuk), isTrue);
      expect(game.money, 200);
      expect(game.selectVehicle(DriveVehicle.tukTuk), isTrue);
      expect(game.money, 200);
      final saved = game.progress.encode();
      final restored = DrivingGame(
        city: city,
        progress: DriveProgress.decode(saved, bounds: city.data.bounds),
      );
      addTearDown(restored.disposeSession);
      expect(restored.cityDelivery?.tier, DeliveryTier.tuktuk);
      expect(restored.cityDelivery?.pickupId, game.cityDelivery?.pickupId);
      expect(restored.owns(DriveVehicle.tukTuk), isTrue);
      expect(restored.deliveryRoadPath, isNotEmpty);
      expect(restored.money, 200);
    },
  );

  test('all mapped shops have a road route from the delivery office', () {
    final office = city.deliveryOffice!.vehicle.point;
    final unreachable = <String>[];
    for (final shop in city.data.shops) {
      final target = city.deliverySite(shop.id)!.stop.roadPoint;
      final path = city.navigation.route(office, target);
      if (path.isEmpty) {
        unreachable.add(shop.id);
        continue;
      }
      expect(path.last, target);
      expect((path.first - office).distance, lessThan(12));
      for (var i = 1; i < path.length; i++) {
        final midpoint = (path[i - 1] + path[i]) / 2;
        expect(city.roadAt(midpoint), isNotNull, reason: shop.id);
      }
    }
    expect(unreachable, isEmpty);
  });

  test('the supplied v4 map drives the city and delivery points', () {
    final data = city.data;
    expect(
      data.lines.where((line) => line.layer == CityLayer.road),
      hasLength(255),
    );
    expect(data.buildings, hasLength(1356));
    expect(data.shops, hasLength(69));
    expect(data.hubs, hasLength(4));
    expect(data.parks, hasLength(13));
    expect(data.roundabouts, hasLength(1));
    expect(data.zones, hasLength(3));
    for (final shop in data.shops) {
      final site = city.deliverySite(shop.id);
      expect(site?.kind, CityDeliverySiteKind.shop, reason: shop.id);
      expect(site?.stop.name, shop.name);
    }
    final placedHouses = city
        .nearbyProps(data.bounds.center, data.bounds.longestSide)
        .where((prop) => prop.kind.residential);
    expect(placedHouses.length, inInclusiveRange(1, data.buildings.length));
    final hamada = data.zones.firstWhere((zone) => zone.name == 'الحمادة');
    expect(hamada.point, const Offset(-281.6, -1194) * data.coordinateScale);
    for (final hub in data.hubs) {
      final anchor = city.deliverySite(hub.anchorShopId)!;
      final depot = city.deliverySite(hub.id);
      expect(depot, isNotNull, reason: hub.id);
      expect(anchor.kind, CityDeliverySiteKind.shop);
      expect(depot!.kind, CityDeliverySiteKind.depot);
      expect(depot.stop.name, hub.name);
      expect(depot.stop.point, anchor.stop.point);
    }
    final tiles = city.nearbyRenderTiles(
      data.bounds.center,
      data.bounds.longestSide,
    );
    expect(tiles.any((tile) => tile.green.isNotEmpty), isTrue);
    for (final tile in tiles) {
      expect(tile.green.length % 3, 0);
      expect(
        tile.green.every(
          (p) => tile.area.inflate(.0001).contains(Offset(p.x, p.y)),
        ),
        isTrue,
      );
    }
  });

  test(
    'new deliveries start at a clear roadside office with an aligned bicycle',
    () {
      final office = city.deliveryOffice!;
      final starter = DrivingGame(city: city);
      addTearDown(starter.disposeSession);
      expect(office.storefront.kind, CityProp.deliveryOffice);
      expect(office.storefront.name, deliveryOfficeName);
      expect(starter.view.value.location, deliveryStreetName);
      expect(city.streetName(office.pickup.point), deliveryStreetName);
      final crates = city
          .nearbyProps(office.pickup.point, 10)
          .where((p) => p.kind == CityProp.boxes)
          .reduce(
            (a, b) =>
                (a.point - office.pickup.point).distance <
                    (b.point - office.pickup.point).distance
                ? a
                : b,
          );
      for (final (p, radius) in [
        (office.pickup.point, .8),
        (office.player.point, .42),
        (crates.point, crates.radius),
      ]) {
        for (final road in city.nearbySpans(p, 30)) {
          for (final end in [road.a, road.b]) {
            final junction = city.junctionAt(end);
            if (junction != null && junction.intersection) {
              expect(
                (junction.point - p).distance,
                greaterThan(junction.radius + radius),
              );
            }
          }
        }
      }
      expect(starter.deliveryTier, DeliveryTier.onFoot);
      final offer = starter.cityDelivery!;
      expect(offer.route, DeliveryRoute.shopToHouse);
      expect(starter.cityDestination, city.deliverySite(offer.pickupId)!.stop);
      expect((starter.position - office.player.point).distance, lessThan(.01));
      expect(city.roadAt(starter.position), isNull);
      expect(city.blocked(starter.position, .32), isFalse);
      expect(
        (starter.vehicle!.position - office.vehicle.point).distance,
        lessThan(.01),
      );
      final lane = city.roadAt(office.vehicle.point)!;
      expect(lane.line.bridge, isFalse);
      expect(lane.line.name, deliveryStreetName);
      expect(starter.map.drivable(office.vehicle.point, .46), isTrue);
      expect(math.cos(lane.yaw - starter.vehicle!.yaw).abs(), closeTo(1, .001));
    },
  );

  test('new street frontage fills empty lots without blocking delivery entrances', () {
    final props = city.nearbyProps(
      city.data.bounds.center,
      city.data.bounds.longestSide,
    );
    final infill = props
        .where(
          (p) => p.kind == CityProp.apartment || p.kind == CityProp.terrace,
        )
        .toList();
    final nearOffice = infill
        .where((p) => (p.point - city.start.point).distance < 80)
        .length;
    final trees = props.where((p) => p.kind == CityProp.tree).length;
    // ignore: avoid_print
    print(
      'Street frontage: ${infill.length} buildings, $nearOffice near the office, $trees trees',
    );
    expect(nearOffice, greaterThanOrEqualTo(5));
    expect(trees, greaterThan(0));
    expect(infill.every((p) => p.solid), isTrue);
    for (final site in city.deliverySites) {
      final stop = site.stop;
      final nearby = city
          .nearbyProps(stop.point, 30)
          .where(
            (p) =>
                p.kind == CityProp.apartment ||
                p.kind == CityProp.terrace ||
                p.kind == CityProp.tree,
          );
      for (final prop in nearby) {
        for (var i = 0; i <= 16; i++) {
          expect(
            prop.contains(
              Offset.lerp(stop.roadPoint, stop.point, i / 16)!,
              .32,
            ),
            isFalse,
            reason: site.id,
          );
        }
      }
    }
  });

  test('city models clear the streets, bridges, canal and rail corridors', () {
    final props = city
        .nearbyProps(city.data.bounds.center, city.data.bounds.longestSide)
        .toList();
    expect(props.length, greaterThan(100));
    expect(props.any((prop) => prop.kind == CityProp.mosque), isTrue);
    for (final prop in props) {
      for (final span in city.nearbySpans(prop.point, prop.radius + 15)) {
        expect(
          span.distance(prop.point) + 1e-6,
          greaterThanOrEqualTo(prop.radius + span.line.width / 2),
          reason: '${prop.kind} at ${prop.point} overlaps ${span.line.layer}',
        );
      }
    }
  });

  test('town limits clip every layer and close the clipped street exits', () {
    const bounds = Rect.fromLTRB(-1087.2, -1353.6, 424.8, 158.4);
    expect(city.data.bounds, bounds);
    final inclusive = bounds.inflate(.001);
    for (final span in city.spans) {
      for (final endpoint in [span.a, span.b]) {
        expect(inclusive.contains(endpoint), isTrue);
        if (span.line.layer == CityLayer.road &&
            !span.line.bridge &&
            !bounds.deflate(.05).contains(endpoint)) {
          expect(
            city.exits.any((exit) => (exit.edge - endpoint).distance < 2),
            isTrue,
            reason: 'Missing checkpoint at $endpoint',
          );
        }
      }
    }
    for (final exit in city.exits) {
      expect(city.roadAt(exit.edge), isNotNull);
      expect(bounds.contains(exit.point), isTrue);
      expect(city.blocked(exit.point, .32), isTrue);
    }
    expect(
      city.trafficPaths().expand((path) => path).every(bounds.contains),
      isTrue,
    );
    expect(
      city.data.neighborhoods.any((place) => place.name == 'الحمادة'),
      isTrue,
    );
    expect(
      city.data.landmarks.any((place) => place.name == 'مسجد الحمادة القديم'),
      isTrue,
    );
  });

  test('urban sidewalks have curb height and streetlights beside the lane', () {
    final street = city.spans.firstWhere(
      (span) => city.sidewalks(span).any((walk) => walk.end - walk.start > 6),
    );
    final walk = city
        .sidewalks(street)
        .firstWhere((walk) => walk.end - walk.start > 6);
    final forward = street.delta / street.length;
    final across = Offset(-forward.dy, forward.dx);
    final roadPoint = street.a + forward * ((walk.start + walk.end) / 2);
    final pavement =
        roadPoint +
        across * ((street.line.width / 2 + citySidewalkWidth / 2) * walk.side);
    expect(city.roadAt(pavement), isNull);
    expect(city.elevation(pavement), citySidewalkHeight);
    expect(city.elevation(pavement, driving: true), citySidewalkHeight);
    expect(city.elevation(roadPoint), 0);
    expect(
      city.spans.any((span) => city.junctionAt(span.a)?.intersection == true),
      isTrue,
    );

    final lights = city
        .nearbyProps(city.data.bounds.center, city.data.bounds.longestSide)
        .where((prop) => prop.kind == CityProp.streetLight);
    expect(lights.length, greaterThan(50));
    expect(
      lights.every(
        (lamp) =>
            city.roadAt(lamp.point) == null &&
            city.elevation(lamp.point) == citySidewalkHeight,
      ),
      isTrue,
    );
  });

  test(
    'old city saves relocate the player and parked vehicle inside town',
    () async {
      final source = await rootBundle.loadString(CityMapLoader.asset);
      final earlierCity = CityBuilder(
        CityMapLoader.parse(
          source.replaceFirst(
            RegExp('"name":\\s*"$deliveryStreetName"'),
            '"name":""',
          ),
        ),
      );
      expect(city.stops, earlierCity.stops);
      const outside = Offset(900, -1100);
      const progress = DriveProgress(
        money: 275,
        owned: {DriveVehicle.motorcycle},
        vehicle: DriveParked(
          DriveVehicle.motorcycle,
          outside,
          1,
          headlights: true,
        ),
        mounted: true,
        position: outside,
        mission: DriveMission.carrying,
        cityJob: 10,
      );
      expect(city.data.sourceBounds.contains(outside), isTrue);
      final game = DrivingGame(city: city, progress: progress);
      addTearDown(game.disposeSession);
      expect(game.position, city.start.point);
      expect(game.vehicle!.kind, DriveVehicle.motorcycle);
      expect(game.vehicle!.headlights, isTrue);
      expect(city.data.bounds.contains(game.vehicle!.position), isTrue);
      expect(game.money, 275);
      expect(game.progress.cityJob, 10);
      expect(game.mission, DriveMission.carrying);
      expect(game.cityDestination, earlierCity.stopAt(progress.cityJob + 1));

      final playerLimit = game.map.constrain(outside, .32);
      final vehicleLimit = game.map.constrain(
        outside,
        game.vehicle!.kind.radius,
      );
      expect(city.data.bounds.deflate(.32).contains(playerLimit), isTrue);
      expect(
        city.data.bounds
            .deflate(game.vehicle!.kind.radius)
            .contains(vehicleLimit),
        isTrue,
      );
      expect(vehicleLimit.dx, lessThan(playerLimit.dx));
    },
  );

  test('free driving skips delivery interactions and keeps the showroom', () {
    final drop = city.stopAt(1);
    final free = DrivingGame(
      city: city,
      freeDrive: true,
      progress: DriveProgress(
        position: drop.roadPoint,
        mission: DriveMission.carrying,
        money: 180,
      ),
    );
    addTearDown(free.disposeSession);
    free.tap(DriveInput.interact);
    expect(free.panel, DrivePanel.playing);
    expect(free.cargo, 0);
    expect(free.cityDestination, isNull);
    expect(free.progress.mission, DriveMission.carrying);
    expect(free.progress.cityJob, 0);
    expect(free.money, 180);

    final shop = DrivingGame(
      city: city,
      freeDrive: true,
      progress: DriveProgress(position: city.garage.point, money: 250),
    );
    addTearDown(shop.disposeSession);
    expect(shop.view.value.action, DrivePlace.garage);
    shop.tap(DriveInput.interact);
    expect(shop.panel, DrivePanel.shop);
    expect(shop.selectVehicle(DriveVehicle.bicycle), isTrue);
  });

  test(
    'storefront pickup and house drop-off survive a save without paying twice',
    () {
      final plan = CityDeliveryPlan.generate(
        city,
        DeliveryTier.onFoot,
        city.start.point,
        0,
      )!;
      final pickup = city.deliverySite(plan.pickupId)!.stop;
      final drop = city.deliverySite(plan.dropOffId)!.stop;
      final first = DrivingGame(
        city: city,
        progress: DriveProgress(
          position: pickup.point,
          yaw: city.start.yaw,
          cityDelivery: plan,
        ),
      );
      addTearDown(first.disposeSession);
      final recorder = PictureRecorder();
      first.paintScene(Canvas(recorder), const Size(768, 432));
      recorder.endRecording().dispose();
      first.tap(DriveInput.interact);
      expect(first.mission, DriveMission.carrying);
      expect(first.cityDestination, drop);
      expect(first.cargo, 1);

      final restored = DriveProgress.decode({
        ...first.progress.encode(),
        'at': [drop.point.dx, drop.point.dy],
      }, bounds: city.data.bounds);
      expect(restored.position, drop.point);
      final second = DrivingGame(city: city, progress: restored);
      addTearDown(second.disposeSession);
      second.tap(DriveInput.interact);
      expect(second.panel, DrivePanel.results);
      expect(second.money, plan.reward);
      expect(second.progress.cityJob, 1);
      second.tap(DriveInput.interact);
      expect(second.money, plan.reward);
    },
  );

  test(
    'all delivery tiers offer a reachable route in their own distance band',
    () {
      final offers = <DeliveryRoute>{};
      for (final tier in DeliveryTier.values) {
        for (var job = 0; job < tier.config.routes.length + 1; job++) {
          final plan = CityDeliveryPlan.generate(
            city,
            tier,
            city.start.point,
            job,
          )!;
          final pickup = city.deliverySite(plan.pickupId)!;
          final drop = city.deliverySite(plan.dropOffId)!;
          final (min, max) = tier.config.distance;
          expect(
            (pickup.stop.point - drop.stop.point).distance,
            inInclusiveRange(min, max),
          );
          expect(
            plan.packages,
            inInclusiveRange(tier.config.minimumCargo, tier.config.capacity),
          );
          expect(pickup.kind, plan.route.origin);
          expect(drop.kind, plan.route.destination);
          expect(city.blocked(pickup.stop.point, .32, currentY: 0), isFalse);
          expect(city.blocked(drop.stop.point, .32, currentY: 0), isFalse);
          offers.add(plan.route);
        }
      }
      expect(offers, DeliveryRoute.values.toSet());
    },
  );

  test('shopping replaces a pending offer while a collected job keeps its tier and timer', () {
    final game = DrivingGame(
      city: city,
      progress: DriveProgress(position: city.start.point, money: 4000),
    );
    addTearDown(game.disposeSession);
    game.tap(DriveInput.interact);
    expect(game.panel, DrivePanel.shop);
    expect(game.selectVehicle(DriveVehicle.motorcycle), isTrue);
    final plan = game.cityDelivery!;
    expect(plan.tier, DeliveryTier.motorcycle);
    final savedWithMotorcycle = game.progress;
    game.selectOnFootDelivery();
    expect(game.cityDelivery!.tier, DeliveryTier.onFoot);
    expect(game.vehicle!.kind, DriveVehicle.motorcycle);
    final carrying = DrivingGame(
      city: city,
      progress: DriveProgress.decode({
        ...savedWithMotorcycle.encode(),
        'mission': DriveMission.carrying.name,
        'deliverySeconds': .05,
      }, bounds: city.data.bounds),
    );
    addTearDown(carrying.disposeSession);
    carrying.tap(DriveInput.interact);
    expect(carrying.panel, DrivePanel.shop);
    expect(carrying.selectVehicle(DriveVehicle.car), isTrue);
    expect(
      carrying.map.drivable(
        carrying.vehicle!.position,
        DriveVehicle.car.radius,
      ),
      isTrue,
    );
    expect(carrying.deliveryTier, DeliveryTier.car);
    expect(carrying.cityDelivery!.encode(), plan.encode());
    carrying.update(.1);
    expect(carrying.progress.deliverySeconds, .05);
    carrying.resume();
    carrying.update(.1);
    expect(carrying.mission, DriveMission.pickup);
    expect(carrying.cargo, 0);
    expect(carrying.cityDelivery!.tier, DeliveryTier.car);
    expect(
      carrying.money,
      4000 - DriveVehicle.motorcycle.price - DriveVehicle.car.price,
    );
  });

  test('an on-time express drop-off pays the remaining-time bonus', () {
    final plan = CityDeliveryPlan.generate(
      city,
      DeliveryTier.motorcycle,
      city.start.point,
      0,
    )!;
    final drop = city.deliverySite(plan.dropOffId)!.stop;
    final game = DrivingGame(
      city: city,
      progress: DriveProgress(
        position: drop.point,
        mission: DriveMission.carrying,
        cityDelivery: plan,
        deliverySeconds: plan.config.timeLimit!.inSeconds / 2,
      ),
    );
    addTearDown(game.disposeSession);
    game.tap(DriveInput.interact);
    expect(game.money, plan.reward + (plan.config.speedBonus / 2).round());
    expect(game.gold, 1);
    expect(game.panel, DrivePanel.results);
  });

  test(
    'shop purchases, stamina and equipment survive the profile round trip',
    () {
      final old = DriveProgress.decode({
        ...const DriveProgress(money: 1000).encode(),
        'version': 4,
      });
      final game = DrivingGame(progress: old);
      addTearDown(game.disposeSession);
      game.press(DriveInput.up, 'forward');
      game.press(DriveInput.jog, 'sprint');
      game.update(.1);
      expect(game.stamina, lessThan(1));
      game.openShop();
      expect(game.shopItem(ShopItem.deliveryJacket), isTrue);
      expect(game.shopItem(ShopItem.deliveryJacket), isTrue);
      expect(game.shopItem(ShopItem.sneakers), isTrue);
      expect(game.shopItem(ShopItem.drink), isTrue);
      expect(game.shopItem(ShopItem.traditional), isFalse);
      final saved = DriveProgress.decode(
        jsonDecode(jsonEncode(game.progress.encode())),
      );
      final resumed = DrivingGame(progress: saved);
      addTearDown(resumed.disposeSession);
      expect(resumed.inventory.outfit, ShopItem.deliveryJacket);
      expect(resumed.inventory.equippedGear, {ShopItem.sneakers});
      expect(
        resumed.money,
        1000 -
            ShopItem.deliveryJacket.price.amount -
            ShopItem.sneakers.price.amount -
            ShopItem.drink.price.amount,
      );
      expect(resumed.stamina, game.stamina);
      resumed.openShop();
      expect(resumed.useEnergyDrink(), isTrue);
      expect(resumed.stamina, 1);
      expect(resumed.useEnergyDrink(), isFalse);
    },
  );

  test('VIP, thermal cash and streak gold compose with vehicle purchases', () {
    final game = DrivingGame(
      city: city,
      progress: DriveProgress(
        position: city.start.point,
        inventory: const PlayerInventory(gold: 35, streak: 2),
      ),
    );
    addTearDown(game.disposeSession);
    game.openShop();
    expect(game.canSelectVipContract, isFalse);
    expect(game.shopItem(ShopItem.gps), isTrue);
    expect(game.shopItem(ShopItem.thermal), isTrue);
    expect(
      game.selectVehicle(DriveVehicle.car, currency: ShopCurrency.gold),
      isTrue,
    );
    expect(game.inventory.equippedVehicle, DriveVehicle.car);
    game.selectOnFootDelivery();
    final ordinary = game.cityDelivery!;
    game.selectVipContract();
    final vip = game.cityDelivery!;
    expect(vip.vip, isTrue);
    expect(
      vip.reward,
      (ordinary.reward * DeliveryEconomy.vipMultiplier).round(),
    );
    final dropoff = city.deliverySite(vip.dropOffId)!.stop.point;
    final progress = DriveProgress.decode({
      ...game.progress.encode(),
      'at': [dropoff.dx, dropoff.dy],
      'mission': DriveMission.carrying.name,
      'deliverySeconds': vip.config.timeLimit!.inSeconds / 2,
    }, bounds: city.data.bounds);
    final delivering = DrivingGame(city: city, progress: progress);
    addTearDown(delivering.disposeSession);
    delivering.tap(DriveInput.interact);
    expect(
      delivering.money,
      (vip.reward * DeliveryEconomy.thermalMultiplier).round(),
    );
    expect(delivering.view.value.goldReward, 2);
    expect(delivering.gold, game.gold + 2);
  });

  test('collected crates stay collected and waypoint clears on arrival', () {
    final game = DrivingGame(city: city, freeDrive: true);
    addTearDown(game.disposeSession);
    final crate = game.goldCrates.first;
    final collecting = DrivingGame(
      city: city,
      freeDrive: true,
      progress: DriveProgress(position: crate.point),
    );
    addTearDown(collecting.disposeSession);
    expect(collecting.view.value.action, DrivePlace.goldCrate);
    collecting.tap(DriveInput.interact);
    expect(collecting.gold, DeliveryEconomy.crateGold);
    final saved = DriveProgress.decode(
      collecting.progress.encode(),
      bounds: city.data.bounds,
    );
    final restored = DrivingGame(city: city, freeDrive: true, progress: saved);
    addTearDown(restored.disposeSession);
    expect(restored.view.value.action, isNot(DrivePlace.goldCrate));
    restored.setWaypoint(crate.point);
    expect(restored.progress.waypoint, crate.point);
    restored.update(.05);
    expect(restored.waypoint.value, isNull);
  });
}
