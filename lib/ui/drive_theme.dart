import 'package:material_ui/material_ui.dart';

const nightInk = Color(0xFF101327);
const nightPanel = Color(0xF51A1D38);
const nightBorder = Color(0xFF505172);
const lanternGold = Color(0xFFFFC875);
const warmPaper = Color(0xFFFFF2DD);
const nightMuted = Color(0xFFC8BFD9);

String arabicDigits(Object value) {
  const digits = '٠١٢٣٤٥٦٧٨٩';
  return value.toString().replaceAllMapped(
    RegExp(r'[0-9.]'),
    (match) => match[0] == '.' ? '٫' : digits[int.parse(match[0]!)],
  );
}

class NightButton extends StatelessWidget {
  const NightButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.icon,
    this.primary = false,
    this.minimumHeight = 52,
  });

  final String text;
  final VoidCallback onPressed;
  final IconData? icon;
  final bool primary;
  final double minimumHeight;

  @override
  Widget build(BuildContext context) {
    final style = FilledButton.styleFrom(
      foregroundColor: primary ? nightInk : warmPaper,
      backgroundColor: primary ? lanternGold : const Color(0xFF272943),
      minimumSize: Size(64, minimumHeight),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      textStyle: Theme.of(context).textTheme.labelLarge
          ?.copyWith(fontSize: 17, fontWeight: FontWeight.w700),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      side: primary ? BorderSide.none : const BorderSide(color: nightBorder),
    );
    final buttonIcon = icon;
    if (buttonIcon == null) {
      return FilledButton(
        onPressed: onPressed,
        style: style,
        child: Text(text),
      );
    }
    return FilledButton.icon(
      onPressed: onPressed,
      style: style,
      icon: Icon(buttonIcon, size: 21),
      label: Text(text),
    );
  }
}

class NightDialog extends StatelessWidget {
  const NightDialog({
    super.key,
    required this.icon,
    required this.title,
    required this.children,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xB5101327),
      child: SafeArea(
        minimum: const EdgeInsets.all(12),
        child: Center(
          child: SingleChildScrollView(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 490),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
              decoration: BoxDecoration(
                color: nightPanel,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: nightBorder),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      DecoratedBox(
                        decoration: const BoxDecoration(
                          color: Color(0x36FFC875),
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(9),
                          child: Icon(icon, color: lanternGold, size: 24),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          title,
                          style: const TextStyle(
                            color: warmPaper,
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ...children,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
