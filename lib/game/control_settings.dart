import 'dart:ui';

enum SteeringMode {
  buttons('أزرار اتجاهات'),
  wheel('دركسيون لمس'),
  joystick('عصا تحكم افتراضية');

  const SteeringMode(this.label);
  final String label;
}

enum ControlHandedness {
  standard('قياسي'),
  reversed('معكوس');

  const ControlHandedness(this.label);
  final String label;
}

enum GraphicsQuality {
  low('منخفض'),
  medium('متوسط'),
  high('عالي');

  const GraphicsQuality(this.label);
  final String label;
}

enum DriveControl {
  steering('التوجيه / عصا الحركة', Offset(.09, .86), Size(110, 98)),
  gas('البنزين / الجري', Offset(.94, .89), Size(79, 53)),
  brake('الفرامل / المارشدير', Offset(.80, .89), Size(93, 53)),
  interact('التفاعل', Offset(.50, .78), Size(128, 49)),
  mount('الركوب والنزول', Offset(.84, .55), Size(67, 49)),
  flashlight('الكشاف', Offset(.67, .92), Size(62, 49)),
  horn('الكلاكس', Offset(.95, .55), Size(59, 49)),
  headlight('نور المركبة', Offset(.95, .25), Size(69, 49)),
  // These centers still identify unmodified positions in existing saves.
  camera('الكاميرا', Offset(.32, .07), Size(48, 44)),
  map('الخريطة', Offset(.20, .07), Size(48, 44)),
  pause('إيقاف مؤقت', Offset(.08, .07), Size(48, 44)),
  shop('المتجر', Offset(.44, .07), Size(48, 44));

  const DriveControl(this.label, this.defaultCenter, this.baseSize);
  final String label;
  final Offset defaultCenter;
  final Size baseSize;

  static const utilityRow = [pause, map, camera, shop];
}

class ControlPlacement {
  const ControlPlacement({
    required this.center,
    this.scale = 1,
    this.opacity = 1,
  });

  final Offset center;
  final double scale;
  final double opacity;

  ControlPlacement copyWith({Offset? center, double? scale, double? opacity}) {
    final point = center ?? this.center;
    return ControlPlacement(
      center: Offset(
        _range(point.dx, 0, 1, this.center.dx),
        _range(point.dy, 0, 1, this.center.dy),
      ),
      scale: _range(scale ?? this.scale, .7, 1.4, 1),
      opacity: _range(opacity ?? this.opacity, .4, 1, 1),
    );
  }

  static ControlPlacement decode(Object? raw, ControlPlacement fallback) {
    if (raw is! Map) return fallback;
    return ControlPlacement(
      center: Offset(
        _range(raw['x'], 0, 1, fallback.center.dx),
        _range(raw['y'], 0, 1, fallback.center.dy),
      ),
      scale: _range(raw['scale'], .7, 1.4, 1),
      opacity: _range(raw['opacity'], .4, 1, 1),
    );
  }

  Map<String, double> encode() => {
    'x': center.dx,
    'y': center.dy,
    'scale': scale,
    'opacity': opacity,
  };
}

class ControlLayoutConfig {
  const ControlLayoutConfig._({
    required this.steeringMode,
    required this.handedness,
    required this.steeringSensitivity,
    required this.cameraSensitivity,
    required this.soundEnabled,
    required this.volume,
    required this.hapticsEnabled,
    required this.graphicsQuality,
    required this.showHints,
    required this.placements,
  });

  const ControlLayoutConfig.defaults({bool soundEnabled = true})
    : this._(
        steeringMode: SteeringMode.buttons,
        handedness: ControlHandedness.standard,
        steeringSensitivity: 1,
        cameraSensitivity: 1,
        soundEnabled: soundEnabled,
        volume: 1,
        hapticsEnabled: true,
        graphicsQuality: GraphicsQuality.medium,
        showHints: true,
        placements: const {},
      );

  static const schema = 2;
  final SteeringMode steeringMode;
  final ControlHandedness handedness;
  final double steeringSensitivity, cameraSensitivity, volume;
  final bool soundEnabled, hapticsEnabled, showHints;
  final GraphicsQuality graphicsQuality;
  final Map<DriveControl, ControlPlacement> placements;

  ControlPlacement placement(DriveControl id) =>
      placements[id] ?? _defaultPlacement(id, handedness);

  bool usesUtilityRow(DriveControl id) =>
      DriveControl.utilityRow.contains(id) &&
      placement(id).center == _defaultPlacement(id, handedness).center;

