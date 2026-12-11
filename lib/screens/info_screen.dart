import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../health.dart';
import 'ui.dart';

/// "Permissions & safety": what each permission is for, how to turn it on,
/// and why the app is safe. Has its own EN / தமிழ் switch so a user can read
/// it in either language.
class InfoScreen extends StatefulWidget {
  const InfoScreen({super.key, required this.isTamil});
  final bool isTamil;

  @override
  State<InfoScreen> createState() => _InfoScreenState();
}

class _Perm {
  const _Perm(this.id, this.icon, this.titleTa, this.titleEn, this.whyTa,
      this.whyEn, this.howTa, this.howEn);
  final String id;
  final IconData icon;
  final String titleTa, titleEn, whyTa, whyEn, howTa, howEn;
}

const _perms = [
  _Perm(
    'notifications',
    Icons.notifications_active,
    'நோட்டிஃபிகேஷன்',
    'Notifications',
    'ஃபஜர் கால் திரையும், தோழர் அலர்ட்டும் இதன் மூலம் தான் வரும். விளம்பரம் எதுவும் அனுப்பமாட்டோம்.',
    'The Fajr call screen and companion alerts come through this. We never send ads.',
    'கேட்கும்போது "Allow / அனுமதி" அழுத்துங்கள்.\nதவறினால்: Settings → Apps → Ezy Fajrcall → Notifications → ON.',
    'Tap "Allow" when asked.\nMissed it? Settings → Apps → Ezy Fajrcall → Notifications → ON.',
  ),
  _Perm(
    'exact',
    Icons.alarm_on,
    'அலாரம் & நினைவூட்டல் (சரியான நேரம்)',
    'Alarms & reminders (exact time)',
    'சரியாக ஃபஜர் நேரத்தில் (ஒரு நிமிடம் கூட தாமதம் இல்லாமல்) கால் அடிக்க.',
    'So the call rings exactly at Fajr time, not minutes late.',
    'Settings → Apps → Ezy Fajrcall → "Alarms & reminders" → Allow.',
    'Settings → Apps → Ezy Fajrcall → "Alarms & reminders" → Allow.',
  ),
  _Perm(
    'fullscreen',
    Icons.fullscreen,
    'முழு திரை கால் (லாக் ஸ்க்ரீன்)',
    'Full-screen call (lock screen)',
    'ஃபோன் லாக் ஆகி இருந்தாலும், ஸ்க்ரீன் ஆஃப் ஆக இருந்தாலும் கால் திரை வர.',
    'So the call screen shows even when the phone is locked or the screen is off.',
    'Android 14+: Settings → Apps → Ezy Fajrcall → "Full screen notifications" / "Full screen intents" → ON.',
    'Android 14+: Settings → Apps → Ezy Fajrcall → "Full screen notifications" / "Full screen intents" → ON.',
  ),
  _Perm(
    'battery',
    Icons.battery_charging_full,
    'பேட்டரி: Unrestricted',
    'Battery: Unrestricted',
    'ஃபோன் இரவில் தூங்கும்போது (Doze) ஆப்பை நிறுத்தாமல் இருக்க. ஆப் பின்னணியில் ஓடிக்கொண்டே இருக்காது – அலாரம் நேரத்தில் மட்டும் எழும். பேட்டரி செலவு மிகக் குறைவு.',
    'So the phone does not stop the app while it sleeps at night (Doze). The app does not keep running – it only wakes at alarm time. Battery use is tiny.',
    'கேட்கும்போது "Allow" அழுத்துங்கள்.\nஅல்லது: Settings → Apps → Ezy Fajrcall → Battery → "Unrestricted" / "No restrictions".',
    'Tap "Allow" when asked.\nOr: Settings → Apps → Ezy Fajrcall → Battery → "Unrestricted" / "No restrictions".',
  ),
  _Perm(
    'autostart',
    Icons.restart_alt,
    'Autostart / பின்னணியில் இயங்க',
    'Autostart / background activity',
    'Xiaomi, Redmi, Oppo, Vivo, Realme, Samsung போன்ற ஃபோன்கள் ஆப்பை தானாக நிறுத்திவிடும். இதை ON செய்தால் தான் தினமும் கால் வரும்.',
    'Xiaomi, Redmi, Oppo, Vivo, Realme, Samsung and similar phones stop apps by themselves. Turn this on so the call comes every day.',
    '• Xiaomi / Redmi / POCO: Settings → Apps → Manage apps → Ezy Fajrcall → Autostart ON, Battery saver → "No restrictions".\n'
        '• Oppo / Realme: Settings → Apps → Ezy Fajrcall → "Allow auto launch" + "Allow background activity" ON.\n'
        '• Vivo / iQOO: Settings → Battery → Background power → Ezy Fajrcall → Allow; i Manager → Autostart ON.\n'
        '• Samsung: Settings → Apps → Ezy Fajrcall → Battery → Unrestricted; Battery → Background limits → "Never sleeping apps" → add Ezy Fajrcall.\n'
        '• OnePlus: Settings → Apps → Ezy Fajrcall → Battery → "Don\'t optimise" / Allow background.\n\n'
        'பிறகு ஆப்பில் "ON செய்துவிட்டேன்" ✔ போடுங்கள்.',
    '• Xiaomi / Redmi / POCO: Settings → Apps → Manage apps → Ezy Fajrcall → Autostart ON, Battery saver → "No restrictions".\n'
        '• Oppo / Realme: Settings → Apps → Ezy Fajrcall → "Allow auto launch" + "Allow background activity" ON.\n'
        '• Vivo / iQOO: Settings → Battery → Background power → Ezy Fajrcall → Allow; i Manager → Autostart ON.\n'
        '• Samsung: Settings → Apps → Ezy Fajrcall → Battery → Unrestricted; Battery → Background limits → "Never sleeping apps" → add Ezy Fajrcall.\n'
        '• OnePlus: Settings → Apps → Ezy Fajrcall → Battery → "Don\'t optimise" / Allow background.\n\n'
        'Then tick "I turned it on" in the app.',
  ),
  _Perm(
    'location',
    Icons.my_location,
    'இடம் (GPS) – ஒரு முறை மட்டும்',
    'Location (GPS) – only once',
    'உங்கள் ஊரின் ஃபஜர் நேரத்தை கணக்கிட மட்டும். "GPS" அழுத்தும்போது ஒரு முறை எடுக்கும். உங்கள் இடம் எங்கும் அனுப்பப்படாது, ஃபோனிலேயே இருக்கும்.',
    'Only to calculate Fajr time for your town. It is read once when you tap "GPS". Your location is never sent anywhere; it stays on your phone.',
    '"Detect my location" அழுத்தி "While using the app / ஆப் பயன்படுத்தும்போது மட்டும்" தேர்வு செய்யுங்கள்.',
    'Tap "Detect my location" and choose "While using the app".',
  ),
  _Perm(
    'internet',
    Icons.wifi,
    'இன்டர்நெட்',
    'Internet',
    'தோழர் அலர்ட் (நீங்கள் எழவில்லை என்று உங்கள் தோழருக்கு தெரிவிக்க) மற்றும் புதிய அப்டேட் பார்க்க மட்டும். ஃபஜர் கால் இன்டர்நெட் இல்லாமலும் அடிக்கும்.',
    'Only for companion alerts (to tell your companion you did not wake up) and to check for updates. The Fajr call itself rings without internet.',
    'தனியாக அனுமதி தேவையில்லை.',
    'No separate permission needed.',
  ),
];

