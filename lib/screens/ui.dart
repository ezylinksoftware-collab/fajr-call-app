import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';

const kGold = Color(0xFFD4AF37);
const kCard = Color(0xFF0D2B22);
const kBg = Color(0xFF061A14);

Widget sectionCard({required String title, required Widget child}) {
  return Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(16)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold, color: kGold)),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
}

InputDecoration inputDeco(String hint) => InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: kBg,
      isDense: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
    );

ButtonStyle goldButton() => ElevatedButton.styleFrom(
      backgroundColor: kGold,
      foregroundColor: kBg,
    );

String formatTime(DateTime? dt) {
  if (dt == null) return '--:--';
  final h = dt.hour > 12 ? dt.hour - 12 : (dt.hour == 0 ? 12 : dt.hour);
  final m = dt.minute.toString().padLeft(2, '0');
  return '$h:$m ${dt.hour >= 12 ? 'PM' : 'AM'}';
}

/// "Powered by EzyLink" with a tap-to-call number.
Widget ezyLinkFooter() {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: InkWell(
      onTap: () => launchUrl(Uri(scheme: 'tel', path: kEzyLinkPhone),
          mode: LaunchMode.externalApplication),
      child: const Column(children: [
        Text('Powered by EzyLink',
            style: TextStyle(color: kGold, fontWeight: FontWeight.bold, fontSize: 13)),
        SizedBox(height: 2),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.call, size: 14, color: Colors.white54),
          SizedBox(width: 4),
          Text(kEzyLinkPhoneLabel, style: TextStyle(color: Colors.white54, fontSize: 12)),
        ]),
        SizedBox(height: 4),
        Text('Ezy Fajrcall v$kAppVersion',
            style: TextStyle(color: Colors.white38, fontSize: 11)),
      ]),
    ),
  );
}

/// Shared labels for the phone-readiness items.
String healthLabel(String id, bool t) {
  switch (id) {
    case 'notifications':
      return t ? 'நோட்டிஃபிகேஷன் அனுமதி' : 'Notifications allowed';
    case 'exact':
      return t ? 'சரியான நேர அலாரம் அனுமதி' : 'Exact alarm allowed';
    case 'fullscreen':
      return t ? 'லாக் ஸ்க்ரீனில் முழு திரை கால்' : 'Full-screen call on lock screen';
    case 'battery':
      return t ? 'பேட்டரி கட்டுப்பாடு இல்லை (Unrestricted)' : 'Battery: unrestricted';
    case 'autostart':
      return t ? 'Autostart / பின்னணியில் இயங்க அனுமதி' : 'Autostart / run in background';
  }
  return id;
}

/// Why each item matters, in one line.
String healthWhy(String id, bool t) {
  switch (id) {
    case 'notifications':
      return t ? 'இல்லையென்றால் கால் திரை வராது.' : 'Without it the call screen cannot show.';
    case 'exact':
      return t ? 'இல்லையென்றால் சரியான நேரத்தில் அடிக்காது.' : 'Without it the call may ring late.';
    case 'fullscreen':
      return t ? 'லாக் ஆன ஃபோனில் கால் திரை வர.' : 'Shows the call over the lock screen.';
    case 'battery':
      return t ? 'ஃபோன் தூங்கும்போதும் ஆப் இயங்க.' : 'Keeps the app alive while the phone sleeps.';
    case 'autostart':
      return t
          ? 'திறக்கும் பக்கத்தில் Ezy Fajrcall-ஐ ON செய்து, திரும்பி வந்து ✔ போடுங்கள்.'
          : 'Turn Ezy Fajrcall ON on the page that opens, then come back and tick it.';
  }
  return '';
}

/// Small "EN | தமிழ்" switch for an app bar. Takes almost no room.
class LangToggle extends StatelessWidget {
  const LangToggle({super.key, required this.isTamil, required this.onChanged});
  final bool isTamil;
  final ValueChanged<bool> onChanged;

  Widget _seg(String label, bool selected, bool tamil) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: selected ? null : () => onChanged(tamil),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: selected ? kGold : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: selected ? kBg : Colors.white70)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Language / மொழி',
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 14),
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: kGold.withValues(alpha: 0.6)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _seg('EN', !isTamil, false),
          _seg('தமிழ்', isTamil, true),
        ]),
      ),
    );
  }
}
