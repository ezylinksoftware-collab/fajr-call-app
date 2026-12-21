import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:alarm/alarm.dart';
import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'buddy_api.dart';
import 'config.dart';
import 'kinds.dart';
import 'scheduler.dart';
import 'store.dart';

/// "Your friend has not woken up": stored in the buddy alarm's payload.
class BuddyAlert {
  BuddyAlert(this.code, this.day, this.name, this.phone);
  final String code;
  final int day;
  final String name;
  final String phone;

  String get key => '$code:$day';
  String get displayName => name.isEmpty ? code : name;

  String toPayload() =>
      jsonEncode({'buddy': code, 'day': day, 'name': name, 'phone': phone});

  static BuddyAlert? fromPayload(String? p) {
    if (p == null || p.isEmpty) return null;
    try {
      final m = jsonDecode(p) as Map<String, dynamic>;
      if (m['buddy'] == null) return null;
      return BuddyAlert(m['buddy'] as String, m['day'] as int,
          m['name'] as String? ?? '', m['phone'] as String? ?? '');
    } catch (_) {
      return null;
    }
  }

  static BuddyAlert? fromAlarm(AlarmSettings a) => fromPayload(a.payload);
}

/// Buddy alarm ids live far above the user's own call ids (< 10,000,000).
int buddyAlarmIdFor(String code, int day) {
  var h = 17;
  for (final c in '$code:$day'.codeUnits) {
    h = (h * 31 + c) & 0x3fffffff;
  }
  return 100000000 + h % 50000000;
}

bool isBuddyAlarmId(int id) => id >= 100000000;

/// "🚨 X has not woken up for Fajr / Sahar / Tahajjud!"
String notWokeTitle(String n, int day, bool t) {
  final k = kindOfDay(day);
  return t ? '🚨 $n ${forKind(k, true)} எழவில்லை!' : '🚨 $n has not woken up ${forKind(k, false)}!';
}

/// Loud looping alarm on the alarm stream: rings in silent mode, on the lock
/// screen, with the app closed. Keeps ringing until "Call now" or "Stop".
AlarmSettings buildBuddyAlarm(BuddyAlert a, DateTime at, bool isTamil) {
  final n = a.displayName;
  return AlarmSettings(
    id: buddyAlarmIdFor(a.code, a.day),
    dateTime: at,
    assetAudioPath: 'assets/audio/ring_heavy.mp3',
    loopAudio: true,
    vibrate: true,
    warningNotificationOnKill: false,
    androidFullScreenIntent: true,
    allowAlarmOverlap: true,
    androidStopAlarmOnTermination: false,
    androidStaleAfter: const Duration(minutes: 40),
    androidAlarmClock: true,
    payload: a.toPayload(),
    volumeSettings: const VolumeSettings.fixed(volume: 1.0, volumeEnforced: true),
    notificationSettings: NotificationSettings(
      title: notWokeTitle(n, a.day, isTamil),
      body: isTamil
          ? 'இப்போதே $n-க்கு கால் செய்து எழுப்புங்கள். தொட்டு திறக்கவும்.'
          : 'Call $n now and wake them up. Tap to open.',
      stopButton: isTamil ? 'நிறுத்து' : 'Stop',
      androidStopAlarmOnDismiss: false,
    ),
  );
}

final FlutterLocalNotificationsPlugin notifications =
    FlutterLocalNotificationsPlugin();

const _channelId = 'buddy_info';

/// Loud channel for "your friend has not woken up". The server's push also
/// names this channel, so Android itself shows it (with the alarm tone, even
/// in silent mode) if the app could not start in time.
const kBuddyAlarmChannel = 'buddy_alarm';
const _alarmTone = UriAndroidNotificationSound('content://settings/system/alarm_alert');

/// Tag of the system notification the push shows for one friend + morning.
String buddyPushTag(String code, int day) => 'buddy-$code-$day';

Future<void> initNotifications() async {
  await notifications.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    ),
  );
  await notifications
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(const AndroidNotificationChannel(
        _channelId,
        'Companion updates',
        description: 'Companion updates (e.g. someone woke up).',
        importance: Importance.high,
      ));
  await notifications
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(const AndroidNotificationChannel(
        kBuddyAlarmChannel,
        'Companion emergency alarm',
        description: 'Rings loudly when a companion has not woken up.',
        importance: Importance.max,
        playSound: true,
        sound: _alarmTone,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        enableVibration: true,
      ));
}