  ControlLayoutConfig copyWith({
    SteeringMode? steeringMode,
    ControlHandedness? handedness,
    double? steeringSensitivity,
    double? cameraSensitivity,
    double? volume,
    bool? soundEnabled,
    bool? hapticsEnabled,
    bool? showHints,
    GraphicsQuality? graphicsQuality,
    Map<DriveControl, ControlPlacement>? placements,
  }) {
    final hand = handedness ?? this.handedness;
    final nextPlacements = placements ?? this.placements;
    final mirror = placements == null && hand != this.handedness;
    return ControlLayoutConfig._(
      steeringMode: steeringMode ?? this.steeringMode,
      handedness: hand,
      steeringSensitivity: _range(
        steeringSensitivity,
        .5,
        2,
        this.steeringSensitivity,
      ),
      cameraSensitivity: _range(
        cameraSensitivity,
        .5,
        2,
        this.cameraSensitivity,
      ),
      volume: _range(volume, 0, 1, this.volume),
      soundEnabled: soundEnabled ?? this.soundEnabled,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
      showHints: showHints ?? this.showHints,
      graphicsQuality: graphicsQuality ?? this.graphicsQuality,
      placements: Map.unmodifiable({
        for (final entry in nextPlacements.entries)
          entry.key: mirror
              ? entry.value.copyWith(
                  center: Offset(
                    1 - entry.value.center.dx,
                    entry.value.center.dy,
                  ),
                )
              : ControlPlacement.decode(
                  entry.value.encode(),
                  _defaultPlacement(entry.key, hand),
                ),
      }),
    );
  }

  ControlLayoutConfig resetLayout() => copyWith(placements: const {});

  Map<String, Object> encode() => {
    'version': schema,
    'steeringMode': steeringMode.name,
    'handedness': handedness.name,
    'steeringSensitivity': steeringSensitivity,
    'cameraSensitivity': cameraSensitivity,
    'soundEnabled': soundEnabled,
    'volume': volume,
    'hapticsEnabled': hapticsEnabled,
    'graphicsQuality': graphicsQuality.name,
    'showHints': showHints,
    'placements': {
      for (final entry in placements.entries)
        entry.key.name: entry.value.encode(),
    },
  };

  static ControlLayoutConfig decode(Object? raw, {bool legacySound = true}) {
    final fallback = ControlLayoutConfig.defaults(soundEnabled: legacySound);
    if (raw is! Map || raw['version'] != 1 && raw['version'] != schema) {
      return fallback;
    }
    final hand =
        ControlHandedness.values.asNameMap()[raw['handedness']] ??
        fallback.handedness;
    final layout = raw['placements'];
    final placements = <DriveControl, ControlPlacement>{};
    if (layout is Map) {
      final legacyLayout =
          raw['version'] == 1 &&
          DriveControl.values.every((id) => layout.containsKey(id.name));
      for (final id in DriveControl.values) {
        if (!layout.containsKey(id.name)) continue;
        final original = _defaultPlacement(id, hand);
        var saved = ControlPlacement.decode(layout[id.name], original);
        // The first layout editor saved every center when any button moved,
        // including the old row pushed down to fit beneath its toolbar.
        if (legacyLayout &&
            DriveControl.utilityRow.contains(id) &&
            (saved.center.dx - original.center.dx).abs() < .026 &&
            saved.center.dy >= original.center.dy - .005 &&
            saved.center.dy <= .14) {
          saved = saved.copyWith(center: original.center);
        }
        placements[id] = saved;
      }
    }
    return fallback.copyWith(
      steeringMode: SteeringMode.values.asNameMap()[raw['steeringMode']],
      handedness: hand,
      steeringSensitivity: _range(raw['steeringSensitivity'], .5, 2, 1),
      cameraSensitivity: _range(raw['cameraSensitivity'], .5, 2, 1),
      volume: _range(raw['volume'], 0, 1, 1),
      soundEnabled: raw['soundEnabled'] is bool
          ? raw['soundEnabled'] as bool
          : legacySound,
      hapticsEnabled: raw['hapticsEnabled'] is bool
          ? raw['hapticsEnabled'] as bool
          : true,
      showHints: raw['showHints'] is bool ? raw['showHints'] as bool : true,
      graphicsQuality: GraphicsQuality.values
          .asNameMap()[raw['graphicsQuality']],
      placements: placements,
    );
  }
}

ControlPlacement _defaultPlacement(DriveControl id, ControlHandedness hand) {
  final point = id.defaultCenter;
  return ControlPlacement(
    center: hand == ControlHandedness.reversed
        ? Offset(1 - point.dx, point.dy)
        : point,
  );
}

double _range(Object? raw, double min, double max, double fallback) =>
    raw is num && raw.isFinite ? raw.clamp(min, max).toDouble() : fallback;
