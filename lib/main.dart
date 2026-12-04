import 'dart:async';

import 'package:alarm/alarm.dart';
import 'package:alarm/utils/alarm_set.dart';
import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:flutter/material.dart';

import 'buddy_watch.dart';
import 'config.dart';
import 'push.dart';
import 'scheduler.dart';
import 'screens/buddy_alert_screen.dart';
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
      builder: (_) => IncomingCallScreen(alarmId: alarm.id, info: info, isTamil: store.isTamil),
    ));
    _showingAlarmId = null;
    final fresh = await AppStore.load();
    await homeKey.currentState?.reload();
    final ctx = navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    final t = fresh.isTamil;
    String? msg;
    if (outcome == CallOutcome.awake && isTestDay(info.day)) {
      msg = t ? 'டெஸ்ட் முடிந்தது ✅ நண்பர்களுக்கு அலர்ட் போகாது.' : 'Test finished ✅ Buddies will not be alerted.';
    } else if (outcome == CallOutcome.awake) {
      msg = t ? 'மாஷா அல்லாஹ்! தொடர் சாதனை: ${fresh.streak} நாட்கள்' : 'Masha Allah! Fajr streak: ${fresh.streak} days';
    } else if (outcome == CallOutcome.notFinished && info.isFinal) {
      msg = info.finalRound < kFinalRounds
          ? (t ? 'நண்பர்கள் அலர்ட் செய்யப்பட்டனர். $kRetryGapMinutes நிமிடத்தில் மீண்டும் அடிக்கும்' : 'Buddies alerted. Ringing again in $kRetryGapMinutes minutes')
          : null;
    } else if (outcome == CallOutcome.notFinished) {
      msg = info.attempt < info.total
          ? (t ? '$kRetryGapMinutes நிமிடத்தில் மீண்டும் அழைக்கும்' : 'Calling again in $kRetryGapMinutes minutes')
          : (t ? 'நண்பர்களுக்கு அலர்ட் அனுப்பப்படுகிறது' : 'Alerting your buddies');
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
    await showDialog<void>(
      context: ctx,
      builder: (c) => AlertDialog(
        backgroundColor: kCard,
        title: Text(t ? 'முழு டெஸ்ட் ஆரம்பம்' : 'Full test started'),
        content: Text(t
            ? '10 வினாடியில் கால் வரும். நிஜ ஃபஜர் மாதிரியே:\n\n• கட் செய்தால் அல்லது முழுசா கேட்காமல் நிறுத்தினால் 2 நிமிடத்தில் மீண்டும் வரும்.\n• எடுக்காமல் விட்டால் 1 நிமிடம் அடித்து, 2 நிமிடம் கழித்து மீண்டும் வரும்.\n• $n கால்களும் மிஸ் ஆனால்: 1வது நண்பர் ஃபோனில் லவுட் அலாரம் அடிக்கும் (ஆப் மூடியிருந்தாலும்). 5 நிமிடத்தில் நீங்கள் எழவில்லை என்றால் 2வது நண்பர், பிறகு 3வது நண்பர்.\n• உங்கள் ஃபோனும் லவுடா அடித்துக்கொண்டே இருக்கும்.\n\nநண்பர் ஃபோனில் இன்டர்நெட் ஆன் இருக்க வேண்டும். ஃபோனை லாக் செய்தும் டெஸ்ட் செய்யலாம். இன்றைய நிஜ ஃபஜர் கால் மாறாது.'
            : 'The call rings in 10 seconds and then works exactly like a real Fajr morning:\n\n• Cut it, or stop before the message ends, and it calls again in 2 minutes.\n• Ignore it and it rings for 1 minute, then again 2 minutes later.\n• After all $n calls are missed, buddy 1 gets a loud alarm (even with their app closed). If you are still not awake 5 minutes later, buddy 2, then buddy 3.\n• Your own phone keeps ringing loudly too.\n\nBuddy phones need internet on. You can lock your phone to test that too. Today\'s real Fajr call is not changed.'),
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