/// Last resort when the loud alarm could not be started: a full-screen,
/// repeating (insistent) alarm notification. Tapping it opens the app.
Future<void> showBuddyAlarmNotification(BuddyAlert a, bool isTamil) {
  final n = a.displayName;
  return notifications.show(
    id: buddyAlarmIdFor(a.code, a.day) % 100000000,
    title: notWokeTitle(n, a.day, isTamil),
    body: isTamil ? 'இப்போதே $n-க்கு கால் செய்து எழுப்புங்கள்.' : 'Call $n now and wake them up.',
    payload: a.toPayload(),
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        kBuddyAlarmChannel,
        'Companion emergency alarm',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.alarm,
        fullScreenIntent: true,
        playSound: true,
        sound: _alarmTone,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        additionalFlags: Int32List.fromList(<int>[4]), // FLAG_INSISTENT: repeat sound
        visibility: NotificationVisibility.public,
        ongoing: true,
        autoCancel: true,
      ),
    ),
  );
}

/// Removes the push's own system notification and our fallback one.
Future<void> clearBuddyNotifications(String code, int day) async {
  try {
    await notifications.cancel(id: 0, tag: buddyPushTag(code, day));
    await notifications.cancel(id: buddyAlarmIdFor(code, day) % 100000000);
  } catch (_) {}
}

/// Small info notification (not an alarm).
Future<void> showInfo(int id, String title, String body) =>
    notifications.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(_channelId, 'Companion updates',
            importance: Importance.high, priority: Priority.high),
      ),
    );

class BuddyWatch {
  /// Rings the buddy alarm now (once per person per morning).
  static Future<void> ringNow(AppStore s, BuddyAlert a) async {
    if (s.shownAlerts.contains(a.key)) return;
    await s.addShownAlert(a.key);
    final armed = s.armedBuddy..remove(a.key);
    await s.setArmedBuddy(armed);
    try {
      await Alarm.set(
          alarmSettings: buildBuddyAlarm(
              a, DateTime.now().add(const Duration(seconds: 2)), s.isTamil));
    } catch (e) {
      debugPrint('companion alarm failed, using notification: $e');
      // Opening the app (tap) then rings the full alarm screen.
      await s.removeShownAlert(a.key);
      await showBuddyAlarmNotification(a, s.isTamil);
    }
  }

  /// The person woke up (or is no longer watched): silence and disarm.
  static Future<void> stopFor(AppStore s, String code, int day) async {
    await Alarm.stop(buddyAlarmIdFor(code, day));
    await clearBuddyNotifications(code, day);
    final armed = s.armedBuddy..remove('$code:$day');
    await s.setArmedBuddy(armed);
  }

  /// Push from the server (Firebase). Works with the app closed.
  static Future<void> onPush(Map<String, dynamic> data) async {
    final s = await AppStore.load();
    final code = data['code']?.toString() ?? '';
    final day = int.tryParse(data['day']?.toString() ?? '') ?? 0;
    if (code.isEmpty || day == 0) return;
    if (data['kind'] == 'stop') {
      final wasAlerted = s.shownAlerts.contains('$code:$day');
      await stopFor(s, code, day);
      // Good news for a companion who got the emergency alert.
      if (data['reason'] == 'awake' && wasAlerted) {
        final name = (data['name']?.toString() ?? '').isEmpty ? code : data['name'].toString();
        await showInfo(
          buddyAlarmIdFor(code, day) % 100000000 + 1,
          s.isTamil
              ? 'மாஷா அல்லாஹ்! $name தொழுகைக்கு எழுந்துவிட்டார் ✅'
              : 'Masha Allah! $name is up for prayer ✅',
          s.isTamil ? 'இனி கால் செய்ய வேண்டாம். ஜஸாகல்லாஹு கைரா!' : 'No need to call now. JazakAllahu khayran!',
        ).catchError((_) {});
      }
      return;
    }
    if (data['kind'] == 'alert') {
      await ringNow(
          s,
          BuddyAlert(code, day, data['name']?.toString() ?? '',
              data['phone']?.toString() ?? ''));
    }
  }

