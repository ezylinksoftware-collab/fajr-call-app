import 'package:flutter/material.dart';

import '../config.dart';
import 'ui.dart';

/// "How it works": a short, simple guide for new installers (opens once after
/// setup, and any time from the ? button on the home screen).
class GuideScreen extends StatefulWidget {
  const GuideScreen({super.key, required this.isTamil});
  final bool isTamil;

  @override
  State<GuideScreen> createState() => _GuideScreenState();
}

class _Step {
  const _Step(this.icon, this.titleTa, this.titleEn, this.bodyTa, this.bodyEn);
  final IconData icon;
  final String titleTa, titleEn, bodyTa, bodyEn;
}

const _steps = [
  _Step(
    Icons.mosque,
    'ஃபஜர் நேரத்தில் ஒரு "கால்"',
    'A "call" at Fajr time',
    'உங்கள் இடத்தின் ஃபஜர் நேரத்தில் ஃபோனுக்கு ஒரு கால் போல் அடிக்கும். ஸ்க்ரீன் ஆஃப், லாக், சைலண்ட் மோடிலும் அடிக்கும்.\n\nமெயின் சுவிட்சை ON செய்தால் போதும். தினமும் தானாக வரும்.',
    'At Fajr time for your location, your phone rings like an incoming call, even when it is locked, the screen is off or it is on silent.\n\nJust turn the main switch ON. It comes every day by itself.',
  ),
  _Step(
    Icons.schedule,
    'உங்கள் பள்ளி நேரத்துக்கு மாற்றலாம்',
    'Match your masjid time',
    'GPS மூலம் உங்கள் ஊரின் ஃபஜர் நேரம் தானாக வரும். உங்கள் பள்ளியில் பாங்கு / இகாமத் கொஞ்சம் முன்ன பின்ன என்றால், முகப்பு பக்கம் → "ஃபஜர் கால் நேரம்" → +1 / +5 / +10 (அல்லது –) அழுத்தி மாற்றுங்கள்.\n\nஉதா: GPS 5:00, இகாமத் 5:10 → +10. தினமும் இதே மாற்றம் தானாக சேரும்.',
    'GPS gives your town\'s Fajr time automatically. If your masjid\'s adhan / iqamah is a bit earlier or later, go to Home → "Fajr call time" and tap +1 / +5 / +10 (or minus).\n\nE.g. GPS 5:00, iqamah 5:10 → +10. The same change is applied every day.',
  ),
  _Step(
    Icons.call,
    'பச்சை பட்டனை அழுத்தி முழுசா கேளுங்கள்',
    'Press green and listen fully',
    'பச்சை பட்டனை அழுத்தினால் ஒரு சிறிய நினைவூட்டல் செய்தி வரும். முழுசா (100%) கேட்டால் தான் "எழுந்துவிட்டீர்கள்" என்று கணக்கு.\n\nகட் செய்தால் அல்லது பாதியில் நிறுத்தினால் $kRetryGapMinutes நிமிடத்தில் மீண்டும் அழைக்கும்.',
    'Press the green button and a short reminder plays. Only when you listen to 100% does it count as "awake".\n\nIf you cut it or stop half way, it calls again in $kRetryGapMinutes minutes.',
  ),
  _Step(
    Icons.groups,
    'தோழர்கள் (Companions)',
    'Companions (தோழர்கள்)',
    'எல்லா கால்களையும் மிஸ் செய்தால், நீங்கள் சேர்த்த தோழர் ஃபோனில் லவுட் அலாரம் அடிக்கும் – அவர் உங்களுக்கு கால் செய்து எழுப்புவார்.\n\n1வது தோழர் 2 நிமிடத்தில் "இப்போதே கால் செய்" அழுத்தவில்லை என்றால் 2வது, பிறகு 3வது. ஒருவர் அழுத்தினால் மற்றவர்களுக்கு போகாது.\n\n⚙️ அமைப்புகள் → தோழர்கள் → WhatsApp-ல் அழைக்கவும் (அதிகபட்சம் 3).',
    'If you miss every call, a companion you added gets a loud alarm and calls you to wake you up.\n\nIf companion 1 does not press "Call now" within 2 minutes, companion 2, then 3. Once one presses it, the others are not alerted.\n\n⚙️ Settings → Companions → invite on WhatsApp (up to 3).',
  ),
  _Step(
    Icons.nightlight_round,
    'சஹர் & தஹஜ்ஜுத் (விருப்பம்)',
    'Sahar & Tahajjud (optional)',
    'ரமலானில் சஹருக்கும், இரவுத் தொழுகை தஹஜ்ஜுத்துக்கும் தனி அலாரம் வைக்கலாம். நேரத்தை நீங்களே தேர்வு செய்யுங்கள். "தோழர்களுக்கும் அலர்ட்" டிக் செய்தால் மட்டும் தோழர்களுக்கு அலர்ட் போகும்; இல்லையென்றால் உங்கள் ஃபோனில் மட்டும் அலாரம் அடிக்கும்.\n\nமுகப்பு பக்கம் → "சஹர் & தஹஜ்ஜுத் அலாரம்".',
    'You can add a separate alarm for Sahar in Ramadan and for the Tahajjud night prayer, at a time you choose. Companions are alerted only if you tick "Also alert my companions"; otherwise only your phone rings.\n\nHome → "Sahar & Tahajjud alarms".',
  ),
  _Step(
    Icons.check_circle,
    'ஒரு முறை டெஸ்ட் செய்யுங்கள்',
    'Test it once',
    'முகப்பு பக்கத்தின் கீழே உள்ள சிறிய "அலாரம் டெஸ்ட் (முதல் முறை மட்டும்)" ஐ ஒரு முறை அழுத்துங்கள். 10 வினாடியில் கால் வரும் – உங்கள் ஃபோனில் சரியாக வேலை செய்கிறதா என்று பார்க்க மட்டும். தினமும் தேவையில்லை. இன்றைய நிஜ கால் மாறாது.\n\nசந்தேகமா? இந்த வழிகாட்டியை ? பட்டனில் மீண்டும் பார்க்கலாம். அனுமதிகள் பற்றி: 🛡 பட்டன்.',
    'Tap the small "Test the alarm (first time only)" at the bottom of the home screen once. A call comes in 10 seconds, just to check it works on your phone. Not needed every day. Today\'s real call is not changed.\n\nAny doubt? Open this guide again from the ? button. About permissions: the 🛡 button.',
  ),
];

