import 'package:alarm/alarm.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../buddy_api.dart';
import '../buddy_watch.dart';
import '../kinds.dart';
import '../store.dart';

/// Full-screen "your friend has not woken up" alarm on the buddy's phone.
/// Shown over the lock screen while the loud alarm rings.
class BuddyAlertScreen extends StatefulWidget {
  const BuddyAlertScreen(
      {super.key, required this.alert, required this.alarmId, required this.isTamil});
  final BuddyAlert alert;
  final int alarmId;
  final bool isTamil;

  @override
  State<BuddyAlertScreen> createState() => _BuddyAlertScreenState();
}

class _BuddyAlertScreenState extends State<BuddyAlertScreen> {
  String? note;
  bool closing = false;

  bool get t => widget.isTamil;
  BuddyAlert get a => widget.alert;

  @override
  void initState() {
    super.initState();
    _verify();
  }

  /// A pre-armed alarm may ring although the friend just woke up, or their
  /// calls were moved later. Check the server; stay ringing if offline.
  Future<void> _verify() async {
    try {
      final s = await AppStore.load();
      final (serverNow, sessions) = await BuddyApi(s).watchStatus();
      final x = sessions.where((e) => e.code == a.code && e.day == a.day).firstOrNull;
      if (x == null || x.awake) {
        await _close(t ? '✅ ${a.displayName} எழுந்துவிட்டார்' : '✅ ${a.displayName} is awake');
        return;
      }
      if (x.ackedAt != null) {
        // Another companion already pressed "Call now".
        await _close(t
            ? '📞 ${x.ackedBy ?? ''} ஏற்கனவே கால் செய்கிறார்'
            : '📞 ${x.ackedBy ?? 'Another companion'} is already calling');
        return;
      }
      if (x.dueAt.isAfter(serverNow.add(const Duration(seconds: 30)))) {
        // Too early (their calls were moved): re-arm for the right time.
        await Alarm.stop(widget.alarmId);
        await s.setArmedBuddy(s.armedBuddy..remove(a.key));
        await BuddyWatch.checkAndReschedule();
        await _close(null);
        return;
      }
      await s.addShownAlert(a.key);
    } catch (_) {
      // Offline: keep ringing; better a false alarm than a missed Fajr.
    }
  }

  Future<void> _close(String? msg) async {
    if (closing) return;
    closing = true;
    await Alarm.stop(widget.alarmId);
    await clearBuddyNotifications(a.code, a.day);
    if (!mounted) return;
    if (msg != null) {
      setState(() => note = msg);
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _call() async {
    await Alarm.stop(widget.alarmId);
    await clearBuddyNotifications(a.code, a.day);
    final s = await AppStore.load();
    BuddyApi(s).ack(a.code, a.day).catchError((_) {});
    if (a.phone.isNotEmpty) {
      await launchUrl(Uri(scheme: 'tel', path: a.phone), mode: LaunchMode.externalApplication);
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final n = a.displayName;
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF3A0A0A),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 40),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(children: [
                  const Icon(Icons.warning_amber_rounded, size: 90, color: Colors.amberAccent),
                  const SizedBox(height: 16),
                  Text(
                    t
                        ? '$n ${forKind(kindOfDay(a.day), true)} எழவில்லை!'
                        : '$n has not woken up ${forKind(kindOfDay(a.day), false)}!',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    t
                        ? 'எல்லா வேக்-அப் கால்களையும் மிஸ் செய்துவிட்டார். இப்போதே கால் செய்து எழுப்புங்கள்.'
                        : 'They missed all wake-up calls. Call them now and wake them up.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 16, color: Colors.white70),
                  ),
                  if (a.phone.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(a.phone, style: const TextStyle(fontSize: 20, color: Colors.white)),
                  ],
                  if (note != null) ...[
                    const SizedBox(height: 16),
                    Text(note!, textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 16, color: Colors.amberAccent)),
                  ],
                ]),
                Column(children: [
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _call,
                      icon: const Icon(Icons.call, size: 30),
                      label: Text(
                        a.phone.isEmpty
                            ? (t ? 'நான் எழுப்புகிறேன் (contacts-ல் கால்)' : 'I will wake them (call from contacts)')
                            : (t ? '$n-க்கு இப்போதே கால் செய்' : 'Call $n now'),
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () => _close(null),
                    child: Text(
                      t ? 'அலாரத்தை நிறுத்து (என்னால் முடியாது)' : 'Stop alarm (I can\'t call)',
                      style: const TextStyle(color: Colors.white60),
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
