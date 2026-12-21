import 'dart:math';

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'kinds.dart';

/// All persisted settings. Always created through [AppStore.load], which
/// reloads from disk so the main app and background jobs see the same data.
class AppStore {
  AppStore._(this._p);
  final SharedPreferences _p;

  static Future<AppStore> load() async {
    final p = await SharedPreferences.getInstance();
    await p.reload();
    return AppStore._(p);
  }

  /// App language. English by default (v1.8); Tamil one tap away on Home.
  bool get isTamil => _p.getBool('isTamil') ?? false;
  set isTamil(bool v) => _p.setBool('isTamil', v);

  /// Master switch. When false nothing rings and buddies are not alerted.
  bool get masterOn => _p.getBool('alarmEnabled') ?? false;
  set masterOn(bool v) => _p.setBool('alarmEnabled', v);

  /// The user has ever touched the master switch.
  bool get masterChosen => _p.containsKey('alarmEnabled');

  int get attempts {
    final v = _p.getInt('maxRetries') ?? 3;
    return v.clamp(1, 5);
  }

  set attempts(int v) => _p.setInt('maxRetries', v);

  int get preFajrMinutes => _p.getInt('preFajrMinutes') ?? 0;
  set preFajrMinutes(int v) => _p.setInt('preFajrMinutes', v);

  /// Manual fine-tune of the calculated Fajr time, in minutes.
  int get adjustMinutes => _p.getInt('adjustMinutes') ?? 0;
  set adjustMinutes(int v) => _p.setInt('adjustMinutes', v);

  /// Minutes between the GPS Fajr time and the first call: minus = earlier,
  /// plus = later (e.g. +10 for an iqamah 10 minutes after the adhan).
  /// Old versions had a separate "ring earlier" choice; both are folded in.
  static const int maxOffset = 90;
  int get callOffset =>
      (adjustMinutes - preFajrMinutes).clamp(-maxOffset, maxOffset);
  Future<void> setCallOffset(int v) async {
    await _p.setInt('adjustMinutes', v.clamp(-maxOffset, maxOffset));
    await _p.setInt('preFajrMinutes', 0);
  }

  /// Fajr streak. Shown as 0 once a Fajr morning was missed (the last
  /// awake Fajr day is older than yesterday).
  int get streak {
    final v = _p.getInt('streakCount') ?? 0;
    if (v == 0) return 0;
    final last = lastAwakeFajrDay;
    if (last == 0) return v; // old install without day history: keep
    final now = DateTime.now();
    final y = DateTime(now.year, now.month, now.day - 1);
    final yKey = y.year * 10000 + y.month * 100 + y.day;
    return last >= yKey ? v : 0;
  }

  set streak(int v) => _p.setInt('streakCount', v);

  /// Latest real Fajr day (yyyymmdd) the user woke up for, 0 if none.
  int get lastAwakeFajrDay {
    final f = awakeDays.where((d) => d < 30000000);
    return f.isEmpty ? 0 : f.reduce(max);
  }

  /// 'adhan_makkah' (default), 'heavy' or 'custom'. Madinah was removed.
  String get ringtone {
    final v = _p.getString('selectedRingtone') ?? 'adhan_makkah';
    return const ['adhan_makkah', 'heavy', 'custom'].contains(v) ? v : 'adhan_makkah';
  }

  set ringtone(String v) => _p.setString('selectedRingtone', v);

  double get lat => _p.getDouble('lat') ?? 10.7672;
  double get lng => _p.getDouble('lng') ?? 79.8449;
  String get locationName => _p.getString('locationName') ?? 'Nagapattinam';
  Future<void> setLocation(double lat, double lng, String name) async {
    await _p.setDouble('lat', lat);
    await _p.setDouble('lng', lng);
    await _p.setString('locationName', name);
  }

  // ---- Wake-up buddy identity ----
  String get myName => _p.getString('myName') ?? '';
  set myName(String v) => _p.setString('myName', v);
  String get myPhone => _p.getString('myPhone') ?? '';
  set myPhone(String v) => _p.setString('myPhone', v);

  /// 6-letter code given by the server. Empty until registered.
  String get myCode => _p.getString('buddyCode') ?? '';
  set myCode(String v) => _p.setString('buddyCode', v);

  /// Random per-install secret that proves this phone owns [myCode].
  String get mySecret {
    var s = _p.getString('buddySecret') ?? '';
    if (s.isEmpty) {
      final r = Random.secure();
      const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
      s = List.generate(32, (_) => chars[r.nextInt(chars.length)]).join();
      _p.setString('buddySecret', s);
    }
    return s;
  }

  /// Days (yyyymmdd) on which the user fully listened = woke up.
  Set<int> get awakeDays =>
      (_p.getStringList('awakeDays') ?? []).map(int.parse).toSet();
  Future<void> addAwakeDay(int day) async {
    // Keep recent days of every alarm type (Fajr / Sahar / Tahajjud).
    final keep = awakeDays
        .where((d) => idSlotOfDay(d) != idSlotOfDay(day) || d >= day - 100)
        .toSet()
      ..add(day);
    await _p.setStringList('awakeDays', keep.map((e) => '$e').toList());
  }

