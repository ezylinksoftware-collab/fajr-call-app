import 'dart:convert';
import 'dart:ui';

import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'buddy_api.dart';
import 'config.dart';
import 'scheduler.dart';
import 'store.dart';

/// A buddy alert the user tapped (shown as a "Call now" dialog in the app).
class BuddyAlert {
  BuddyAlert(this.name, this.phone);
  final String name;
  final String phone;

  String toPayload() => jsonEncode({'name': name, 'phone': phone});
  static BuddyAlert? fromPayload(String? p) {
    if (p == null || p.isEmpty) return null;
    try {
      final m = jsonDecode(p) as Map<String, dynamic>;
      return BuddyAlert(m['name'] as String? ?? '', m['phone'] as String? ?? '');
    } catch (_) {
      return null;
    }
  }
}

final FlutterLocalNotificationsPlugin notifications =
    FlutterLocalNotificationsPlugin();

const _channelId = 'buddy_alerts';

Future<void> initNotifications(
    {void Function(NotificationResponse)? onTap}) async {
  await notifications.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    ),
    onDidReceiveNotificationResponse: onTap,
  );
  await notifications
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(const AndroidNotificationChannel(
        _channelId,
        'Wake-up buddy alerts',
        description: 'When a friend does not wake up for Fajr',
        importance: Importance.max,
      ));
}

/// Checks whether any friend who chose me as buddy missed Fajr, shows an
/// alert for each, and schedules the next check. Runs in the background
/// (android_alarm_manager_plus), so it works with the app closed.
class BuddyWatch {
  static Future<void> checkAndReschedule() async {
    final s = await AppStore.load();
    DateTime? next;
    try {
      final (serverNow, sessions) = await BuddyApi(s).watchStatus();
      final skew = DateTime.now().difference(serverNow);
      final shown = s.shownAlerts;
      for (final x in sessions) {
        if (x.awake) continue;
        final key = '${x.code}:${x.day}';
        if (!x.alertAt.isAfter(serverNow)) {
          if (!shown.contains(key)) {
            await _showAlert(s, x);
            await s.addShownAlert(key);
          }
        } else {
          // Upcoming: check again 45 s after its alert time (local clock).
          final t = x.alertAt.add(skew).add(const Duration(seconds: 45));
          if (next == null || t.isBefore(next)) next = t;
        }
      }
      // Always look again within an hour to pick up schedule changes.
      final cap = DateTime.now().add(const Duration(hours: 1));
      if (next == null || next.isAfter(cap)) next = cap;
    } catch (e) {
      debugPrint('buddy check failed: $e');
      // Offline / server issue: try again soon.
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

  static Future<void> _showAlert(AppStore s, WatchSession x) async {
    final name = x.name.isEmpty ? x.code : x.name;
    final title = s.isTamil
        ? '⚠️ $name ஃபஜருக்கு எழவில்லை!'
        : '⚠️ $name has not woken up for Fajr!';
    final body = s.isTamil
        ? 'அனைத்து அழைப்புகளையும் எடுக்கவில்லை. இப்போதே கால் செய்து எழுப்புங்கள்.'
        : 'They missed all wake-up calls. Please call and wake them now.';
    await notifications.show(
      id: x.code.hashCode & 0x7fffffff,
      title: title,
      body: body,
      payload: BuddyAlert(name, x.phone).toPayload(),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'Wake-up buddy alerts',
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.call,
          visibility: NotificationVisibility.public,
        ),
      ),
    );
  }
}

/// Background: buddy check.
@pragma('vm:entry-point')
Future<void> buddyCheckCallback() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await initNotifications();
  await BuddyWatch.checkAndReschedule();
}

/// Background: twice-a-day safety job. Re-sends anything that failed while
/// offline and keeps the buddy-check chain alive, even if the app is never
/// opened. (Alarms themselves are armed 14 days ahead by the app.)
@pragma('vm:entry-point')
Future<void> dailyRefreshCallback() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  try {
    await FajrScheduler.flushPending();
  } catch (e) {
    debugPrint('flush failed: $e');
  }
  await initNotifications();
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
