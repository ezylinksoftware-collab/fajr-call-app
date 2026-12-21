import 'dart:async';

import 'package:alarm/alarm.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../config.dart';
import '../kinds.dart';
import '../scheduler.dart';

/// Plays on the alarm stream, so it is heard in silent / DND mode too.
final AudioContext alarmAudioContext = AudioContext(
  android: const AudioContextAndroid(
    usageType: AndroidUsageType.alarm,
    contentType: AndroidContentType.sonification,
    audioFocus: AndroidAudioFocus.gainTransient,
    stayAwake: true,
  ),
);

/// Result of a call screen.
enum CallOutcome { awake, notFinished, ringEnded, test }

class IncomingCallScreen extends StatefulWidget {
  const IncomingCallScreen({
    super.key,
    required this.alarmId,
    required this.info,
    required this.isTamil,
    this.companions = true,
    this.testRingtoneAsset,
  });

  final int alarmId;

  /// Null for the test call.
  final AttemptInfo? info;
  final bool isTamil;

  /// Companions are alerted for this morning (Sahar / Tahajjud: optional).
  final bool companions;

  /// Only for the test call (real calls ring natively).
  final String? testRingtoneAsset;

  bool get isTest => info == null;

  @override
  State<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends State<IncomingCallScreen> {
  bool answered = false;
  bool finished = false;
  bool _handled = false;
  double progress = 0;
  final FlutterTts _tts = FlutterTts();
  final AudioPlayer _ringPlayer = AudioPlayer();
  final AudioPlayer _voicePlayer = AudioPlayer();
  final List<StreamSubscription<dynamic>> _subs = [];
  Timer? _ttsTimer;

  static const tamilScript =
      'தூக்கத்தை விட தொழுகை மேலானது. தூக்கத்தை விட தொழுகை மேலானது. எழுந்திருங்கள்! உங்கள் துஆவுக்காக அல்லாஹ் காத்துக் கொண்டிருக்கிறான். ஃபஜர் நேரம் ஆகிவிட்டது, எழுந்து தொழுகைக்குத் தயாராகுங்கள். இறைவனின் அன்பும் கருணையும் உங்களை வந்தடையட்டும்.';
  static const englishScript =
      'Prayer is better than sleep. Prayer is better than sleep. Wake up! Allah is waiting for your dua. It is Fajr time, rise and prepare for prayer. May the love and mercy of Allah reach you.';

  @override
  void initState() {
    super.initState();
    if (widget.isTest) {
      _playTestRing();
    } else {
      // Ring stopped by itself (60 s) without being answered: close the
      // screen. The next attempt is already scheduled.
      _subs.add(Alarm.ringing.listen((set) {
        final stillRinging = set.alarms.any((a) => a.id == widget.alarmId);
        if (!stillRinging && !answered && !_handled && mounted) {
          _handled = true;
          Navigator.of(context).pop(CallOutcome.ringEnded);
        }
      }));
    }
  }

  Future<void> _playTestRing() async {
    final asset = widget.testRingtoneAsset;
    if (asset == null) return;
    await _ringPlayer.setAudioContext(alarmAudioContext);
    await _ringPlayer.setVolume(1.0);
    await _ringPlayer.setReleaseMode(ReleaseMode.loop);
    await _ringPlayer.play(AssetSource(asset.replaceFirst('assets/', '')));
  }

  @override
  void dispose() {
    // Left the screen in the middle (home button, back, etc.) => not awake.
    if (!widget.isTest && answered && !finished && !_handled) {
      _handled = true;
      FajrScheduler.pushRemainingAttempts(
          widget.info!, const Duration(minutes: kRetryGapMinutes));
    }
    for (final s in _subs) {
      s.cancel();
    }
    _ttsTimer?.cancel();
    _ringPlayer.dispose();
    _voicePlayer.dispose();
    _tts.stop();
    super.dispose();
  }

  Future<void> _answer() async {
    if (answered) return;
    setState(() => answered = true);
    await _ringPlayer.stop();
    if (!widget.isTest) {
      await Alarm.stop(widget.alarmId);
      // Safety net: if the message is not finished, the next call rings in
      // 3 minutes even if the app gets closed meanwhile.
      await FajrScheduler.pushRemainingAttempts(
          widget.info!, const Duration(minutes: 3),
          lastAlertImmediately: false);
    }
    await _playVoice();
  }

  WakeKind get _kind =>
      widget.info == null ? WakeKind.fajr : kindOfDay(widget.info!.day);

  Future<void> _playVoice() async {
    // Recorded voice says "Fajr", so Sahar / Tahajjud use text-to-speech.
    final voice = _kind != WakeKind.fajr
        ? 'assets/audio/__none__.mp3'
        : widget.isTamil
        ? 'assets/audio/voice_ta_male.mp3'
        : 'assets/audio/voice_en_male.mp3';
    if (await assetExists(voice)) {
      await _voicePlayer.setAudioContext(alarmAudioContext);
      await _voicePlayer.setVolume(1.0);
      Duration total = Duration.zero;
      _subs.add(_voicePlayer.onDurationChanged.listen((d) => total = d));
      _subs.add(_voicePlayer.onPositionChanged.listen((p) {
        if (total.inMilliseconds > 0 && mounted) {
          setState(() => progress =
              (p.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0));
        }
      }));
      _subs.add(_voicePlayer.onPlayerComplete.listen((_) => _complete()));
      await _voicePlayer.play(AssetSource(voice.replaceFirst('assets/', '')));
    } else {
      try {
        await _tts.setLanguage(widget.isTamil ? 'ta-IN' : 'en-US');
        await _tts.setSpeechRate(0.46);
        await _tts.setVolume(1.0);
        _tts.setCompletionHandler(_complete);
      } catch (_) {}
      const estimate = 25.0;
      var t = 0.0;
      // Also finishes by time, in case the phone has no voice for the language.
      _ttsTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
        t += 0.2;
        if (mounted) setState(() => progress = (t / estimate).clamp(0.0, 1.0));
        if (t >= estimate) _complete();
      });
      final text = _kind == WakeKind.fajr
          ? (widget.isTamil ? tamilScript : englishScript)
          : spokenMessage(_kind, widget.isTamil);
      try {
        await _tts.speak(text);
      } catch (_) {}
    }
  }

  Future<void> _complete() async {
    if (finished || !mounted) return;
    _ttsTimer?.cancel();
    setState(() {
      finished = true;
      progress = 1;
    });
    if (widget.isTest) {
      _handled = true;
      if (mounted) Navigator.of(context).pop(CallOutcome.test);
      return;
    }
    _handled = true;
    await FajrScheduler.markAwake(widget.info!);
    if (mounted) Navigator.of(context).pop(CallOutcome.awake);
  }

  Future<void> _cut() async {
    if (_handled) return;
    _handled = true;
    _ttsTimer?.cancel();
    await _ringPlayer.stop();
    await _voicePlayer.stop();
    await _tts.stop();
    if (!widget.isTest) {
      await Alarm.stop(widget.alarmId);
      await FajrScheduler.pushRemainingAttempts(
          widget.info!, const Duration(minutes: kRetryGapMinutes));
    }
    if (mounted) {
      Navigator.of(context)
          .pop(widget.isTest ? CallOutcome.test : CallOutcome.notFinished);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.isTamil;
    final info = widget.info;
    return PopScope(
      canPop: false, // back button must not silently dismiss the call
      child: Scaffold(
        backgroundColor: const Color(0xFF04120E),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  children: [
                    const SizedBox(height: 20),
                    Text(
                      info == null
                          ? (t ? 'டெஸ்ட் கால்' : 'Test call')
                          : info.isFinal
                          ? (widget.companions
                              ? (t
                                  ? '🚨 தோழர்களுக்கு அலர்ட் அனுப்பப்பட்டது'
                                  : '🚨 Your companions have been alerted')
                              : (t ? '🚨 கடைசி அழைப்பு! எழுந்திருங்கள்' : '🚨 Last call! Wake up'))
                          : (t
                              ? 'அழைப்பு ${info.attempt} / ${info.total}'
                              : 'Call ${info.attempt} / ${info.total}'),
                      style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 14),
                    ),
                    const SizedBox(height: 16),
                    const CircleAvatar(
                      radius: 54,
                      backgroundColor: Color(0xFF0D2B22),
                      child: Icon(Icons.mosque, size: 54, color: Color(0xFFD4AF37)),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      callTitle(_kind, t),
                      style: const TextStyle(
                          fontSize: 32, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      answered
                          ? (t
                              ? 'முழுமையாகக் கேளுங்கள். பாதியில் நிறுத்தினால் 2 நிமிடத்தில் மீண்டும் அழைக்கும்.'
                              : 'Listen completely. If you stop early, it calls again in 2 minutes.')
                          : callTagline(_kind, t),
                      style: const TextStyle(color: Colors.white70, fontSize: 16),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
                if (answered)
                  Column(
                    children: [
                      LinearProgressIndicator(
                        value: progress,
                        minHeight: 10,
                        backgroundColor: Colors.white12,
                        color: const Color(0xFFD4AF37),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '${(progress * 100).toInt()}%',
                        style: const TextStyle(
                            color: Color(0xFFD4AF37), fontSize: 22, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    FloatingActionButton.large(
                      heroTag: 'cut',
                      backgroundColor: Colors.redAccent,
                      onPressed: _cut,
                      child: const Icon(Icons.call_end, color: Colors.white, size: 36),
                    ),
                    if (!answered)
                      FloatingActionButton.large(
                        heroTag: 'answer',
                        backgroundColor: const Color(0xFF10B981),
                        onPressed: _answer,
                        child: const Icon(Icons.call, color: Colors.white, size: 36),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