  /// Buddy alerts already shown, as "CODE:day", so we never alert twice.
  Set<String> get shownAlerts => (_p.getStringList('shownAlerts') ?? []).toSet();
  Future<void> addShownAlert(String key) async {
    final list = (_p.getStringList('shownAlerts') ?? [])..add(key);
    if (list.length > 60) list.removeRange(0, list.length - 60);
    await _p.setStringList('shownAlerts', list);
  }

  Future<void> removeShownAlert(String key) async {
    final list = (_p.getStringList('shownAlerts') ?? [])..remove(key);
    await _p.setStringList('shownAlerts', list);
  }

  /// Running full test cycle: its day key (see isTestDay) and when buddies
  /// get alerted. testAlertAt is null once the test is finished.
  int get testDay => _p.getInt('testDay') ?? 0;
  DateTime? get testAlertAt {
    final v = _p.getString('testAlertAt') ?? '';
    return v.isEmpty ? null : DateTime.tryParse(v);
  }

  Future<void> setTest(int day, DateTime? alertAt) async {
    await _p.setInt('testDay', day);
    await _p.setString('testAlertAt', alertAt?.toUtc().toIso8601String() ?? '');
  }

  /// Schedule upload that failed (offline); JSON, retried later.
  String get pendingSchedule => _p.getString('pendingSchedule') ?? '';
  Future<void> setPendingSchedule(String v) =>
      _p.setString('pendingSchedule', v);

  /// Awake reports that failed to upload (offline), as yyyymmdd.
  List<int> get pendingAwake =>
      (_p.getStringList('pendingAwake') ?? []).map(int.parse).toList();
  Future<void> setPendingAwake(List<int> days) =>
      _p.setStringList('pendingAwake', days.map((e) => '$e').toList());

  /// First-launch setup (all permissions) finished.
  bool get setupDone => _p.getBool('setupDone') ?? false;
  set setupDone(bool v) => _p.setBool('setupDone', v);

  /// User confirmed Autostart / background is allowed (Xiaomi, Oppo, ...).
  /// Android cannot report this, so we trust the user's tick.
  bool get autostartDone => _p.getBool('autostartDone') ?? false;
  set autostartDone(bool v) => _p.setBool('autostartDone', v);

  /// Buddy alarms armed ahead of time on this phone, as "CODE:day".
  Set<String> get armedBuddy => (_p.getStringList('armedBuddy') ?? []).toSet();
  Future<void> setArmedBuddy(Set<String> v) =>
      _p.setStringList('armedBuddy', v.toList());

  /// Last push token sent to the server.
  String get sentToken => _p.getString('sentToken') ?? '';
  Future<void> setSentToken(String v) => _p.setString('sentToken', v);

  // ---- Optional Sahar / Tahajjud alarms ----
  bool kindOn(WakeKind k) => k == WakeKind.fajr
      ? true
      : (_p.getBool('${k.name}On') ?? false);
  Future<void> setKindOn(WakeKind k, bool v) => _p.setBool('${k.name}On', v);

  /// Sahar / Tahajjud: also alert companions when every call is missed?
  /// Off by default: then only this phone rings. Fajr always alerts them.
  bool kindCompanions(WakeKind k) => k == WakeKind.fajr
      ? true
      : (_p.getBool('${k.name}Companions') ?? false);
  Future<void> setKindCompanions(WakeKind k, bool v) =>
      _p.setBool('${k.name}Companions', v);

  /// Companions are alerted for this day's morning (test days: always).
  bool companionsForDay(int day) =>
      day >= 30000000 && day < 40000000 ? true : kindCompanions(kindOfDay(day));

  /// Time of day in minutes after midnight (Sahar default 4:00, Tahajjud 3:30).
  int kindMinutes(WakeKind k) =>
      _p.getInt('${k.name}Minutes') ?? (k == WakeKind.sahar ? 240 : 210);
  Future<void> setKindMinutes(WakeKind k, int v) =>
      _p.setInt('${k.name}Minutes', v);

  /// Mornings in progress whose companions may still be alerted
  /// (day -> alert time). Kept so a schedule upload never deletes them.
  Map<int, DateTime> get activeAlerts {
    try {
      final m = jsonDecode(_p.getString('activeAlerts') ?? '{}') as Map<String, dynamic>;
      return m.map((k, v) => MapEntry(int.parse(k), DateTime.parse(v as String)));
    } catch (_) {
      return {};
    }
  }

  Future<void> setActiveAlert(int day, DateTime? at) async {
    final m = activeAlerts;
    if (at == null) {
      m.remove(day);
    } else {
      m[day] = at;
    }
    final cutoff = DateTime.now().subtract(const Duration(hours: 3));
    m.removeWhere((_, v) => v.isBefore(cutoff));
    await _p.setString('activeAlerts',
        jsonEncode(m.map((k, v) => MapEntry('$k', v.toUtc().toIso8601String()))));
  }

  /// Absolute path of the user's own ringtone (picked from the phone).
  String get customRingPath => _p.getString('customRingPath') ?? '';
  Future<void> setCustomRingPath(String v) => _p.setString('customRingPath', v);

  /// "How it works" guide already shown once.
  bool get guideSeen => _p.getBool('guideSeen') ?? false;
  set guideSeen(bool v) => _p.setBool('guideSeen', v);
}
