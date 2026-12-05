import 'dart:ui';

import 'package:alarm/alarm.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';

import 'buddy_api.dart';
import 'buddy_watch.dart';
import 'store.dart';

Future<bool> _initFirebase() async {
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    return true;
  } catch (e) {
    debugPrint('Firebase not configured: $e');
    return false;
  }
}

/// Runs in its own background isolate when a push arrives and the app is
/// closed or in the background.
@pragma('vm:entry-point')
Future<void> firebaseBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await _initFirebase();
  try {
    await initNotifications();
  } catch (e) {
    debugPrint('notifications init failed: $e');
  }
  try {
    await Alarm.init();
  } catch (e) {
    debugPrint('alarm init failed: $e');
  }
  await BuddyWatch.onPush(message.data);
}

/// Instant buddy alerts through Firebase. Without Firebase config the app
/// still works with background polling + pre-armed alarms.
class Push {
  static Future<void> init() async {
    try {
      if (!await _initFirebase()) return;
      FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);
      FirebaseMessaging.onMessage.listen((m) => BuddyWatch.onPush(m.data));
      final fm = FirebaseMessaging.instance;
      await fm.setAutoInitEnabled(true);
      fm.onTokenRefresh.listen(_sendToken);
      final token = await fm.getToken();
      if (token != null) await _sendToken(token);
    } catch (e) {
      debugPrint('push init failed: $e');
    }
  }

  static Future<void> _sendToken(String token) async {
    final s = await AppStore.load();
    if (s.myCode.isNotEmpty && s.sentToken == '${s.myCode}|$token') return;
    try {
      await BuddyApi(s).setToken(token);
      await s.setSentToken('${s.myCode}|$token');
    } catch (e) {
      debugPrint('token upload failed: $e');
    }
  }
}
