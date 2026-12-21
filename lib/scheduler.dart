import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:adhan/adhan.dart';
import 'package:alarm/alarm.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'buddy_api.dart';
import 'config.dart';
import 'kinds.dart';
import 'store.dart';

int dayKey(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

/// Test cycles use fake "days" from 30000000 up, so they never touch a real
/// Fajr day, the streak, or real alarm ids (their last two digits are 50).
bool isTestDay(int day) => day >= 30000000 && day < 40000000;

/// Alarm id for one attempt of one day: slot * 10000000 + yymmdd * 10 +
/// attempt, where slot is 0 Fajr, 1 test, 2 Sahar, 3 Tahajjud (1..5 calls,
/// so never more than 8). Always below the companion ids (100000000+).
int alarmIdFor(int day, int attempt) =>
    idSlotOfDay(day) * 10000000 + (day % 1000000) * 10 + attempt;

/// What a ringing alarm is about. Stored as JSON in the alarm payload.
class AttemptInfo {
  AttemptInfo(this.day, this.attempt, this.total);
  final int day;
  final int attempt;
  final int total;

  /// After the last call is missed: buddies are being alerted and the
  /// user's own phone keeps ringing (loud) for [kFinalRounds] more rounds.
  bool get isFinal => attempt > total;
  int get finalRound => attempt - total;

  String toPayload() =>
      jsonEncode({'day': day, 'attempt': attempt, 'total': total});

  static AttemptInfo? fromAlarm(AlarmSettings a) {
    try {
      final m = jsonDecode(a.payload ?? '') as Map<String, dynamic>;
      return AttemptInfo(m['day'] as int, m['attempt'] as int, m['total'] as int);
    } catch (_) {
      return null;
    }
  }
}

/// Offline Fajr calculation (Karachi method, Shafi), as before.
DateTime fajrOn(DateTime date, double lat, double lng) {
  final params = CalculationMethod.karachi.getParameters()
    ..madhab = Madhab.shafi;
  return PrayerTimes(Coordinates(lat, lng), DateComponents.from(date), params)
      .fajr;
}

/// When the first call of that date rings, after the user's offsets.
DateTime firstRingOn(DateTime date, AppStore s) =>
    fajrOn(date, s.lat, s.lng).add(Duration(minutes: s.callOffset));

/// GPS Fajr time (no offset) of the morning of the next call.
DateTime nextGpsFajr(AppStore s) {
  final n = nextFirstRing(s);
  return fajrOn(DateTime(n.year, n.month, n.day), s.lat, s.lng);
}

/// First ring of an alarm type on that date (Sahar / Tahajjud: the user's time).
DateTime firstRingFor(WakeKind k, DateTime date, AppStore s) {
  if (k == WakeKind.fajr) return firstRingOn(date, s);
  final m = s.kindMinutes(k);
  return DateTime(date.year, date.month, date.day, m ~/ 60, m % 60);
}

/// Next first ring of an alarm type from now.
DateTime nextRingFor(WakeKind k, AppStore s) {
  final now = DateTime.now();
  for (var i = 0; i < 3; i++) {
    final t = firstRingFor(k, DateTime(now.year, now.month, now.day + i), s);
    if (t.isAfter(now)) return t;
  }
  return firstRingFor(k, DateTime(now.year, now.month, now.day + 1), s);
}

/// The next first-ring time from now (for the home screen).
DateTime nextFirstRing(AppStore s) {
  final now = DateTime.now();
  for (var i = 0; i < 3; i++) {
    final t = firstRingOn(DateTime(now.year, now.month, now.day + i), s);
    if (t.isAfter(now)) return t;
  }
  return firstRingOn(DateTime(now.year, now.month, now.day + 1), s);
}

/// Buddies get alerted if the user is not awake by this time.
DateTime alertTimeFor(DateTime lastAttemptStart) =>
    lastAttemptStart.add(const Duration(seconds: kRingSeconds + 60));

Future<bool> assetExists(String path) async {
  try {
    await rootBundle.load(path);
    return true;
  } catch (_) {
    return false;
  }
}

/// Short (60 s) ring file for the chosen ringtone, so every attempt stops by
/// itself and the next attempt rings 2 minutes later even if the app is closed.
/// 'custom' returns the absolute path of the user's own file (if it is
/// still there).
Future<String> ringAssetFor(String key, {String customPath = ''}) async {
  if (key == 'custom' && customPath.isNotEmpty && File(customPath).existsSync()) {
    return customPath;
  }
  const candidates = {
    'adhan_makkah': ['assets/audio/ring_adhan_makkah.mp3', 'assets/audio/adhan_makkah.wav'],
    'heavy': ['assets/audio/ring_heavy.mp3', 'assets/audio/heavy_alarm.wav'],
  };
  for (final c in candidates[key] ?? candidates['adhan_makkah']!) {
    if (await assetExists(c)) return c;
  }
  return 'assets/audio/ring_adhan_makkah.mp3';
}

/// Full-length file used for the ▶ preview and the test call.
Future<String> previewAssetFor(String key) async {
  const candidates = {
    'adhan_makkah': ['assets/audio/adhan_makkah.mp3', 'assets/audio/adhan_makkah.wav'],
    'heavy': ['assets/audio/ring_heavy.mp3', 'assets/audio/heavy_alarm.wav'],
  };
  for (final c in candidates[key] ?? candidates['adhan_makkah']!) {
    if (await assetExists(c)) return c;
  }
  return 'assets/audio/adhan_makkah.wav';
}

AlarmSettings buildAttemptAlarm({
  required AttemptInfo info,
  required DateTime at,
  required String audio,
  required bool isTamil,
  bool companions = true,
}) {
  final retry = info.attempt > 1;
  final fin = info.isFinal;
  final kind = kindOfDay(info.day);
  final title = callTitle(kind, isTamil);
  return AlarmSettings(
    id: alarmIdFor(info.day, info.attempt),
    dateTime: at,
    assetAudioPath: fin ? 'assets/audio/ring_heavy.mp3' : audio,
    loopAudio: false, // 60 s ring, then stops; next attempt is pre-scheduled
    vibrate: true,
    warningNotificationOnKill: false,
    androidFullScreenIntent: true,
    allowAlarmOverlap: true,
    androidStopAlarmOnTermination: false, // swiping the app away must not stop it
    androidStaleAfter: const Duration(minutes: 20),
    androidAlarmClock: true, // exempt from Doze / battery saver
    payload: info.toPayload(),
    volumeSettings: VolumeSettings.fade(
      volume: 1.0,
      fadeDuration: const Duration(seconds: 5),
      volumeEnforced: true,
    ),
    notificationSettings: NotificationSettings(
      title: fin
          ? (companions
              ? (isTamil
                  ? '🚨 தோழர்களுக்கு அலர்ட் போனது! எழுந்திருங்கள்'
                  : '🚨 Your companions were alerted! Wake up')
              : (isTamil
                  ? '🚨 $title – கடைசி அழைப்பு! எழுந்திருங்கள்'
                  : '🚨 $title – last call! Wake up'))
          : isTamil
          ? (retry
              ? '$title – மீண்டும் அழைப்பு (${info.attempt}/${info.total})'
              : '$title (${callTitle(kind, false)})')
          : (retry
              ? '$title – retry ${info.attempt}/${info.total}'
              : title),
      body: fin
          ? (isTamil
              ? 'எழுந்துவிட்டால் தொட்டு முழு செய்தியையும் கேளுங்கள்.'
              : 'Awake? Tap and listen to the full message.')
          : isTamil
          ? '${callTagline(kind, true)}! தொட்டு கால் எடுங்கள்.'
          : '${callTagline(kind, false)}! Tap to answer.',
      androidStopAlarmOnDismiss: false,
    ),
  );
}

/// Arms the final loud rounds on the user's own phone, from [from].
Future<void> _armFinals(int day, int total, DateTime from, bool isTamil,
    {int startRound = 1, bool companions = true}) async {
  for (var r = startRound; r <= kFinalRounds; r++) {
    await Alarm.set(
      alarmSettings: buildAttemptAlarm(
        info: AttemptInfo(day, total + r, total),
        at: from.add(kAttemptSpacing * (r - startRound)),
        audio: 'assets/audio/ring_heavy.mp3',
        isTamil: isTamil,
        companions: companions,
      ),
    );
  }
}

const int _maxAttemptSlot = 8; // 5 calls + 3 final rounds

class FajrScheduler {
  /// Serialises alarm changes so two refreshes never interleave.
  static Future<void> _chain = Future.value();
  static Future<T> _locked<T>(Future<T> Function() f) {
    final next = _chain.then((_) => f());
    _chain = next.then((_) {}, onError: (_) {});
    return next;
  }

  /// Re-arms the next [kDaysAhead] days of calls (or clears everything when the
  /// master switch is off) and syncs the buddy server. Never touches a day
  /// whose first call already started, so a retry in progress is kept.
  static Future<void> refresh() => _locked(_refresh);

  static Future<void> _refresh() async {
    final s = await AppStore.load();
    final existing = await Alarm.getAlarms();

    // Remove alarms from the old app version (fixed ids 101 / 102).
    for (final a in existing.where((a) => a.id == 101 || a.id == 102)) {
      await Alarm.stop(a.id);
    }

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    if (!s.masterOn) {
      // Friends' alarms (ids >= 100000000) are not ours to switch off.
      for (final a in existing.where((a) => a.id != kTestCallId && a.id < 100000000)) {
        await Alarm.stop(a.id);
      }
      await _uploadSchedule(s, dayKey(today), const [], const []);
      return;
    }

    final audio = await ringAssetFor(s.ringtone, customPath: s.customRingPath);
    final awake = s.awakeDays;
    final days = <int>[];
    final alerts = <DateTime>[];
    // Mornings already in progress (first call in the past) whose companions
    // may still be alerted: kept on the server.
    final running = <int, DateTime>{};

    // Alarm types switched off: stop all their calls.
    for (final k in WakeKind.values) {
      if (s.kindOn(k)) continue;
      final slot = idSlotOfDay(dayFor(k, today));
      for (final a in existing.where((a) => a.id < 100000000 && a.id ~/ 10000000 == slot)) {
        await Alarm.stop(a.id);
      }
    }

    final total = s.attempts;
    for (final kind in WakeKind.values.where(s.kindOn)) {
      for (var i = -1; i <= kDaysAhead; i++) {
        final date = DateTime(today.year, today.month, today.day + i);
        final first = firstRingFor(kind, date, s);
        final day = dayFor(kind, date);
        final alertAt = alertTimeFor(first.add(kAttemptSpacing * (total - 1)));
        if (!first.isAfter(now)) {
          // Already started or past: never touch its alarms.
          if (!awake.contains(day) &&
              alertAt.isAfter(now.subtract(const Duration(minutes: 30)))) {
            running[day] = alertAt;
          }
          continue;
        }
        // Clear whatever this day had (attempt count may have changed).
        final base = alarmIdFor(day, 0);
        for (final a in existing) {
          if (a.id ~/ 10 == base ~/ 10) await Alarm.stop(a.id);
        }
        if (awake.contains(day)) continue;
        for (var k = 1; k <= total; k++) {
          await Alarm.set(
            alarmSettings: buildAttemptAlarm(
              info: AttemptInfo(day, k, total),
              at: first.add(kAttemptSpacing * (k - 1)),
              audio: audio,
              isTamil: s.isTamil,
            ),
          );
        }
        final withCompanions = s.companionsForDay(day);
        await _armFinals(day, total, alertAt, s.isTamil, companions: withCompanions);
        // Sahar / Tahajjud without companions: only this phone rings, so the
        // day is not sent to the server and no companion is ever alerted.
        if (!withCompanions) continue;
        days.add(day);
        alerts.add(alertAt);
      }
    }
    // The upload replaces every row from fromDay on (Sahar / Tahajjud / test
    // days are numerically larger), so mornings in progress go with it.
    final fajrDays = days.where((d) => kindOfDay(d) == WakeKind.fajr && !isTestDay(d));
    final fromDay = fajrDays.isEmpty ? dayKey(today) + 1 : fajrDays.first;
    final ta = s.testAlertAt;
    if (s.testDay != 0 && ta != null) running[s.testDay] = ta;
    // Later alert times (after a cut / retry) win over the planned ones.
    running.addAll(s.activeAlerts);
    running.forEach((day, at) {
      if (day < fromDay || days.contains(day) || awake.contains(day)) return;
      if (!at.isAfter(now.subtract(const Duration(minutes: 30)))) return;
      if (!isTestDay(day) && !s.kindOn(kindOfDay(day))) return;
      if (!s.companionsForDay(day)) return;
      days.add(day);
      alerts.add(at);
    });
    await _uploadSchedule(s, fromDay, days, alerts);
  }

  static Future<void> _uploadSchedule(
      AppStore s, int fromDay, List<int> days, List<DateTime> alerts) async {
    try {
      await BuddyApi(s).setSchedule(fromDay, days, alerts);
      await s.setPendingSchedule('');
    } catch (e) {
      debugPrint('schedule upload failed: $e');
      await s.setPendingSchedule(jsonEncode({
        'from': fromDay,
        'days': days,
        'alerts': alerts.map((e) => e.toUtc().toIso8601String()).toList(),
      }));
    }
  }

  /// Full test: rings in 10 seconds and then behaves exactly like a real Fajr
  /// morning (retries, buddy alert after the last miss), but on a test day so
  /// today's real call and the streak are untouched. False if the master
  /// switch is off.
  static Future<bool> startTestCycle() => _locked(() async {
        final s = await AppStore.load();
        if (!s.masterOn) return false;
        if (s.testDay != 0) {
          for (var k = 1; k <= _maxAttemptSlot; k++) {
            await Alarm.stop(alarmIdFor(s.testDay, k));
          }
        }
        final now = DateTime.now();
        final n = (now.millisecondsSinceEpoch ~/ 10000 % 9000) * 100 + 50;
        final day = 30000000 + n;
        final audio = await ringAssetFor(s.ringtone, customPath: s.customRingPath);
        final first = now.add(const Duration(seconds: 10));
        final total = s.attempts;
        for (var k = 1; k <= total; k++) {
          await Alarm.set(
            alarmSettings: buildAttemptAlarm(
              info: AttemptInfo(day, k, total),
              at: first.add(kAttemptSpacing * (k - 1)),
              audio: audio,
              isTamil: s.isTamil,
            ),
          );
        }
        final alertAt = alertTimeFor(first.add(kAttemptSpacing * (total - 1)));
        await _armFinals(day, total, alertAt, s.isTamil);
        await s.setTest(day, alertAt);
        await s.setActiveAlert(day, alertAt);
        unawaited(_updateDay(s, day, alertAt));
        return true;
      });

  /// User cut the call / did not finish listening: ring again after
  /// [delay], and push the remaining attempts after it. On the last attempt
  /// buddies are alerted after [delay] (right away when the call was cut).
  static Future<void> pushRemainingAttempts(AttemptInfo info, Duration delay,
          {bool lastAlertImmediately = true}) =>
      _locked(() => _pushRemaining(info, delay, lastAlertImmediately));

  static Future<void> _pushRemaining(
      AttemptInfo info, Duration delay, bool lastAlertImmediately) async {
    final s = await AppStore.load();
    if (!s.masterOn) return;
    final audio = await ringAssetFor(s.ringtone, customPath: s.customRingPath);
    final now = DateTime.now();
    if (info.isFinal) {
      // Buddies already alerted; keep ringing this phone a few more rounds.
      if (info.finalRound < kFinalRounds) {
        await _armFinals(info.day, info.total, now.add(delay), s.isTamil,
            startRound: info.finalRound + 1, companions: s.companionsForDay(info.day));
      }
      return;
    }
    if (info.attempt >= info.total) {
      // That was the last call: alert buddies, and keep ringing here too.
      final at = lastAlertImmediately ? now : now.add(delay);
      await _armFinals(info.day, info.total,
          at.add(const Duration(seconds: 30)), s.isTamil,
          companions: s.companionsForDay(info.day));
      if (isTestDay(info.day)) await s.setTest(info.day, at);
      await s.setActiveAlert(info.day, at);
      unawaited(_updateDay(s, info.day, at));
      return;
    }
    DateTime last = now;
    for (var k = info.attempt + 1; k <= info.total; k++) {
      last = now.add(delay).add(kAttemptSpacing * (k - info.attempt - 1));
      await Alarm.set(
        alarmSettings: buildAttemptAlarm(
          info: AttemptInfo(info.day, k, info.total),
          at: last,
          audio: audio,
          isTamil: s.isTamil,
        ),
      );
    }
    await _armFinals(info.day, info.total, alertTimeFor(last), s.isTamil,
        companions: s.companionsForDay(info.day));
    if (isTestDay(info.day)) await s.setTest(info.day, alertTimeFor(last));
    await s.setActiveAlert(info.day, alertTimeFor(last));
    unawaited(_updateDay(s, info.day, alertTimeFor(last)));
  }

  static Future<void> _updateDay(AppStore s, int day, DateTime alertAt) async {
    // Sahar / Tahajjud with companions off: nothing goes to the server.
    if (!s.companionsForDay(day)) return;
    try {
      await BuddyApi(s).updateDay(day, alertAt);
    } catch (e) {
      debugPrint('updateDay failed: $e');
    }
  }

  /// User listened to the whole message: stop the rest of today's calls,
  /// count the streak and tell the server (so buddies are NOT alerted).
  static Future<int> markAwake(AttemptInfo info) =>
      _locked(() => _markAwake(info));

  static Future<int> _markAwake(AttemptInfo info) async {
    final s = await AppStore.load();
    for (var k = 1; k <= _maxAttemptSlot; k++) {
      await Alarm.stop(alarmIdFor(info.day, k));
    }
    await s.setActiveAlert(info.day, null);
    if (isTestDay(info.day)) {
      await s.setTest(info.day, null);
    } else if (!s.awakeDays.contains(info.day)) {
      // The streak counts Fajr only, and restarts after a missed morning.
      if (kindOfDay(info.day) == WakeKind.fajr) {
        final d = DateTime(info.day ~/ 10000, info.day ~/ 100 % 100, info.day % 100 - 1);
        final prev = d.year * 10000 + d.month * 100 + d.day;
        final last = s.lastAwakeFajrDay;
        final keep = last == 0 || last >= prev; // 0: old install, keep count
        s.streak = keep ? s.streak + 1 : 1;
      }
      await s.addAwakeDay(info.day);
    }
    // Remember first, so an offline phone retries later; then try now.
    await s.setPendingAwake({...s.pendingAwake, info.day}.toList());
    unawaited(flushPending());
    return s.streak;
  }

  /// Retries anything that failed while offline.
  static Future<void> flushPending() async {
    final s = await AppStore.load();
    if (s.pendingSchedule.isNotEmpty) {
      try {
        final m = jsonDecode(s.pendingSchedule) as Map<String, dynamic>;
        await BuddyApi(s).setSchedule(
          m['from'] as int,
          (m['days'] as List).cast<int>(),
          (m['alerts'] as List).map((e) => DateTime.parse(e as String)).toList(),
        );
        await s.setPendingSchedule('');
      } catch (e) {
        debugPrint('pending schedule still failing: $e');
      }
    }
    final pending = s.pendingAwake;
    if (pending.isNotEmpty) {
      final left = <int>[];
      for (final d in pending) {
        try {
          await BuddyApi(s).markAwake(d);
        } catch (_) {
          left.add(d);
        }
      }
      await s.setPendingAwake(left);
    }
  }
}
