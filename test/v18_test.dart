import 'package:fajr_call/kinds.dart';
import 'package:fajr_call/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('English is the default language', () async {
    SharedPreferences.setMockInitialValues({});
    final s = await AppStore.load();
    expect(s.isTamil, false);
    s.isTamil = true;
    expect(s.isTamil, true);
  });

  test('Sahar / Tahajjud companions are opt-in, Fajr always', () async {
    SharedPreferences.setMockInitialValues({});
    final s = await AppStore.load();
    final d = DateTime(2026, 12, 21);
    expect(s.companionsForDay(dayFor(WakeKind.fajr, d)), true);
    expect(s.companionsForDay(30000150), true); // test call
    expect(s.companionsForDay(dayFor(WakeKind.sahar, d)), false);
    expect(s.companionsForDay(dayFor(WakeKind.tahajjud, d)), false);
    await s.setKindCompanions(WakeKind.sahar, true);
    expect(s.companionsForDay(dayFor(WakeKind.sahar, d)), true);
    expect(s.companionsForDay(dayFor(WakeKind.tahajjud, d)), false);
  });
}
