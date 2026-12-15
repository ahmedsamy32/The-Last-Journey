import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../game/drive_game.dart';
import '../game/drive_world.dart' show DriveMission;
import '../world/city_builder.dart';
import '../world/city_map_loader.dart';
import 'full_map_overlay.dart'
    show paintDeliveryRoute, paintMapArrow, waypointColor;

class CityRadar extends StatelessWidget {
  const CityRadar({super.key, required this.game, this.expanded = false});

  final DrivingGame game;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final city = game.city;
    if (city == null) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: CustomPaint(
        size: const Size(380, 200),
        painter: _CityRadarPainter(
          city,
          game,
          game.cityDestination,
          expanded: expanded,
        ),
      ),
    );
  }
}

class _CityRadarPainter extends CustomPainter {
  _CityRadarPainter(this.city, this.game, this.target, {required this.expanded})
    : super(repaint: Listenable.merge([game.mapPose, game.waypoint]));

  final CityBuilder city;
  final DrivingGame game;
  final CityStop? target;
  final bool expanded;
  static final _paths = Expando<Map<CityLayer, Path>>();
  static final _localPaths =
      Expando<({Offset center, Map<CityLayer, Path> paths})>();

  static Map<CityLayer, Path> _makePaths(Iterable<CitySpan> spans) {
    final paths = {for (final layer in CityLayer.values) layer: Path()};
    for (final span in spans) {
      paths[span.line.layer]!
        ..moveTo(span.a.dx, span.a.dy)
        ..lineTo(span.b.dx, span.b.dy);
    }
    return paths;
  }

  Map<CityLayer, Path> _pathsNear(Offset center) {
    final cached = _localPaths[city];
    if (cached != null && (center - cached.center).distanceSquared < 45 * 45) {
      return cached.paths;
    }
    final paths = _makePaths(city.nearbySpans(center, 250));
    _localPaths[city] = (center: center, paths: paths);
    return paths;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide < 24) return;
    final box = Offset.zero & size;
    canvas.save();
    canvas.clipRect(box);
    final paint = Paint()..color = const Color(0xee161b31);
    canvas.drawRect(box, paint);

