import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../buddy_watch.dart';
import '../config.dart';
import '../health.dart';
import '../scheduler.dart';
import '../store.dart';
import 'incoming_call_screen.dart';
import 'settings_screen.dart';
import 'ui.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.store, required this.onTestCall});
  final AppStore store;
  final Future<void> Function() onTestCall;

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  late AppStore store;

  List<HealthItem> health = [];
  String? playingPreview;
  bool busy = false;
  final AudioPlayer _previewPlayer = AudioPlayer();

  bool get t => store.isTamil;

  @override
  void initState() {
    super.initState();
    store = widget.store;
    WidgetsBinding.instance.addObserver(this);
    _checkHealth();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _previewPlayer.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      reload();
      // Pick up friends' new schedules (e.g. a test they just started).
      BuddyWatch.checkAndReschedule().catchError((_) {});
    }
  }

  /// Re-reads settings (streak may have changed on the call screen).
  Future<void> reload() async {
    store = await AppStore.load();
    await _checkHealth();
    if (mounted) setState(() {});
  }

  Future<void> _checkHealth() async {
    final h = await Health.check();
    if (mounted) setState(() => health = h);
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: kCard));
  }

  Future<void> _withBusy(Future<void> Function() f) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await f();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _toggleMaster(bool on) => _withBusy(() async {
        if (on) await Health.fixAll();
        store.masterOn = on;
        await FajrScheduler.refresh();
        await _checkHealth();
        _snack(on
            ? (t ? '✅ ஃபஜர் கால் இயக்கப்பட்டது. அடுத்து: ${formatTime(nextFirstRing(store))}' : '✅ Fajr Call ON. Next: ${formatTime(nextFirstRing(store))}')
            : (t ? 'ஃபஜர் கால் முழுவதும் நிறுத்தப்பட்டது. எதுவும் அடிக்காது.' : 'Fajr Call fully OFF. Nothing will ring.'));
      });

  Future<void> _detectGPS() => _withBusy(() async {
        var perm = await Geolocator.checkPermission();
        if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
        if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
          _snack(t ? 'GPS அனுமதி தேவை' : 'GPS permission required');
          return;
        }
        try {
          final pos = await Geolocator.getCurrentPosition(
              locationSettings: const LocationSettings(timeLimit: Duration(seconds: 20)));
          await store.setLocation(pos.latitude, pos.longitude,
              'GPS (${pos.latitude.toStringAsFixed(2)}, ${pos.longitude.toStringAsFixed(2)})');
          if (store.masterOn) await FajrScheduler.refresh();
          setState(() {});
          _snack(t ? 'இடம் & ஃபஜர் நேரம் புதுப்பிக்கப்பட்டது' : 'Location & Fajr time updated');
        } catch (_) {
          _snack(t ? 'இடம் கண்டறிய முடியவில்லை. GPS ஆன் செய்யவும்.' : 'Could not get location. Turn on GPS.');
        }
      });

  Future<void> _togglePreview(String key) async {
    await _previewPlayer.stop();
    if (playingPreview == key) {
      setState(() => playingPreview = null);
      return;
    }
    final path = await previewAssetFor(key);
    await _previewPlayer.setAudioContext(alarmAudioContext);
    await _previewPlayer.setVolume(1.0);
    await _previewPlayer.setReleaseMode(ReleaseMode.loop);
    await _previewPlayer.play(AssetSource(path.replaceFirst('assets/', '')));
    setState(() => playingPreview = key);
  }

  Future<void> stopPreview() async {
    await _previewPlayer.stop();
    if (mounted) setState(() => playingPreview = null);
  }

  Future<void> _setRingtone(String key) async {
    store.ringtone = key;
    setState(() {});
    if (store.masterOn) await FajrScheduler.refresh();
  }

  Future<void> _setOffset(int mins) async {
    store.preFajrMinutes = mins;
    setState(() {});
    if (store.masterOn) await FajrScheduler.refresh();
  }

  String _healthLabel(String id) {
    switch (id) {
      case 'notifications':
        return t ? 'நோட்டிஃபிகேஷன் அனுமதி' : 'Notifications allowed';
      case 'exact':
        return t ? 'சரியான நேர அலாரம் அனுமதி' : 'Exact alarm allowed';
      case 'fullscreen':
        return t ? 'லாக் ஸ்க்ரீனில் முழு திரை கால்' : 'Full-screen call on lock screen';
      case 'battery':
        return t ? 'பேட்டரி கட்டுப்பாடு இல்லை (Unrestricted)' : 'Battery: unrestricted';
    }
    return id;
  }

  @override
  Widget build(BuildContext context) {
    final next = nextFirstRing(store);
    final allOk = health.isNotEmpty && health.every((h) => h.ok);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kBg,
        elevation: 0,
        title: Row(children: [
          const Icon(Icons.mosque, color: kGold),
          const SizedBox(width: 8),
          Text(t ? 'ஃபஜர் கால்' : 'Fajr Call',
              style: const TextStyle(fontWeight: FontWeight.bold, color: kGold)),
        ]),
        actions: [
          IconButton(
            tooltip: t ? 'அமைப்புகள்' : 'Settings',
            icon: const Icon(Icons.settings, color: kGold),
            onPressed: () async {
              await stopPreview();
              if (!context.mounted) return;
              await Navigator.push(context,
                  MaterialPageRoute(builder: (_) => SettingsScreen(store: store)));
              await reload();
            },
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
          children: [
            // ---- Master switch + next call ----
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [Color(0xFF0D2B22), Color(0xFF0A3D2E)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: kGold.withValues(alpha: 0.4)),
              ),
              child: Column(children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(t ? 'அடுத்த ஃபஜர் கால்' : 'Next Fajr Call',
                        style: const TextStyle(color: Colors.white70, fontSize: 14)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                          color: kGold.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(12)),
                      child: Text(
                        t ? '🔥 ${store.streak} நாள் தொடர்' : '🔥 ${store.streak} Day Streak',
                        style: const TextStyle(color: kGold, fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  store.masterOn ? formatTime(next) : (t ? 'ஆஃப்' : 'OFF'),
                  style: TextStyle(
                      fontSize: 44,
                      fontWeight: FontWeight.bold,
                      color: store.masterOn ? Colors.white : Colors.white38),
                ),
                const SizedBox(height: 6),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(Icons.location_on, size: 16, color: kGold),
                  const SizedBox(width: 4),
                  Flexible(child: Text(store.locationName, style: const TextStyle(color: Colors.white70))),
                ]),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: store.masterOn ? const Color(0xFF10B981).withValues(alpha: 0.15) : Colors.white10,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(children: [
                    Icon(store.masterOn ? Icons.alarm_on : Icons.alarm_off,
                        color: store.masterOn ? const Color(0xFF10B981) : Colors.white54),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        store.masterOn
                            ? (t ? 'மெயின் சுவிட்ச்: ஆன்' : 'Main switch: ON')
                            : (t ? 'மெயின் சுவிட்ச்: ஆஃப் (எதுவும் அடிக்காது)' : 'Main switch: OFF (nothing rings)'),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    Switch(
                      value: store.masterOn,
                      activeThumbColor: kGold,
                      onChanged: busy ? null : _toggleMaster,
                    ),
                  ]),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: busy ? null : _detectGPS,
                    icon: const Icon(Icons.my_location, size: 18, color: kGold),
                    label: Text(t ? 'என் இடத்தை கண்டறி (GPS)' : 'Detect my location (GPS)',
                        style: const TextStyle(color: Colors.white)),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 12),

            // ---- Phone readiness ----
            if (health.isNotEmpty)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: allOk ? kCard : const Color(0xFF3A1D10),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: allOk ? const Color(0xFF10B981) : Colors.orangeAccent),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    allOk
                        ? (t ? '✅ ஃபோன் தயார் – ஸ்க்ரீன் ஆஃப், லாக், சைலண்டிலும் அடிக்கும்' : '✅ Phone ready – rings even when locked, screen off or silent')
                        : (t ? '⚠️ சரியான நேரத்தில் அடிக்க இவற்றை அனுமதிக்கவும்' : '⚠️ Allow these so the call rings on time'),
                    style: TextStyle(fontWeight: FontWeight.bold, color: allOk ? const Color(0xFF10B981) : Colors.orangeAccent),
                  ),
                  const SizedBox(height: 6),
                  ...health.map((h) => Row(children: [
                        Icon(h.ok ? Icons.check_circle : Icons.error,
                            size: 18, color: h.ok ? const Color(0xFF10B981) : Colors.orangeAccent),
                        const SizedBox(width: 8),
                        Expanded(child: Text(_healthLabel(h.id), style: const TextStyle(fontSize: 13))),
                        if (!h.ok)
                          TextButton(
                            onPressed: () async {
                              await Health.fix(h.id);
                              await _checkHealth();
                            },
                            child: Text(t ? 'சரி செய்' : 'Fix', style: const TextStyle(color: kGold)),
                          ),
                      ])),
                  if (!allOk) ...[
                    const SizedBox(height: 4),
                    Text(
                      t
                          ? 'Xiaomi / Oppo / Vivo / Realme ஃபோன்களில்: Settings > Apps > Ezy Fajrcall > Autostart ஆன் செய்யவும், Battery saver-ல் "No restrictions" வைக்கவும்.'
                          : 'On Xiaomi / Oppo / Vivo / Realme: Settings > Apps > Ezy Fajrcall > turn on Autostart, and set Battery to "No restrictions".',
                      style: const TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ],
                ]),
              ),
            const SizedBox(height: 12),

            ElevatedButton.icon(
              onPressed: () async {
                await stopPreview();
                await widget.onTestCall();
                await reload();
              },
              icon: const Icon(Icons.call),
              label: Text(
                t ? 'முழு டெஸ்ட் (கால் + ரீ-கால் + நண்பர் அலர்ட்)' : 'Full Test (Call + Retries + Buddy Alert)',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: kGold,
                foregroundColor: kBg,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 12),

            sectionCard(
              title: t ? 'முன்கூட்டியே எழுப்பு (தஹஜ்ஜுத் / ஸஹர்)' : 'Pre-Fajr / Sehri Offset',
              child: Wrap(
                spacing: 8,
                children: [0, 15, 30].map((mins) {
                  final selected = store.preFajrMinutes == mins;
                  return ChoiceChip(
                    label: Text(mins == 0
                        ? (t ? 'சரியான நேரம்' : 'Exact Time')
                        : (t ? '$mins நிமிடம் முன்பு' : '$mins mins early')),
                    selected: selected,
                    selectedColor: kGold,
                    labelStyle: TextStyle(color: selected ? Colors.black : Colors.white),
                    onSelected: (_) => _setOffset(mins),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 12),

            sectionCard(
              title: t ? 'ரிங்டோன் தேர்வு (▶ அழுத்தி டெஸ்ட் செய்க)' : 'Ringtone (Tap ▶ to Preview)',
              child: Column(children: [
                _ringRow('adhan_makkah', t ? 'மக்கா ஃபஜர் பாங்கு (Default)' : 'Makkah Fajr Adhan (Default)'),
                _ringRow('adhan_madinah', t ? 'மதீனா ஃபஜர் பாங்கு' : 'Madinah Fajr Adhan'),
                _ringRow('heavy', t ? 'ஹெவி அலாரம் ரிங் (100% MAX)' : 'Heavy Alarm Ring (100% MAX)'),
              ]),
            ),
            const SizedBox(height: 12),
            Text(
              t
                  ? 'ஒவ்வொரு அழைப்பும் $kRingSeconds விநாடி. நண்பர் அலர்ட், அழைப்பு எண்ணிக்கை, மொழி: ⚙️ அமைப்புகளில்.'
                  : 'Each call rings $kRingSeconds s. Buddy alerts, number of calls, language: ⚙️ Settings.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ringRow(String key, String label) {
    final isPlaying = playingPreview == key;
    return Row(children: [
      Expanded(
        child: RadioListTile<String>(
          contentPadding: EdgeInsets.zero,
          title: Text(label, style: const TextStyle(fontSize: 14)),
          value: key,
          // ignore: deprecated_member_use
          groupValue: store.ringtone,
          activeColor: kGold,
          // ignore: deprecated_member_use
          onChanged: (v) => _setRingtone(v!),
        ),
      ),
      IconButton(
        icon: Icon(isPlaying ? Icons.stop_circle : Icons.play_circle_fill,
            color: isPlaying ? Colors.redAccent : kGold, size: 30),
        onPressed: () => _togglePreview(key),
      ),
    ]);
  }
}
