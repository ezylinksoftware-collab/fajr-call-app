import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../buddy_watch.dart';
import '../config.dart';
import '../health.dart';
import '../kinds.dart';
import '../scheduler.dart';
import '../store.dart';
import '../updater.dart';
import 'guide_screen.dart';
import 'info_screen.dart';
import 'incoming_call_screen.dart';
import 'settings_screen.dart';
import 'setup_screen.dart';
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
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      // New installers: short "how it works" guide once, after setup.
      if (store.setupDone && !store.guideSeen) await _openGuide();
      if (mounted && !kPlayBuild) Updater.check(context, t);
    });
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
    await _previewPlayer.setAudioContext(alarmAudioContext);
    await _previewPlayer.setVolume(1.0);
    await _previewPlayer.setReleaseMode(ReleaseMode.loop);
    if (key == 'custom') {
      if (store.customRingPath.isEmpty) return _pickCustom();
      await _previewPlayer.play(DeviceFileSource(store.customRingPath));
    } else {
      final path = await previewAssetFor(key);
      await _previewPlayer.play(AssetSource(path.replaceFirst('assets/', '')));
    }
    setState(() => playingPreview = key);
  }

  static const _system = MethodChannel('fajrcall/system');

  /// Pick an MP3 / audio file from the phone; it is copied into the app.
  Future<void> _pickCustom() async {
    await stopPreview();
    String? path;
    try {
      path = await _system.invokeMethod<String>('pickAudio');
    } catch (_) {}
    if (path == null || path.isEmpty) {
      _snack(t ? 'ஃபைல் தேர்வு செய்யப்படவில்லை' : 'No file chosen');
      return;
    }
    await store.setCustomRingPath(path);
    await _setRingtone('custom');
    _snack(t ? '✅ உங்கள் ரிங்டோன் சேர்க்கப்பட்டது' : '✅ Your ringtone was added');
  }

  Future<void> _openGuide() async {
    await stopPreview();
    if (!mounted) return;
    await Navigator.push(context,
        MaterialPageRoute<void>(builder: (_) => GuideScreen(isTamil: t)));
    store.guideSeen = true;
  }

  Future<void> _toggleKind(WakeKind k, bool on) => _withBusy(() async {
        await store.setKindOn(k, on);
        if (store.masterOn) await FajrScheduler.refresh();
        setState(() {});
        if (on) {
          _snack(t
              ? '✅ ${kindName(k, t)} அலாரம் ஆன்: தினமும் ${formatTime(nextRingFor(k, store))}'
              : '✅ ${kindName(k, t)} alarm ON: daily at ${formatTime(nextRingFor(k, store))}');
        }
      });

  Future<void> _pickKindTime(WakeKind k) async {
    final m = store.kindMinutes(k);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
      helpText: t ? '${kindName(k, t)} நேரம்' : '${kindName(k, t)} time',
    );
    if (picked == null) return;
    await store.setKindMinutes(k, picked.hour * 60 + picked.minute);
    if (!store.kindOn(k)) {
      await _toggleKind(k, true);
    } else {
      if (store.masterOn) await FajrScheduler.refresh();
      setState(() {});
    }
  }

  Widget _kindRow(WakeKind k, String hint) {
    final on = store.kindOn(k);
    final m = store.kindMinutes(k);
    final time = formatTime(DateTime(2000, 1, 1, m ~/ 60, m % 60));
    return Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(kindName(k, t), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          Text(hint, style: const TextStyle(color: Colors.white54, fontSize: 12)),
        ]),
      ),
      OutlinedButton.icon(
        onPressed: busy ? null : () => _pickKindTime(k),
        icon: const Icon(Icons.access_time, size: 16, color: kGold),
        label: Text(time, style: TextStyle(color: on ? Colors.white : Colors.white54)),
      ),
      Switch(value: on, activeThumbColor: kGold, onChanged: busy ? null : (v) => _toggleKind(k, v)),
    ]);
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
    await store.setCallOffset(mins);
    setState(() {});
    if (store.masterOn) await FajrScheduler.refresh();
  }

  /// "Set exact time": the user picks the clock time (e.g. 5:10 for the
  /// iqamah); we keep it as minutes after / before the GPS Fajr time, so it
  /// follows the Fajr time as it moves through the year.
  Future<void> _pickCallTime() async {
    final fajr = nextGpsFajr(store);
    final cur = fajr.add(Duration(minutes: store.callOffset));
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: cur.hour, minute: cur.minute),
      helpText: t ? 'கால் வர வேண்டிய நேரம்' : 'Time for your call',
    );
    if (picked == null) return;
    final want = DateTime(fajr.year, fajr.month, fajr.day, picked.hour, picked.minute);
    final diff = want.difference(DateTime(fajr.year, fajr.month, fajr.day, fajr.hour, fajr.minute)).inMinutes;
    if (diff.abs() > AppStore.maxOffset) {
      _snack(t
          ? 'ஃபஜர் நேரத்திலிருந்து ${AppStore.maxOffset} நிமிடத்துக்குள் மட்டும் வைக்கலாம்.'
          : 'Please pick a time within ${AppStore.maxOffset} minutes of Fajr.');
      return;
    }
    await _setOffset(diff);
    _snack(t ? '✅ தினமும் ஃபஜர் ${_offsetText(diff)}' : '✅ Every day: ${_offsetText(diff)}');
  }

  String _offsetText(int m) {
    if (m == 0) return t ? 'சரியான நேரத்தில்' : 'exactly at Fajr time';
    return t
        ? (m > 0 ? '$m நிமிடம் கழித்து' : '${-m} நிமிடம் முன்பு')
        : (m > 0 ? '$m min after Fajr' : '${-m} min before Fajr');
  }

  Widget _stepBtn(int delta) {
    final off = store.callOffset;
    final next = (off + delta).clamp(-AppStore.maxOffset, AppStore.maxOffset);
    return OutlinedButton(
      onPressed: busy || next == off ? null : () => _setOffset(next),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(52, 38),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        side: BorderSide(color: kGold.withValues(alpha: 0.6)),
      ),
      child: Text(delta > 0 ? '+$delta' : '$delta', style: const TextStyle(color: Colors.white)),
    );
  }

  Widget _timeCard() {
    final fajr = nextGpsFajr(store);
    final off = store.callOffset;
    final call = fajr.add(Duration(minutes: off));
    return sectionCard(
      title: t ? 'ஃபஜர் கால் நேரம்' : 'Fajr call time',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t ? 'GPS ஃபஜர் நேரம்' : 'Fajr time (GPS)',
                  style: const TextStyle(color: Colors.white54, fontSize: 12)),
              Text(formatTime(fajr), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ]),
          ),
          const Icon(Icons.arrow_forward, color: Colors.white38, size: 18),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t ? 'உங்கள் கால் நேரம்' : 'Your call time',
                  style: const TextStyle(color: Colors.white54, fontSize: 12)),
              Text(formatTime(call),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: kGold)),
            ]),
          ),
        ]),
        const SizedBox(height: 4),
        Text(_offsetText(off), style: const TextStyle(color: Colors.white70, fontSize: 13)),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          _stepBtn(-10), _stepBtn(-5), _stepBtn(-1), _stepBtn(1), _stepBtn(5), _stepBtn(10),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          TextButton.icon(
            onPressed: busy ? null : _pickCallTime,
            icon: const Icon(Icons.edit_calendar, size: 18, color: kGold),
            label: Text(t ? 'நேரத்தை நேரடியாக வை' : 'Set exact time',
                style: const TextStyle(color: Colors.white)),
          ),
          const Spacer(),
          if (off != 0)
            TextButton(
              onPressed: busy ? null : () => _setOffset(0),
              child: Text(t ? 'GPS நேரத்துக்கு மாற்று' : 'Reset to GPS',
                  style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ),
        ]),
        Text(
          t
              ? 'உதா: GPS 5:00 காட்டி, உங்கள் பள்ளியில் இகாமத் 5:10 என்றால் +10 வையுங்கள். இந்த மாற்றம் தினமும் தானாக சேர்க்கப்படும்.'
              : 'E.g. GPS says 5:00 and your masjid\'s iqamah is 5:10: set +10. This change is applied every day.',
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
      ]),
    );
  }

  Future<void> _openInfo() async {
    await stopPreview();
    if (!mounted) return;
    await Navigator.push(context,
        MaterialPageRoute<void>(builder: (_) => InfoScreen(isTamil: t)));
  }

  /// Premium "Test call" button: rings a real test call in 10 seconds.
  Widget _testLink() {
    final running = store.testAlertAt != null &&
        store.testAlertAt!.add(const Duration(minutes: 10)).isAfter(DateTime.now());
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF145A43), Color(0xFF0A3326)],
        ),
        border: Border.all(color: kGold.withValues(alpha: 0.75), width: 1.4),
        boxShadow: [
          BoxShadow(color: kGold.withValues(alpha: 0.18), blurRadius: 18, spreadRadius: 1),
          const BoxShadow(color: Colors.black54, blurRadius: 10, offset: Offset(0, 4)),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          splashColor: kGold.withValues(alpha: 0.25),
          onTap: busy
              ? null
              : () async {
                  await stopPreview();
                  await widget.onTestCall();
                  await reload();
                },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFF3D77A), kGold, Color(0xFFA8841E)],
                  ),
                  boxShadow: [BoxShadow(color: kGold.withValues(alpha: 0.5), blurRadius: 14)],
                ),
                child: const Icon(Icons.phone_in_talk_rounded, color: kBg, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    running
                        ? (t ? 'டெஸ்ட் கால் நடக்கிறது…' : 'Test call running…')
                        : (t ? 'டெஸ்ட் கால்' : 'Test call'),
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold, color: kGold, letterSpacing: 0.3),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    t
                        ? 'கால் சரியாக வருகிறதா என்று ஒரு முறை பாருங்கள். நிஜ ஃபஜர் கால் மாறாது.'
                        : 'Check once that the call works. Your real Fajr call is not changed.',
                    style: const TextStyle(fontSize: 12, color: Colors.white70, height: 1.3),
                  ),
                ]),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: kGold,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Text(t ? 'டெஸ்ட்' : 'TEST',
                    style: const TextStyle(color: kBg, fontWeight: FontWeight.w800, fontSize: 12)),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _openSetup() async {
    await stopPreview();
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute<bool>(builder: (_) => const SetupScreen()));
    await reload();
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
            tooltip: t ? 'அனுமதிகள் & பாதுகாப்பு' : 'Permissions & safety',
            icon: const Icon(Icons.verified_user_outlined, color: kGold),
            onPressed: _openInfo,
          ),
          IconButton(
            tooltip: t ? 'எப்படி வேலை செய்கிறது?' : 'How it works',
            icon: const Icon(Icons.help_outline, color: kGold),
            onPressed: _openGuide,
          ),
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
                  color: allOk ? kCard : const Color(0xFF4A0F0F),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: allOk ? const Color(0xFF10B981) : Colors.redAccent, width: allOk ? 1 : 2),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    allOk
                        ? (t ? '✅ ஃபோன் தயார் – ஸ்க்ரீன் ஆஃப், லாக், சைலண்டிலும் அடிக்கும்' : '✅ Phone ready – rings even when locked, screen off or silent')
                        : (t ? '⛔ அனுமதி இல்லை! இது இல்லாமல் ஆப் வேலை செய்யாது' : '⛔ Permission missing! The app will NOT work without it'),
                    style: TextStyle(fontWeight: FontWeight.bold, color: allOk ? const Color(0xFF10B981) : Colors.redAccent),
                  ),
                  const SizedBox(height: 6),
                  ...health.map((h) => Row(children: [
                        Icon(h.ok ? Icons.check_circle : Icons.error,
                            size: 18, color: h.ok ? const Color(0xFF10B981) : Colors.redAccent),
                        const SizedBox(width: 8),
                        Expanded(child: Text(healthLabel(h.id, t), style: const TextStyle(fontSize: 13))),
                        if (!h.ok)
                          TextButton(
                            onPressed: () async {
                              if (h.id == 'autostart') return _openSetup();
                              await Health.fix(h.id);
                              await _checkHealth();
                            },
                            child: Text(t ? 'சரி செய்' : 'Fix', style: const TextStyle(color: kGold)),
                          ),
                      ])),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _openInfo,
                      icon: const Icon(Icons.info_outline, size: 16, color: Colors.white54),
                      label: Text(t ? 'இந்த அனுமதிகள் ஏன்? பாதுகாப்பானதா?' : 'Why these permissions? Is it safe?',
                          style: const TextStyle(color: Colors.white54, fontSize: 12)),
                    ),
                  ),
                  if (!allOk) ...[
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _openSetup,
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
                        icon: const Icon(Icons.build),
                        label: Text(t ? 'இப்போதே சரி செய்' : 'Fix now'),
                      ),
                    ),
                  ],
                ]),
              ),
            const SizedBox(height: 12),

            _timeCard(),
            const SizedBox(height: 12),

            sectionCard(
              title: t ? 'சஹர் & தஹஜ்ஜுத் அலாரம் (விருப்பம்)' : 'Sahar & Tahajjud alarms (optional)',
              child: Column(children: [
                _kindRow(WakeKind.sahar, t ? 'ரமலான் சஹர் உணவுக்கு' : 'For the Ramadan pre-dawn meal'),
                const SizedBox(height: 8),
                _kindRow(WakeKind.tahajjud, t ? 'இரவுத் தொழுகைக்கு' : 'For the night prayer'),
                const SizedBox(height: 6),
                Text(
                  t
                      ? 'ஃபஜர் மாதிரியே: ${store.attempts} கால்கள், எழவில்லை என்றால் தோழர்களுக்கு அலர்ட்.'
                      : 'Same as Fajr: ${store.attempts} calls, then your companions are alerted.',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ]),
            ),
            const SizedBox(height: 12),

            sectionCard(
              title: t ? 'ரிங்டோன் தேர்வு (▶ அழுத்தி டெஸ்ட் செய்க)' : 'Ringtone (Tap ▶ to Preview)',
              child: Column(children: [
                _ringRow('adhan_makkah', t ? 'மக்கா ஃபஜர் பாங்கு (Default)' : 'Makkah Fajr Adhan (Default)'),
                _ringRow('heavy', t ? 'ஹெவி அலாரம் ரிங் (100% MAX)' : 'Heavy Alarm Ring (100% MAX)'),
                _ringRow(
                    'custom',
                    store.customRingPath.isEmpty
                        ? (t ? 'என் ரிங்டோன் (ஃபோனிலிருந்து MP3)' : 'My ringtone (MP3 from phone)')
                        : (t ? 'என் ரிங்டோன் ✅' : 'My ringtone ✅')),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _pickCustom,
                    icon: const Icon(Icons.library_music, color: kGold, size: 18),
                    label: Text(
                      store.customRingPath.isEmpty
                          ? (t ? 'MP3 / ஆடியோ தேர்வு செய்' : 'Choose an MP3 / audio file')
                          : (t ? 'வேறு ஆடியோ தேர்வு செய்' : 'Choose another audio file'),
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ),
                Text(
                  t ? 'குறிப்பு: சுமார் 1 நிமிட ஆடியோ சிறந்தது.' : 'Tip: an audio of about 1 minute works best.',
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            _testLink(),
            const SizedBox(height: 12),
            Text(
              t
                  ? 'ஒவ்வொரு அழைப்பும் $kRingSeconds விநாடி. தோழர் அலர்ட், அழைப்பு எண்ணிக்கை, மொழி: ⚙️ அமைப்புகளில்.'
                  : 'Each call rings $kRingSeconds s. Companion alerts, number of calls, language: ⚙️ Settings.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
            ezyLinkFooter(),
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
          onChanged: (v) => v == 'custom' && store.customRingPath.isEmpty
              ? _pickCustom()
              : _setRingtone(v!),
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
