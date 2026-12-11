import 'package:fajr_call/scheduler.dart';
import 'package:fajr_call/store.dart';
import 'package:fajr_call/kinds.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('offset folds old preFajr and shifts ring', () async {
    SharedPreferences.setMockInitialValues({'preFajrMinutes': 15, 'adjustMinutes': 2});
    final s = await AppStore.load();
    expect(s.callOffset, -13);
    final d = DateTime(2026, 12, 12);
    final f = fajrOn(d, s.lat, s.lng);
    expect(firstRingOn(d, s), f.subtract(const Duration(minutes: 13)));
    await s.setCallOffset(10);
    expect(s.callOffset, 10);
    expect(s.preFajrMinutes, 0);
    expect(firstRingOn(d, s), f.add(const Duration(minutes: 10)));
  });
  test('streak restarts after a miss', () async {
    final now = DateTime.now();
    int k(DateTime d) => d.year * 10000 + d.month * 100 + d.day;
    final old = k(DateTime(now.year, now.month, now.day - 3));
    SharedPreferences.setMockInitialValues({'streakCount': 5, 'awakeDays': ['$old']});
    final s = await AppStore.load();
    expect(s.streak, 0);
    final y = k(DateTime(now.year, now.month, now.day - 1));
    SharedPreferences.setMockInitialValues({'streakCount': 5, 'awakeDays': ['$y']});
    final s2 = await AppStore.load();
    expect(s2.streak, 5);
    expect(kindOfDay(y), WakeKind.fajr);
  });
}