  /// Looks at the friends who chose me as buddy:
  ///  * my turn has come and they are not awake => ring the loud alarm now;
  ///  * my turn is coming => arm the alarm for that exact time (so it rings
  ///    even if no push and no check gets through), and look again just
  ///    before it to cancel it if they woke up or their calls moved;
  ///  * they woke up => cancel.
  /// Runs in the background (android_alarm_manager_plus) with the app closed.
  static Future<void> checkAndReschedule() async {
    final s = await AppStore.load();
    DateTime? next;
    try {
      final (serverNow, sessions) = await BuddyApi(s).watchStatus();
      final skew = DateTime.now().difference(serverNow);
      final now = DateTime.now();
      final shown = s.shownAlerts;
      final armed = s.armedBuddy;
      final pending = <String>{};
      for (final x in sessions) {
        final a = BuddyAlert(x.code, x.day, x.name, x.phone);
        if (x.awake || x.ackedAt != null) {
          // Woke up, or another companion is already calling.
          if (!x.awake && x.ackedBy != null && shown.contains(a.key)) {
            // My alarm may be ringing right now: silence it.
            await clearBuddyNotifications(x.code, x.day);
          }
          await Alarm.stop(buddyAlarmIdFor(x.code, x.day));
          armed.remove(a.key);
          continue;
        }
        if (shown.contains(a.key)) continue;
        final due = x.dueAt.add(skew); // local clock
        if (!due.isAfter(now)) {
          if (armed.contains(a.key)) {
            // The armed alarm already rang by itself.
            armed.remove(a.key);
            await s.addShownAlert(a.key);
          } else if (now.difference(due) < const Duration(minutes: 40)) {
            await s.setArmedBuddy(armed);
            await ringNow(s, a);
            armed.remove(a.key);
          }
          continue;
        }
        // Upcoming: arm (or move) the alarm to the exact due time.
        await Alarm.set(alarmSettings: buildBuddyAlarm(a, due, s.isTamil));
        armed.add(a.key);
        pending.add(a.key);
        var t = due.subtract(const Duration(seconds: 75));
        if (t.isBefore(now.add(const Duration(seconds: 20)))) {
          t = due.add(const Duration(seconds: 45));
        }
        if (next == null || t.isBefore(next)) next = t;
      }
      // Armed for someone who is no longer listed (removed me, master off).
      for (final key in armed.difference(pending).toList()) {
        final i = key.lastIndexOf(':');
        final day = int.tryParse(key.substring(i + 1)) ?? 0;
        await Alarm.stop(buddyAlarmIdFor(key.substring(0, i), day));
        armed.remove(key);
      }
      await s.setArmedBuddy(armed);
      // Always look again within an hour to pick up schedule changes.
      final cap = now.add(const Duration(hours: 1));
      if (next == null || next.isAfter(cap)) next = cap;
    } catch (e) {
      debugPrint('companion check failed: $e');
      // Offline / server issue: try again soon. Armed alarms stay armed.
      next = DateTime.now().add(const Duration(minutes: 3));
    }
    await AndroidAlarmManager.oneShotAt(
      next,
      kBuddyCheckJobId,
      buddyCheckCallback,
      exact: true,
      wakeup: true,
      allowWhileIdle: true,
      rescheduleOnReboot: true,
    );
  }
}

/// Background: buddy check.
@pragma('vm:entry-point')
Future<void> buddyCheckCallback() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await initNotifications().catchError((_) {});
  await Alarm.init();
  await BuddyWatch.checkAndReschedule();
}

/// Background: twice-a-day safety job. Re-sends anything that failed while
/// offline and keeps the buddy-check chain alive, even if the app is never
/// opened. (Alarms themselves are armed 14 days ahead by the app.)
@pragma('vm:entry-point')
Future<void> dailyRefreshCallback() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await Alarm.init();
  try {
    await FajrScheduler.flushPending();
  } catch (e) {
    debugPrint('flush failed: $e');
  }
  await BuddyWatch.checkAndReschedule();
}

Future<void> startBackgroundJobs() async {
  await AndroidAlarmManager.periodic(
    const Duration(hours: 12),
    kRefreshJobId,
    dailyRefreshCallback,
    startAt: DateTime.now().add(const Duration(minutes: 30)),
    wakeup: true,
    allowWhileIdle: true,
    rescheduleOnReboot: true,
  );
}
