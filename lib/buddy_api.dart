import 'dart:convert';

import 'package:http/http.dart' as http;

import 'config.dart';
import 'store.dart';

class BuddyApiException implements Exception {
  BuddyApiException(this.code);

  /// Server error code, e.g. buddy_not_found, too_many_buddies, self_buddy,
  /// auth_failed, or 'network'.
  final String code;
  @override
  String toString() => 'BuddyApiException($code)';
}

class BuddyPerson {
  BuddyPerson(this.code, this.name);
  final String code;
  final String name;
  factory BuddyPerson.fromJson(Map<String, dynamic> j) =>
      BuddyPerson(j['code'] as String, (j['name'] as String?) ?? '');
}

class WatchSession {
  WatchSession(this.code, this.name, this.phone, this.day, this.alertAt,
      this.awake,
      {this.rank = 0, this.ackedBy, this.ackedAt});
  final String code;
  final String name;
  final String phone;
  final int day;
  final DateTime alertAt;
  final bool awake;

  /// My place in this person's buddy list (0 = first to be alerted).
  final int rank;

  /// Another buddy who pressed "Call now", and when.
  final String? ackedBy;
  final DateTime? ackedAt;

  /// When I (buddy number [rank]) should be alerted. Same rule as the
  /// server's fajr._due().
  /// Once a companion pressed "Call now", nobody else is alerted (v1.5).
  DateTime get dueAt {
    if (ackedAt != null) return DateTime.utc(9999);
    return alertAt.add(kEscalationStep * rank);
  }
}

/// Talks to the free Supabase backend through plain HTTPS RPC calls.
class BuddyApi {
  BuddyApi(this.store);
  final AppStore store;

  static const _timeout = Duration(seconds: 15);

  Future<dynamic> _rpc(String fn, Map<String, dynamic> body) async {
    final http.Response res;
    try {
      res = await http
          .post(
            Uri.parse('$kBuddyServerUrl/rest/v1/rpc/$fn'),
            headers: {
              'apikey': kBuddyServerKey,
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(_timeout);
    } catch (_) {
      throw BuddyApiException('network');
    }
    if (res.statusCode >= 200 && res.statusCode < 300) {
      if (res.body.isEmpty) return null;
      return jsonDecode(res.body);
    }
    String code = 'server_${res.statusCode}';
    try {
      final msg = (jsonDecode(res.body) as Map)['message']?.toString() ?? '';
      for (final known in const [
        'buddy_not_found',
        'too_many_buddies',
        'self_buddy',
        'auth_failed',
        'not_buddy',
      ]) {
        if (msg.contains(known)) code = known;
      }
    } catch (_) {}
    throw BuddyApiException(code);
  }

  Map<String, dynamic> get _auth => {
        'p_code': store.myCode,
        'p_secret': store.mySecret,
      };

  /// Makes sure this phone has a buddy code. Safe to call often.
  Future<String> ensureRegistered() async {
    if (store.myCode.isNotEmpty) return store.myCode;
    return saveProfile();
  }

  /// Registers (first time) or updates name/phone. Returns the code.
  Future<String> saveProfile() async {
    final String code;
    try {
      code = await _rpc('fajr_register', {
        'p_code': store.myCode.isEmpty ? null : store.myCode,
        'p_secret': store.mySecret,
        'p_name': store.myName,
        'p_phone': store.myPhone,
      }) as String;
    } on BuddyApiException catch (e) {
      if (e.code == 'auth_failed') {
        // Code belongs to someone else (e.g. app data restored on a new
        // phone). Start fresh with a new code.
        store.myCode = '';
        return saveProfile();
      }
      rethrow;
    }
    store.myCode = code;
    return code;
  }

  Future<String> addBuddy(String buddyCode) async {
    await ensureRegistered();
    final name = await _rpc('fajr_add_buddy', {
      ..._auth,
      'p_buddy_code': buddyCode.trim().toUpperCase(),
    });
    return (name as String?) ?? '';
  }

  /// Deletes this phone's companion data on the server (name, phone,
  /// companion links, alarm sessions, push token). Required by Google Play.
  Future<void> deleteMe() async {
    if (store.myCode.isEmpty) return;
    await _rpc('fajr_delete_me', _auth);
  }

  Future<void> removeBuddy(String buddyCode) async {
    await _rpc('fajr_remove_buddy', {..._auth, 'p_buddy_code': buddyCode});
  }

  /// (people I chose, people who chose me)
  Future<(List<BuddyPerson>, List<BuddyPerson>)> overview() async {
    await ensureRegistered();
    final j = await _rpc('fajr_overview', _auth) as Map<String, dynamic>;
    List<BuddyPerson> parse(dynamic l) => (l as List)
        .map((e) => BuddyPerson.fromJson(e as Map<String, dynamic>))
        .toList();
    return (parse(j['my_buddies']), parse(j['watching']));
  }

  Future<void> setSchedule(
      int fromDay, List<int> days, List<DateTime> alerts) async {
    await ensureRegistered();
    await _rpc('fajr_set_schedule', {
      ..._auth,
      'p_from_day': fromDay,
      'p_days': days,
      'p_alerts': alerts.map((e) => e.toUtc().toIso8601String()).toList(),
    });
  }

  Future<void> updateDay(int day, DateTime alertAt) async {
    if (store.myCode.isEmpty) return;
    await _rpc('fajr_update_day', {
      ..._auth,
      'p_day': day,
      'p_alert_at': alertAt.toUtc().toIso8601String(),
    });
  }

  Future<void> markAwake(int day) async {
    if (store.myCode.isEmpty) return;
    await _rpc('fajr_mark_awake', {..._auth, 'p_day': day});
  }

  /// Returns (server time, sessions of people who chose me as buddy).
  Future<(DateTime, List<WatchSession>)> watchStatus() async {
    await ensureRegistered();
    final j = await _rpc('fajr_watch_status', _auth) as Map<String, dynamic>;
    final now = DateTime.parse(j['now'] as String);
    final list = (j['sessions'] as List).map((e) {
      final m = e as Map<String, dynamic>;
      return WatchSession(
        m['code'] as String,
        (m['name'] as String?) ?? '',
        (m['phone'] as String?) ?? '',
        m['day'] as int,
        DateTime.parse(m['alert_at'] as String),
        m['awake'] as bool,
        rank: (m['rank'] as int?) ?? 0,
        ackedBy: m['acked_by'] as String?,
        ackedAt: m['acked_at'] == null
            ? null
            : DateTime.parse(m['acked_at'] as String),
      );
    }).toList();
    return (now, list);
  }

  /// Saves this phone's push token so buddy alerts arrive instantly.
  Future<void> setToken(String token) async {
    await ensureRegistered();
    await _rpc('fajr_set_token', {..._auth, 'p_token': token});
  }

  /// I pressed "Call now" for [ownerCode]: the next buddies wait.
  Future<void> ack(String ownerCode, int day) async {
    await _rpc('fajr_ack', {..._auth, 'p_owner_code': ownerCode, 'p_day': day});
  }

  /// My own session for [day]: (awake, buddy who is calling me).
  Future<(bool, String?)> myDay(int day) async {
    if (store.myCode.isEmpty) return (false, null);
    final j = await _rpc('fajr_my_day', {..._auth, 'p_day': day});
    if (j is! Map) return (false, null);
    return ((j['awake'] as bool?) ?? false, j['acked_by'] as String?);
  }
}
