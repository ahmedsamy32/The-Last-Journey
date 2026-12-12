import 'package:material_ui/material_ui.dart';

import 'drive_theme.dart';

enum WorldLoadingStage {
  map('جاري تحميل خريطة التل الكبير...', .08),
  streets('جاري تجهيز الشوارع والكباري...', .30),
  buildings('جاري بناء المباني ومكتب التوصيل...', .58),
  vehicle('جاري تجهيز المركبة...', .88);

  const WorldLoadingStage(this.status, this.progress);

  final String status;
  final double progress;
}

class WorldLoadingOverlay extends StatelessWidget {
  const WorldLoadingOverlay({
    super.key,
    required this.stage,
    this.failed = false,
    this.errorMessage,
    required this.onBack,
  });

  final WorldLoadingStage stage;
  final bool failed;
  final String? errorMessage;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: nightInk,
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, size) => Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    'assets/branding/last_journey.png',
                    width: 225,
                    height: (size.maxHeight * .48).clamp(80.0, 205.0),
                    fit: BoxFit.contain,
                    excludeFromSemantics: true,
                  ),
                  const SizedBox(height: 12),
                  if (failed) ...[
                    Text(
                      errorMessage ?? 'تعذّر تجهيز خريطة التل الكبير.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: warmPaper, fontSize: 16),
                    ),
                    const SizedBox(height: 16),
                    NightButton(text: 'رجوع', onPressed: onBack),
                  ] else ...[
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        stage.status,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: warmPaper, fontSize: 16),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: 300,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: stage.progress),
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        builder: (context, progress, _) =>
                            LinearProgressIndicator(
                              value: progress,
                              minHeight: 6,
                              borderRadius: BorderRadius.circular(4),
                              backgroundColor: nightBorder,
                              color: lanternGold,
                              semanticsLabel: 'تحميل المشهد',
                            ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