class _GuideScreenState extends State<GuideScreen> {
  final _page = PageController();
  int _i = 0;

  bool get t => widget.isTamil;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final last = _i == _steps.length - 1;
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: kBg,
        elevation: 0,
        title: Text(t ? 'எப்படி வேலை செய்கிறது?' : 'How it works',
            style: const TextStyle(color: kGold, fontWeight: FontWeight.bold)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(t ? 'தவிர்' : 'Skip', style: const TextStyle(color: Colors.white54)),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: PageView.builder(
              controller: _page,
              itemCount: _steps.length,
              onPageChanged: (i) => setState(() => _i = i),
              itemBuilder: (_, i) {
                final s = _steps[i];
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
                  child: Column(children: [
                    CircleAvatar(
                      radius: 46,
                      backgroundColor: kCard,
                      child: Icon(s.icon, size: 48, color: kGold),
                    ),
                    const SizedBox(height: 20),
                    Text('${i + 1}. ${t ? s.titleTa : s.titleEn}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white)),
                    const SizedBox(height: 16),
                    Text(t ? s.bodyTa : s.bodyEn,
                        style: const TextStyle(fontSize: 16, color: Colors.white70, height: 1.5)),
                  ]),
                );
              },
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              _steps.length,
              (i) => Container(
                margin: const EdgeInsets.all(4),
                width: i == _i ? 18 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: i == _i ? kGold : Colors.white24,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                style: goldButton().copyWith(
                    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 14))),
                onPressed: () => last
                    ? Navigator.pop(context)
                    : _page.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut),
                child: Text(
                  last ? (t ? 'புரிந்தது, ஆரம்பிப்போம் ✅' : 'Got it, let\'s start ✅') : (t ? 'அடுத்து →' : 'Next →'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
