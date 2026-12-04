import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

const _system = MethodChannel('fajrcall/system');

/// One thing the phone must allow for the call to ring on time.
class HealthItem {
  HealthItem(this.id, this.ok);
  final String id; // notifications, exact, fullscreen, battery
  final bool ok;
}

class Health {
  static Future<bool> canFullScreen() async {
    try {
      return await _system.invokeMethod<bool>('canUseFullScreenIntent') ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<List<HealthItem>> check() async {
    return [
      HealthItem('notifications', await Permission.notification.isGranted),
      HealthItem('exact', !(await Permission.scheduleExactAlarm.isDenied)),
      HealthItem('fullscreen', await canFullScreen()),
      HealthItem('battery', await Permission.ignoreBatteryOptimizations.isGranted),
    ];
  }

  static Future<void> fix(String id) async {
    switch (id) {
      case 'notifications':
        final st = await Permission.notification.request();
        if (st.isPermanentlyDenied) await openAppSettings();
      case 'exact':
        await Permission.scheduleExactAlarm.request();
      case 'fullscreen':
        try {
          await _system.invokeMethod('openFullScreenIntentSettings');
        } catch (_) {
          await openAppSettings();
        }
      case 'battery':
        await Permission.ignoreBatteryOptimizations.request();
      default:
        await openAppSettings();
    }
  }

  /// Asks for everything missing, one after another.
  static Future<void> fixAll() async {
    for (final item in await check()) {
      if (!item.ok) await fix(item.id);
    }
  }
}
