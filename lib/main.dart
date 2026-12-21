import 'dart:async';

import 'package:alarm/alarm.dart';
import 'package:alarm/utils/alarm_set.dart';
import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:flutter/material.dart';

import 'buddy_watch.dart';
import 'config.dart';
import 'push.dart';
import 'kinds.dart';
import 'scheduler.dart';
import 'screens/buddy_alert_screen.dart';
import 'screens/dua_dialog.dart';
import 'screens/home_screen.dart';
import 'screens/incoming_call_screen.dart';
import 'screens/setup_screen.dart';
import 'screens/ui.dart';
import 'store.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<HomeScreenState> homeKey = GlobalKey<HomeScreenState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Alarm.init();
  await AndroidAlarmManager.initialize();
  await initNotifications();
  final store = await AppStore.load();
  runApp(FajrCallApp(store: store));
  unawaited(_startup());
}

/// Work that must not delay the first frame (the ring screen must show fast).
Future<void> _startup() async {
  unawaited(Push.init());
  try {
    final ringing = await Alarm.isRinging();
    if (!ringing) await FajrScheduler.refresh(); // keep 14 days armed
    await FajrScheduler.flushPending();
    await startBackgroundJobs();
    await BuddyWatch.checkAndReschedule();
  } catch (e) {
    debugPrint('startup sync failed: $e');
  }
}

class FajrCallApp extends StatefulWidget {
  const FajrCallApp({super.key, required this.store});
  final AppStore store;

  @override
  State<FajrCallApp> createState() => _FajrCallAppState();
}

class _FajrCallAppState extends State<FajrCallApp> {
  StreamSubscription<AlarmSet>? _ringSub;
  int? _showingAlarmId;

