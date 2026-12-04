import 'dart:async';
import 'dart:convert';

import 'package:adhan/adhan.dart';
import 'package:alarm/alarm.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'buddy_api.dart';
import 'config.dart';
import 'store.dart';

int dayKey(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

/// Test cycles use fake "days" from 30000000 up, so they never touch a real
/// Fajr day, the streak, or real alarm ids (their last two digits are 50).
bool isTestDay(int day) => day >= 30000000;

/// Alarm id for one attempt of one day: yymmdd * 10 + attempt (1..5 calls,
/// then up to 3 final rounds, so never more than 8).
int alarmIdFor(int day, int attempt) => (day % 1000000) * 10 + attempt;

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
DateTime firstRingOn(DateTime date, AppStore s) => fajrOn(date, s.lat, s.lng)
    .subtract(Duration(minutes: s.preFajrMinutes))
    .add(Duration(minutes: s.adjustMinutes));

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
Future<String> ringAssetFor(String key) async {
  const candidates = {
    'adhan_makkah': ['assets/audio/ring_adhan_makkah.mp3', 'assets/audio/adhan_makkah.wav'],
    'adhan_madinah': ['assets/audio/ring_adhan_madinah.mp3', 'assets/audio/ring_adhan_makkah.mp3'],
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
    'adhan_madinah': ['assets/audio/adhan_madinah.mp3', 'assets/audio/adhan_makkah.mp3'],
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
}) {
  final retry = info.attempt > 1;
  final fin = info.isFinal;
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
          ? (isTamil
              ? '🚨 நண்பர்களுக்கு அலர்ட் போனது! எழுந்திருங்கள்'
              : '🚨 Your buddies were alerted! Wake up')
          : isTamil
          ? (retry
              ? 'ஃபஜர் கால் – மீண்டும் அழைப்பு (${info.attempt}/${info.total})'
              : 'ஃபஜர் கால் (Fajr Call)')
          : (retry
              ? 'Fajr Call – retry ${info.attempt}/${info.total}'
              : 'Fajr Call'),
      body: fin
          ? (isTamil
              ? 'எழுந்துவிட்டால் தொட்டு முழு செய்தியையும் கேளுங்கள்.'
              : 'Awake? Tap and listen to the full message.')
          : isTamil
          ? 'தூக்கத்தை விட தொழுகை மேலானது! தொட்டு கால் எடுங்கள்.'
          : 'Prayer is better than sleep! Tap to answer.',
      androidStopAlarmOnDismiss: false,
    ),
  );
}

/// Arms the final loud rounds on the user's own phone, from [from].
Future<void> _armFinals(int day, int total, DateTime from, bool isTamil,
    {int startRound = 1}) async {
  for (var r = startRound; r <= kFinalRounds; r++) {
    await Alarm.set(
      alarmSettings: buildAttemptAlarm(
        info: AttemptInfo(day, total + r, total),
        at: from.add(kAttemptSpacing * (r - startRound)),
        audio: 'assets/audio/ring_heavy.mp3',
        isTamil: isTamil,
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

    final audio = await ringAssetFor(s.ringtone);
    final awake = s.awakeDays;
    final days = <int>[];
    final alerts = <DateTime>[];

    for (var i = 0; i <= kDaysAhead; i++) {
      final date = DateTime(today.year, today.month, today.day + i);
      final first = firstRingOn(date, s);
      if (!first.isAfter(now)) continue; // already started or past
      final day = dayKey(date);
      // Clear whatever this day had (attempt count may have changed).
      for (final a in existing) {
        if (a.id ~/ 10 == day % 1000000) await Alarm.stop(a.id);
      }
      if (awake.contains(day)) continue;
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
      days.add(day);
      alerts.add(alertAt);
    }
    final fromDay = days.isEmpty ? dayKey(today) + 1 : days.first;
    // Keep a running test cycle on the server (the upload replaces all rows
    // from fromDay on, and test days are numerically larger).
    final ta = s.testAlertAt;
    if (s.testDay != 0 && ta != null &&
        ta.isAfter(now.subtract(const Duration(minutes: 30)))) {
      days.add(s.testDay);
      alerts.add(ta);
    }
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
        final audio = await ringAssetFor(s.ringtone);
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
    final audio = await ringAssetFor(s.ringtone);
    final now = DateTime.now();
    if (info.isFinal) {
      // Buddies already alerted; keep ringing this phone a few more rounds.
      if (info.finalRound < kFinalRounds) {
        await _armFinals(info.day, info.total, now.add(delay), s.isTamil,
            startRound: info.finalRound + 1);
      }
      return;
    }
    if (info.attempt >= info.total) {
      // That was the last call: alert buddies, and keep ringing here too.
      final at = lastAlertImmediately ? now : now.add(delay);
      await _armFinals(info.day, info.total,
          at.add(const Duration(seconds: 30)), s.isTamil);
      if (isTestDay(info.day)) await s.setTest(info.day, at);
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
    await _armFinals(info.day, info.total, alertTimeFor(last), s.isTamil);
    if (isTestDay(info.day)) await s.setTest(info.day, alertTimeFor(last));
    unawaited(_updateDay(s, info.day, alertTimeFor(last)));
  }

  static Future<void> _updateDay(AppStore s, int day, DateTime alertAt) async {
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
    if (isTestDay(info.day)) {
      await s.setTest(info.day, null);
    } else if (!s.awakeDays.contains(info.day)) {
      await s.addAwakeDay(info.day);
      s.streak = s.streak + 1;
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
