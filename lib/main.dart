import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'storage/drive_store.dart';
import 'ui/about_screen.dart';
import 'ui/drive_settings.dart';
import 'ui/drive_theme.dart';
import 'ui/driving_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) {
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }
  final save = await DriveStore.open();
  runApp(LastDeliveryApp(save: save));
}

class LastDeliveryApp extends StatefulWidget {
  const LastDeliveryApp({required this.save, super.key});

  final DriveStore save;

  @override
  State<LastDeliveryApp> createState() => _LastDeliveryAppState();
}

class _LastDeliveryAppState extends State<LastDeliveryApp> {
  @override
  void dispose() {
    widget.save.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'The Last Journey',
    theme: ThemeData(
      fontFamily: 'Noto Sans Arabic',
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFFFFC477),
        brightness: Brightness.dark,
      ),
      scaffoldBackgroundColor: const Color(0xFF101124),
    ),
    builder: (context, child) =>
        Directionality(textDirection: TextDirection.rtl, child: child!),
    home: _MainMenu(save: widget.save),
  );
}

class _MainMenu extends StatelessWidget {
  const _MainMenu({required this.save});

  final DriveStore save;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff201b36), Color(0xff101324)],
        ),
      ),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, size) {
            final wide = size.maxWidth >= 620;
            final compact = wide && size.maxHeight < 410;
            final buttonHeight = compact ? 48.0 : 52.0;
            final padding = EdgeInsets.symmetric(
              horizontal: wide ? 24 : 18,
              vertical: compact ? 8 : (size.maxHeight < 360 ? 12 : 20),
            );
            const logoSize = 250.0;
            final logoHeight = wide
                ? size.maxHeight - padding.vertical
                : size.maxHeight * .56;
            final logo = Image(
              image: const AssetImage('assets/branding/last_journey.png'),
              width: logoSize,
              height: logoHeight.clamp(0.0, logoSize).toDouble(),
              fit: BoxFit.contain,
              filterQuality: FilterQuality.medium,
              excludeFromSemantics: true,
            );
            final content = ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: wide
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.center,
                children: [
                  const Text(
                    'التل الكبير، الإسماعيلية',
                    style: TextStyle(
                      color: lanternGold,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'الرحلة الأخيرة',
                      style: TextStyle(
                        color: warmPaper,
                        fontSize: compact ? 32 : (wide ? 38 : 34),
                        fontWeight: FontWeight.w900,
                        height: 1.15,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'مغامرة قيادة وتوصيل في شوارع التل الكبير',
                    textAlign: wide ? TextAlign.start : TextAlign.center,
                    style: const TextStyle(
                      color: nightMuted,
                      fontSize: 16,
                      height: 1.45,
                    ),
                  ),
                  SizedBox(height: compact ? 12 : 18),
                  SizedBox(
                    width: 300,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: compact ? 6 : 8,
                      children: [
                        NightButton(
                          text: 'ابدأ الرحلة',
                          minimumHeight: buttonHeight,
                          primary: true,
                          icon: Icons.map_outlined,
                          onPressed: () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => DrivingScreen(save: save),
                            ),
                          ),
                        ),
                        NightButton(
                          text: 'قيادة حرة',
                          minimumHeight: buttonHeight,
                          icon: Icons.directions_car_outlined,
                          onPressed: () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) =>
                                  DrivingScreen(save: save, freeDrive: true),
                            ),
                          ),
                        ),
                        NightButton(
                          text: 'الإعدادات',
                          minimumHeight: buttonHeight,
                          icon: Icons.settings_outlined,
                          onPressed: () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (context) => Scaffold(
                                body: DriveSettingsFlow(
                                  save: save,
                                  onClose: () => Navigator.of(context).pop(),
                                ),
                              ),
                            ),
                          ),
                        ),
                        NightButton(
                          text: 'عن اللعبة',
                          minimumHeight: buttonHeight,
                          icon: Icons.info_outline,
                          onPressed: () => AboutScreen.open(context),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
            return Center(
              child: SingleChildScrollView(
                padding: padding,
                child: wide
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        textDirection: TextDirection.ltr,
                        children: [
                          logo,
                          SizedBox(width: size.maxWidth >= 820 ? 38 : 24),
                          Flexible(child: content),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [logo, const SizedBox(height: 16), content],
                      ),
              ),
            );
          },
        ),
      ),
    ),
  );
}