class _InfoScreenState extends State<InfoScreen> {
  late bool t = widget.isTamil;
  Map<String, bool> _ok = {};

  @override
  void initState() {
    super.initState();
    Health.check().then((h) {
      if (mounted) setState(() => _ok = {for (final i in h) i.id: i.ok});
    });
  }

  Widget _para(String s) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(s, style: const TextStyle(color: Colors.white70, fontSize: 14, height: 1.45)),
      );

  Widget _safeLine(IconData icon, String text, {Color color = const Color(0xFF10B981)}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 14, height: 1.35))),
        ]),
      );

  Widget _permTile(_Perm p) {
    final ok = _ok[p.id];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(14)),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          leading: Icon(p.icon, color: kGold),
          title: Text(t ? p.titleTa : p.titleEn,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
          subtitle: ok == null
              ? null
              : Text(
                  ok ? (t ? '✅ அனுமதிக்கப்பட்டது' : '✅ Allowed') : (t ? '⛔ இன்னும் இல்லை' : '⛔ Not yet'),
                  style: TextStyle(fontSize: 12, color: ok ? const Color(0xFF10B981) : Colors.redAccent),
                ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t ? 'ஏன் தேவை?' : 'Why?', style: const TextStyle(color: kGold, fontWeight: FontWeight.bold)),
            _para(t ? p.whyTa : p.whyEn),
            Text(t ? 'எப்படி ON செய்வது?' : 'How to turn it on?',
                style: const TextStyle(color: kGold, fontWeight: FontWeight.bold)),
            _para(t ? p.howTa : p.howEn),
            if (ok == false)
              Align(
                alignment: Alignment.centerRight,
                child: ElevatedButton(
                  style: goldButton(),
                  onPressed: () async {
                    await Health.fix(p.id);
                    final h = await Health.check();
                    if (mounted) setState(() => _ok = {for (final i in h) i.id: i.ok});
                  },
                  child: Text(t ? 'இப்போதே ON செய்' : 'Turn on now'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: kBg,
        title: Text(t ? 'அனுமதிகள் & பாதுகாப்பு' : 'Permissions & safety',
            style: const TextStyle(color: kGold, fontWeight: FontWeight.bold)),
        actions: [
          TextButton(
            onPressed: () => setState(() => t = !t),
            child: Text(t ? 'English' : 'தமிழ்', style: const TextStyle(color: kGold)),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            sectionCard(
              title: t ? '🛡 இந்த ஆப் பாதுகாப்பானதா?' : '🛡 Is this app safe?',
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _safeLine(Icons.check_circle, t ? 'வைரஸ், விளம்பரம், மறைமுக கட்டணம் எதுவும் இல்லை. 100% இலவசம்.' : 'No virus, no ads, no hidden charges. 100% free.'),
                _safeLine(Icons.check_circle, t ? 'உங்கள் Contacts, SMS, புகைப்படம், கேமரா, மைக், ஃபைல்கள் எதையும் இந்த ஆப் பார்க்காது / கேட்காது.' : 'The app never reads or asks for your contacts, SMS, photos, camera, microphone or files.'),
                _safeLine(Icons.check_circle, t ? 'ஒவ்வொரு அனுமதியும் அலாரம் சரியாக அடிக்க மட்டுமே. கீழே ஒவ்வொன்றும் ஏன் என்று விளக்கம் உள்ளது.' : 'Every permission is only so the alarm rings on time. Each one is explained below.'),
                _safeLine(Icons.check_circle, t ? 'EzyLink (இந்தியா) உருவாக்கியது, எங்கள் சொந்த டிஜிட்டல் கையொப்பத்துடன் (signed) வருகிறது.' : 'Made by EzyLink (India) and signed with our own digital signature.'),
                _safeLine(Icons.info_outline,
                    t
                        ? 'இப்போது Play Store-ல் இல்லாததால், இன்ஸ்டால் செய்யும்போது Android "Unknown app" / Play Protect எச்சரிக்கை காட்டலாம். இது Play Store-க்கு வெளியே உள்ள எல்லா ஆப்புக்கும் வரும் பொதுவான செய்தி. "More details → Install anyway" அழுத்தலாம்.'
                        : 'Because it is not on the Play Store yet, Android may show an "Unknown app" / Play Protect warning while installing. Every app from outside the Play Store gets this message. Tap "More details → Install anyway".',
                    color: kGold),
              ]),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                t ? 'ஒவ்வொரு அனுமதியும் – ஏன், எப்படி (தொட்டு திறக்கவும்)' : 'Each permission – why and how (tap to open)',
                style: const TextStyle(color: kGold, fontWeight: FontWeight.bold),
              ),
            ),
            ..._perms.map(_permTile),
            const SizedBox(height: 4),
            sectionCard(
              title: t ? '🔒 உங்கள் தகவல்' : '🔒 Your data',
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _para(t
                    ? 'தோழர் வசதிக்காக மட்டும் உங்கள் பெயர், ஃபோன் நம்பர் (நீங்கள் கொடுத்தால்), அலாரம் நேரம் எங்கள் சர்வரில் சேமிக்கப்படும் – உங்கள் தோழர்களுக்கு மட்டும் தெரியும். யாருக்கும் விற்க மாட்டோம்.'
                    : 'Only for the companion feature, your name, phone number (if you give it) and alarm times are stored on our server – visible only to your companions. We never sell anything.'),
                _para(t
                    ? '⚙️ அமைப்புகள் → "என் தகவல்களை நீக்கு" மூலம் எப்போது வேண்டுமானாலும் முழுவதும் நீக்கலாம்.'
                    : 'Delete it all any time: ⚙️ Settings → "Delete my data".'),
                Wrap(spacing: 8, children: [
                  TextButton.icon(
                    onPressed: () => launchUrl(Uri.parse(kPrivacyUrl), mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.privacy_tip_outlined, size: 18, color: kGold),
                    label: Text(t ? 'தனியுரிமைக் கொள்கை' : 'Privacy policy', style: const TextStyle(color: Colors.white)),
                  ),
                  TextButton.icon(
                    onPressed: openAppSettings,
                    icon: const Icon(Icons.settings_applications, size: 18, color: kGold),
                    label: Text(t ? 'ஃபோன் App Settings திற' : 'Open phone app settings',
                        style: const TextStyle(color: Colors.white)),
                  ),
                ]),
              ]),
            ),
            const SizedBox(height: 12),
            Text(
              t ? 'சந்தேகம் இருந்தால் கீழே உள்ள நம்பருக்கு கால் செய்யுங்கள்.' : 'Any doubt? Call the number below.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
            ezyLinkFooter(),
          ],
        ),
      ),
    );
  }
}
