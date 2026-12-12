import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'drive_theme.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const AboutScreen()));

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: nightInk,
    appBar: _aboutAppBar(context, 'عن اللعبة'),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Center(
                child: Image.asset(
                  'assets/branding/last_journey.png',
                  width: 180,
                  height: 164,
                  fit: BoxFit.contain,
                  excludeFromSemantics: true,
                ),
              ),
              const SizedBox(height: 12),
              const _AboutSection(
                icon: Icons.info_outline,
                title: 'بيانات اللعبة',
                children: [
                  _AboutFact('الاسم', 'الرحلة الأخيرة (The Last Journey)'),
                  _AboutFact('الإصدار', '0.1.0'),
                  _AboutFact(
                    'النوع',
                    'مغامرة قيادة وتوصيل ثلاثية الأبعاد (3D Driving & Delivery)',
                  ),
                ],
              ),
              const _AboutSection(
                icon: Icons.person_outline,
                title: 'فريق التطوير',
                children: [
                  _AboutFact(
                    'تصميم وبرمجة وتطوير',
                    'أحمد سامي (Ahmed Samy)',
                    featured: true,
                  ),
                ],
              ),
              const _AboutSection(
                icon: Icons.auto_stories_outlined,
                title: 'قصة وفكرة اللعبة',
                children: [
                  Text(
                    'مغامرة مستوحاة من شوارع مدينة التل الكبير بمحافظة الإسماعيلية '
                    'وكباريها ومعالمها، ومنها ترعة الإسماعيلية والمحطة ومسجد الحمادة القديم.',
                  ),
                  Text(
                    'تبدأ رحلتك من مكتب التوصيل. سلّم الطلبات لتحصل على أجرك وتشتري '
                    'عجلة أو موتوسيكل أو توك توك، وتعامل مع العربيات والأتوبيسات في الطريق.',
                  ),
                ],
              ),
              const _AboutSection(
                icon: Icons.layers_outlined,
                title: 'التقنيات والأدوات المستخدمة',
                children: [
                  _AboutFact(
                    'محرك العرض ثلاثي الأبعاد',
                    'Thermion / Filament لعرض المشهد والإضاءة.',
                  ),
                  _AboutFact(
                    'إطار التطوير',
                    'Flutter وDart، مع صوتيات تفاعلية وحفظ تلقائي للتقدّم.',
                  ),
                  _AboutFact(
                    'بيانات الخريطة',
                    'شوارع وأحياء التل الكبير من بيانات OpenStreetMap.',
                  ),
                  _AboutFact(
                    'التصميم والمجسّمات',
                    'مجسّمات ثلاثية الأبعاد وبيئة حضرية ومؤثرات صوتية جرى تجهيزها للعبة.',
                  ),
                ],
              ),
              const _AboutSection(
                icon: Icons.gamepad_outlined,
                title: 'طريقة اللعب',
                children: [
                  Text('• استلم طلبك من مكتب التوصيل باستخدام زر التفاعل.'),
                  Text('• اتبع علامة وجهتك على الرادار.'),
                  Text('• راعي حركة المرور عند الكباري وتقاطع السكة الحديد.'),
                  Text('• استخدم أرباح التوصيل لشراء مركبة من المعرض.'),
                ],
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => const _ResourceNoticesScreen(),
                    ),
                  ),
                  icon: const Icon(Icons.policy_outlined),
                  label: const Text('تراخيص الموارد'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

AppBar _aboutAppBar(BuildContext context, String title) => AppBar(
  backgroundColor: nightInk,
  foregroundColor: warmPaper,
  leading: IconButton(
    tooltip: 'رجوع',
    icon: const BackButtonIcon(),
    onPressed: () => Navigator.of(context).pop(),
  ),
  title: Text(title),
);

class _AboutSection extends StatelessWidget {
  const _AboutSection({
    required this.icon,
    required this.title,
    required this.children,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: nightPanel,
      border: Border.all(color: nightBorder),
      borderRadius: BorderRadius.circular(14),
    ),
    child: DefaultTextStyle.merge(
      style: const TextStyle(color: warmPaper, height: 1.55),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 9,
        children: [
          Row(
            children: [
              Icon(icon, color: lanternGold, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
          ...children,
        ],
      ),
    ),
  );
}

class _AboutFact extends StatelessWidget {
  const _AboutFact(this.title, this.value, {this.featured = false});

  final String title, value;
  final bool featured;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(title, style: const TextStyle(color: nightMuted, fontSize: 12)),
      Text(
        value,
        style: featured
            ? const TextStyle(
                color: lanternGold,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              )
            : null,
      ),
    ],
  );
}

class _ResourceNoticesScreen extends StatefulWidget {
  const _ResourceNoticesScreen();

  @override
  State<_ResourceNoticesScreen> createState() => _ResourceNoticesScreenState();
}

class _ResourceNoticesScreenState extends State<_ResourceNoticesScreen> {
  final _notice = rootBundle.loadString('assets/RESOURCE_LICENSES.txt');

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: nightInk,
    appBar: _aboutAppBar(context, 'تراخيص الموارد'),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: FutureBuilder<String>(
            future: _notice,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(child: Text('تعذّر قراءة تراخيص الموارد.'));
              }
              final text = snapshot.data;
              if (text == null) {
                return const Center(child: CircularProgressIndicator());
              }
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  SelectableText(
                    text,
                    style: const TextStyle(color: warmPaper, height: 1.6),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}
