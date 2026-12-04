import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'store.dart';

const _system = MethodChannel('fajrcall/system');

/// One thing the phone must allow for the call to ring on time.
class HealthItem {
  HealthItem(this.id, this.ok);
  final String id; // notifications, exact, fullscreen, battery, autostart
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

  static String? _maker;

  /// Phone brand, lower case (xiaomi, oppo, vivo, samsung, ...).
  static Future<String> manufacturer() async {
    if (_maker != null) return _maker!;
    try {
      _maker = (await _system.invokeMethod<String>('manufacturer') ?? '').toLowerCase();
    } catch (_) {
      _maker = '';
    }
    return _maker!;
  }

  /// Brands that kill background apps unless "Autostart" / "Background
  /// activity" is allowed by hand (Android gives no way to check it).
  static Future<bool> needsAutostart() async {
    final m = await manufacturer();
    return const ['xiaomi', 'redmi', 'poco', 'oppo', 'realme', 'oneplus', 'vivo', 'iqoo',
                  'huawei', 'honor', 'samsung', 'asus', 'tecno', 'infinix', 'itel', 'letv', 'meizu', 'nothing', 'motorola', 'lenovo']
        .any(m.contains);
  }

  static Future<List<HealthItem>> check() async {
    final s = await AppStore.load();
    return [
      HealthItem('notifications', await Permission.notification.isGranted),
      HealthItem('exact', !(await Permission.scheduleExactAlarm.isDenied)),
      HealthItem('fullscreen', await canFullScreen()),
      HealthItem('battery', await Permission.ignoreBatteryOptimizations.isGranted),
      if (await needsAutostart()) HealthItem('autostart', s.autostartDone),
    ];
  }

  /// Opens the brand's Autostart / background page (or app info).
  static Future<void> openAutostart() async {
    try {
      await _system.invokeMethod('openAutostart');
    } catch (_) {
      await openAppSettings();
    }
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
      case 'autostart':
        await openAutostart();
      default:
        await openAppSettings();
    }
  }

  /// Asks for everything missing, one after another (Autostart needs the
  /// user's tick, so it is handled by the setup / home screen).
  static Future<void> fixAll() async {
    for (final item in await check()) {
      if (!item.ok && item.id != 'autostart') await fix(item.id);
    }
  }
}
