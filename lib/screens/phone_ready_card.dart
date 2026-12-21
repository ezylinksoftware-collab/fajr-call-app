import 'package:flutter/material.dart';

import '../health.dart';
import 'ui.dart';

/// "Phone ready" card: every permission the call needs, with Fix buttons.
/// Home shows it only while something is missing; Settings always.
class PhoneReadyCard extends StatelessWidget {
  const PhoneReadyCard({
    super.key,
    required this.health,
    required this.isTamil,
    required this.onFix,
    required this.onOpenSetup,
    required this.onOpenInfo,
  });

  final List<HealthItem> health;
  final bool isTamil;
  final Future<void> Function(String id) onFix;
  final Future<void> Function() onOpenSetup;
  final Future<void> Function() onOpenInfo;

  bool get allOk => health.isNotEmpty && health.every((h) => h.ok);

  @override
  Widget build(BuildContext context) {
    final t = isTamil;
    if (health.isEmpty) return const SizedBox.shrink();
    final ok = allOk;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: ok ? kCard : const Color(0xFF4A0F0F),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ok ? const Color(0xFF10B981) : Colors.redAccent, width: ok ? 1 : 2),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          ok
              ? (t ? '✅ ஃபோன் தயார் – ஸ்க்ரீன் ஆஃப், லாக், சைலண்டிலும் அடிக்கும்' : '✅ Phone ready – rings even when locked, screen off or silent')
              : (t ? '⛔ அனுமதி இல்லை! இது இல்லாமல் ஆப் வேலை செய்யாது' : '⛔ Permission missing! The app will NOT work without it'),
          style: TextStyle(fontWeight: FontWeight.bold, color: ok ? const Color(0xFF10B981) : Colors.redAccent),
        ),
        const SizedBox(height: 6),
        ...health.map((h) => Row(children: [
              Icon(h.ok ? Icons.check_circle : Icons.error,
                  size: 18, color: h.ok ? const Color(0xFF10B981) : Colors.redAccent),
              const SizedBox(width: 8),
              Expanded(child: Text(healthLabel(h.id, t), style: const TextStyle(fontSize: 13))),
              if (!h.ok)
                TextButton(
                  onPressed: () => h.id == 'autostart' ? onOpenSetup() : onFix(h.id),
                  child: Text(t ? 'சரி செய்' : 'Fix', style: const TextStyle(color: kGold)),
                ),
            ])),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: onOpenInfo,
            icon: const Icon(Icons.info_outline, size: 16, color: Colors.white54),
            label: Text(t ? 'இந்த அனுமதிகள் ஏன்? பாதுகாப்பானதா?' : 'Why these permissions? Is it safe?',
                style: const TextStyle(color: Colors.white54, fontSize: 12)),
          ),
        ),
        if (!ok) ...[
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: onOpenSetup,
              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
              icon: const Icon(Icons.build),
              label: Text(t ? 'இப்போதே சரி செய்' : 'Fix now'),
            ),
          ),
        ],
      ]),
    );
  }
}
