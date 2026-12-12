import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../game/drive_game.dart';
import '../game/drive_world.dart';
import 'full_map_overlay.dart';

/// Keeps a live map mounted while the simulation publishes changes to the HUD.
class DriveOverlayLayer extends StatelessWidget {
  const DriveOverlayLayer({
    super.key,
    required this.game,
    required this.builder,
  });

  final DrivingGame game;
  final Widget Function(BuildContext context, DriveView view) builder;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<DrivePanel>(
    valueListenable: game.panels,
    builder: (context, panel, _) {
      if (panel == DrivePanel.map && game.city != null) {
        return FullMapOverlay(game: game);
      }
      return ValueListenableBuilder<DriveView>(
        valueListenable: game.view,
        builder: (context, view, _) => builder(context, view),
      );
    },
  );
}

/// Connects the driving simulation to Flutter's display clock.
class DriveViewport extends StatefulWidget {
  const DriveViewport({
    super.key,
    required this.game,
    this.showModels = true,
    this.simulate = true,
    this.onNativeInitialized,
    this.onNativeFrame,
  });

  final DrivingGame game;
  final bool showModels, simulate;
  final VoidCallback? onNativeInitialized, onNativeFrame;

  @override
  State<DriveViewport> createState() => _DriveViewportState();
}

class _DriveViewportState extends State<DriveViewport>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _frames = ValueNotifier(0);
  late final Ticker _ticker;
  Duration? _lastFrame;
  bool _foreground = true;
  bool _tickerMode = true;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    final lifecycle = binding.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _ticker = createTicker(_tick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerMode = TickerMode.valuesOf(context).enabled;
    _syncTicker();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncTicker();
  }

  @override
  void didUpdateWidget(DriveViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
    if (oldWidget.showModels != widget.showModels) _frames.value++;
  }

  void _syncTicker() {
    final running = _foreground && _tickerMode && widget.simulate;
    if (running == _ticker.isActive) return;
    _lastFrame = null;
    if (running) {
      _ticker.start();
    } else {
      _ticker.stop();
    }
  }

  void _tick(Duration elapsed) {
    final previous = _lastFrame;
    _lastFrame = elapsed;
    if (previous != null) {
      widget.game.update(
        (elapsed - previous).inMicroseconds / Duration.microsecondsPerSecond,
      );
    }
    final covered =
        widget.game.panel == DrivePanel.map && widget.game.city != null;
    widget.game.coverWorld(covered);
    if (!covered && !widget.game.hasNativeFrame) _frames.value++;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _frames.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.topLeft,
    fit: StackFit.expand,
    children: [
      RepaintBoundary(
        child: CustomPaint(
          painter: _DriveLandscapePainter(widget.game, repaint: _frames),
          isComplex: true,
          willChange: true,
        ),
      ),
      if (widget.showModels)
        DriveModelLayer(
          key: ObjectKey(widget.game),
          game: widget.game,
          onInitialized: widget.onNativeInitialized,
          onFirstFrame: widget.onNativeFrame,
        ),
    ],
  );
}

class _DriveLandscapePainter extends CustomPainter {
  _DriveLandscapePainter(this.game, {required Listenable repaint})
    : super(repaint: Listenable.merge([repaint, game.worldModelChanges]));

  final DrivingGame game;

  @override
  void paint(Canvas canvas, Size size) => game.paintScene(canvas, size);

  @override
  bool shouldRepaint(_DriveLandscapePainter oldDelegate) =>
      game != oldDelegate.game;
}