  @override
  void initState() {
    super.initState();
    // BehaviorSubject: also fires right away if the app was opened by the
    // full-screen alarm (screen off / locked / app closed).
    _ringSub = Alarm.ringing.listen((set) {
      if (set.alarms.isEmpty) return;
      final alarm = set.alarms.first;
      if (_showingAlarmId == alarm.id) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => isBuddyAlarmId(alarm.id)
          ? _openBuddyAlarm(alarm)
          : _openRealCall(alarm));
    });
    if (!widget.store.setupDone) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openSetup());
    }
  }

  Future<void> _openSetup() async {
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    await nav.push(MaterialPageRoute<bool>(builder: (_) => const SetupScreen()));
    await homeKey.currentState?.reload();
  }

  /// A friend did not wake up: loud full-screen alarm with "Call now".
  Future<void> _openBuddyAlarm(AlarmSettings alarm) async {
    if (_showingAlarmId == alarm.id) return;
    final nav = navigatorKey.currentState;
    final a = BuddyAlert.fromAlarm(alarm);
    if (nav == null || a == null) return;
    final store = await AppStore.load();
    await homeKey.currentState?.stopPreview();
    _showingAlarmId = alarm.id;
    await nav.push(MaterialPageRoute<void>(
      builder: (_) => BuddyAlertScreen(alert: a, alarmId: alarm.id, isTamil: store.isTamil),
    ));
    _showingAlarmId = null;
  }

  @override
  void dispose() {
    _ringSub?.cancel();
    super.dispose();
  }

  Future<void> _openRealCall(AlarmSettings alarm) async {
    if (_showingAlarmId == alarm.id) return;
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    final info = AttemptInfo.fromAlarm(alarm) ?? AttemptInfo(dayKey(DateTime.now()), 1, 1);
    final store = await AppStore.load();
    if (!store.masterOn) {
      // Master switch is off: never ring.
      await Alarm.stop(alarm.id);
      return;
    }
    await homeKey.currentState?.stopPreview();
    _showingAlarmId = alarm.id;
    final outcome = await nav.push<CallOutcome>(MaterialPageRoute(
      builder: (_) => IncomingCallScreen(
          alarmId: alarm.id,
          info: info,
          isTamil: store.isTamil,
          companions: store.companionsForDay(info.day)),
    ));
    _showingAlarmId = null;
    final fresh = await AppStore.load();
    await homeKey.currentState?.reload();
    final ctx = navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    final t = fresh.isTamil;
    String? msg;
    if (outcome == CallOutcome.awake) {
      final kind = kindOfDay(info.day);
      final headline = isTestDay(info.day)
          ? (t ? 'டெஸ்ட் முடிந்தது ✅ தோழர்களுக்கு அலர்ட் போகாது.' : 'Test finished ✅ Companions will not be alerted.')
          : kind == WakeKind.fajr
              ? (t ? 'மாஷா அல்லாஹ்! ஃபஜர் தொடர் சாதனை: ${fresh.streak} நாட்கள்' : 'Masha Allah! Fajr streak: ${fresh.streak} days')
              : (t ? 'மாஷா அல்லாஹ்! ${forKind(kind, true)} எழுந்துவிட்டீர்கள் ✅' : 'Masha Allah! You are up ${forKind(kind, false)} ✅');
      await showWakeDua(ctx, t, headline);
      return;
    } else if (outcome == CallOutcome.notFinished && info.isFinal) {
      final again = t ? '$kRetryGapMinutes நிமிடத்தில் மீண்டும் அடிக்கும்' : 'Ringing again in $kRetryGapMinutes minutes';
      msg = info.finalRound < kFinalRounds
          ? (fresh.companionsForDay(info.day)
              ? (t ? 'தோழர்கள் அலர்ட் செய்யப்பட்டனர். $again' : 'Companions alerted. $again')
              : again)
          : null;
    } else if (outcome == CallOutcome.notFinished) {
      msg = info.attempt < info.total || !fresh.companionsForDay(info.day)
          ? (t ? '$kRetryGapMinutes நிமிடத்தில் மீண்டும் அழைக்கும்' : 'Calling again in $kRetryGapMinutes minutes')
          : (t ? 'தோழர்களுக்கு அலர்ட் அனுப்பப்படுகிறது' : 'Alerting your companions');
    }
    if (msg != null) {
      ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(msg), backgroundColor: kCard));
    }
  }

  /// Full test: the real call cycle (retries + buddy alert), starting in
  /// 10 seconds, without touching today's real call or the streak.
  Future<void> _openTestCall() async {
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;
    final store = await AppStore.load();
    final t = store.isTamil;
    final ok = await FajrScheduler.startTestCycle();
    if (!ctx.mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
        backgroundColor: kCard,
        content: Text(t ? 'முதலில் மெயின் சுவிட்சை ON செய்யுங்கள்.' : 'Turn the main switch ON first.'),
      ));
      return;
    }
    final n = store.attempts;
    final messenger = ScaffoldMessenger.of(ctx);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 8),
      backgroundColor: const Color(0xFF0F3D2E),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: kGold, width: 1.2),
      ),
      content: Row(children: [
        const Icon(Icons.check_circle_rounded, color: kGold, size: 28),
        const SizedBox(width: 12),
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t ? 'டெஸ்ட் கால் ஆரம்பமானது ✅' : 'Test call started ✅',
                style: const TextStyle(color: kGold, fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 2),
            Text(t ? '10 விநாடியில் கால் வரும்.' : 'The call rings in 10 seconds.',
                style: const TextStyle(color: Colors.white, fontSize: 13)),
          ]),
        ),
      ]),
      action: SnackBarAction(
        label: t ? 'விவரம்' : 'Details',
        textColor: kGold,
        onPressed: () => _showTestDetails(ctx, t, n),
      ),
    ));
  }

  void _showTestDetails(BuildContext ctx, bool t, int n) {
    if (!ctx.mounted) return;
    showDialog<void>(
      context: ctx,
      builder: (c) => AlertDialog(
        backgroundColor: kCard,
        title: Text(t ? 'டெஸ்ட் கால் ஆரம்பமானது' : 'Test call started'),
        content: Text(t
            ? 'நிஜ ஃபஜர் மாதிரியே:\n\n• கட் செய்தால் அல்லது முழுசா கேட்காமல் நிறுத்தினால் 2 நிமிடத்தில் மீண்டும் வரும்.\n• எடுக்காமல் விட்டால் 1 நிமிடம் அடித்து, 2 நிமிடம் கழித்து மீண்டும் வரும்.\n• $n கால்களும் மிஸ் ஆனால்: 1வது தோழர் ஃபோனில் லவுட் அலாரம் அடிக்கும் (ஆப் மூடியிருந்தாலும்). 2 நிமிடத்தில் அவர் "இப்போதே கால் செய்" அழுத்தவில்லை என்றால் 2வது தோழர், பிறகு 3வது தோழர். ஒருவர் அழுத்தினால் மற்றவர்களுக்கு அலர்ட் போகாது.\n• உங்கள் ஃபோன் அதன் பிறகு சைலண்ட் ஆகிவிடும்.\n\nதோழர் ஃபோனில் இன்டர்நெட் ஆன் இருக்க வேண்டும். இன்றைய நிஜ ஃபஜர் கால் மாறாது.'
            : 'It works exactly like a real Fajr morning:\n\n• Cut it, or stop before the message ends, and it calls again in 2 minutes.\n• Ignore it and it rings for 1 minute, then again 2 minutes later.\n• After all $n calls are missed, companion 1 gets a loud alarm (even with their app closed). If companion 1 does not press "Call now" within 2 minutes, companion 2, then companion 3. Once one presses it, the others are not alerted.\n• Your own phone then goes silent.\n\nCompanion phones need internet on. Today\'s real Fajr call is not changed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(t ? 'சரி' : 'OK')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      title: 'Ezy Fajrcall',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: kBg,
        colorScheme: const ColorScheme.dark(primary: kGold, secondary: Color(0xFF10B981), surface: kCard),
      ),
      home: HomeScreen(key: homeKey, store: widget.store, onTestCall: _openTestCall),
    );
  }
}