    final center = expanded
        ? city.data.bounds.center
        : game.mapPose.value.position;
    const border = 14.0;
    final scale = expanded
        ? math
              .min(
                (size.width - border * 2) / city.data.bounds.width,
                (size.height - border * 2) / city.data.bounds.height,
              )
              .clamp(.001, double.infinity)
        : math.min(size.width, size.height) / 190;
    final origin = box.center;
    Offset project(Offset point) => origin + (point - center) * scale;
    final paths = expanded
        ? (_paths[city] ??= _makePaths(city.spans))
        : _pathsNear(center);
    canvas.save();
    canvas.translate(
      origin.dx - center.dx * scale,
      origin.dy - center.dy * scale,
    );
    canvas.scale(scale);
    paint
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final layer in [CityLayer.water, CityLayer.road, CityLayer.rail]) {
      paint.color = switch (layer) {
        CityLayer.water => const Color(0xff62a6b3),
        CityLayer.road => const Color(0xff8990a1),
        CityLayer.rail => const Color(0xffd0b890),
      };
      paint.strokeWidth = (layer == CityLayer.water ? 2.7 : 1.15) / scale;
      canvas.drawPath(paths[layer]!, paint);
    }
    canvas.restore();

    paintDeliveryRoute(canvas, game, project, 2.6);
    if (expanded) {
      for (final place in [
        ...city.data.neighborhoods,
        ...city.data.landmarks.where(
          (site) =>
              site.type == 'station' ||
              site.type == 'marketplace' ||
              site.type == 'place_of_worship',
        ),
      ]) {
        if (place.name.isEmpty) continue;
        final anchor = project(place.point);
        if (box.deflate(7).contains(anchor)) {
          _label(
            canvas,
            place.approximate ? '≈ ${place.name}' : place.name,
            anchor.translate(4, -13),
            10,
            const Color(0xfff4e3ba),
          );
        }
      }
    } else {
      _label(
        canvas,
        game.view.value.location,
        const Offset(7, 4),
        10,
        const Color(0xfff4e3ba),
        maxWidth: size.width - 14,
      );
    }

    paint.style = PaintingStyle.fill;
    if (city.deliveryOffice case final office?) {
      final location = project(office.storefront.point);
      final home = Offset(
        location.dx.clamp(9, size.width - 9),
        location.dy.clamp(19.0, math.max(19.0, size.height - 18)),
      );
      final badge = Path()
        ..moveTo(home.dx, home.dy - 6)
        ..lineTo(home.dx + 6, home.dy - 1)
        ..lineTo(home.dx + 4, home.dy - 1)
        ..lineTo(home.dx + 4, home.dy + 5)
        ..lineTo(home.dx - 4, home.dy + 5)
        ..lineTo(home.dx - 4, home.dy - 1)
        ..lineTo(home.dx - 6, home.dy - 1)
        ..close();
      const marker = Color(0xff83e2cd);
      canvas.drawCircle(home, 8, paint..color = const Color(0xff223649));
      canvas.drawPath(badge, paint..color = marker);
      if (expanded) {
        final textX = (home.dx + 9)
            .clamp(5.0, math.max(5.0, size.width - 88))
            .toDouble();
        _label(
          canvas,
          deliveryOfficeName,
          Offset(textX, home.dy - 12),
          10,
          marker,
        );
      }
    }
    final playerMarker = project(game.mapPose.value.position);
    if (target case final goal?) {
      final delta = project(goal.point) - playerMarker;
      final factor = math.max(
        1.0,
        math.max(
          delta.dx.abs() / math.max(1.0, size.width / 2 - 9),
          delta.dy.abs() / math.max(1.0, size.height / 2 - 12),
        ),
      );
      final marker = playerMarker + delta / factor;
      final color = game.mission == DriveMission.carrying
          ? const Color(0xffffc46c)
          : const Color(0xff79e9c8);
      canvas.drawCircle(marker, 7, paint..color = const Color(0xff101327));
      canvas.drawCircle(marker, 5, paint..color = color);
      if (factor > 1) {
        canvas.save();
        canvas.translate(marker.dx, marker.dy);
        canvas.rotate(math.atan2(delta.dy, delta.dx));
        canvas.drawPath(
          Path()
            ..moveTo(9, 0)
            ..lineTo(3, 4)
            ..lineTo(3, -4)
            ..close(),
          paint,
        );
        canvas.restore();
      }
    }
    if (game.waypoint.value case final pin?) {
      final delta = project(pin) - playerMarker;
      final rect = box.deflate(9);
      var fraction = 1.0;
      if (delta.dx != 0) {
        fraction = math.min(
          fraction,
          ((delta.dx > 0 ? rect.right : rect.left) - playerMarker.dx) /
              delta.dx,
        );
      }
      if (delta.dy != 0) {
        fraction = math.min(
          fraction,
          ((delta.dy > 0 ? rect.bottom : rect.top) - playerMarker.dy) /
              delta.dy,
        );
      }
      final marker = playerMarker + delta * fraction.clamp(0.0, 1.0);
      canvas.drawLine(
        playerMarker,
        marker,
        paint
          ..color = waypointColor
          ..strokeWidth = 1.6,
      );
      canvas.drawCircle(marker, 4, paint);
    }
    paintMapArrow(canvas, playerMarker, game.mapPose.value.yaw, 6);
    if (expanded) {
      final bounds = city.data.bounds;
      canvas.drawRect(
        Rect.fromPoints(project(bounds.topLeft), project(bounds.bottomRight)),
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0x5592a6b1),
      );
    }
    canvas.restore();
  }

  void _label(
    Canvas canvas,
    String value,
    Offset point,
    double size,
    Color color, {
    double maxWidth = 190,
  }) {
    final label = TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(
          fontSize: size,
          fontFamily: 'Noto Sans Arabic',
          color: color,
          backgroundColor: const Color(0xbb161b31),
        ),
      ),
      textDirection: TextDirection.rtl,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: math.max(1, maxWidth));
    label.paint(canvas, point);
    label.dispose();
  }

  @override
  bool shouldRepaint(_CityRadarPainter oldDelegate) =>
      city != oldDelegate.city ||
      game != oldDelegate.game ||
      expanded != oldDelegate.expanded ||
      target != oldDelegate.target;
}
