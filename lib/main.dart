import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:adhan/adhan.dart';
import 'package:geolocator/geolocator.dart';
import 'package:alarm/alarm.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Alarm.init();
  runApp(const FajrCallApp());
}

class FajrCallApp extends StatelessWidget {
  const FajrCallApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Fajr Call',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF061A14),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFD4AF37),
          secondary: Color(0xFF10B981),
          surface: Color(0xFF0D2B22),
        ),
      ),
      home: const HomeScreen(),
    );
  }
}

Future<bool> _assetExists(String assetPath) async {
  try {
    await rootBundle.load(assetPath);
    return true;
  } catch (_) {
    return false;
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool isTamil = true;
  bool alarmEnabled = false;
  int maxRetries = 3;
  int preFajrMinutes = 0;
  int streakCount = 0;
  String selectedRingtone = 'adhan_makkah'; // 'adhan_makkah', 'adhan_madinah', 'heavy'
  String locationName = 'Nagapattinam';
  double lat = 10.7672;
  double lng = 79.8449;
  DateTime? nextFajrTime;
  String buddyPhone = '';
  String? playingPreview;
  StreamSubscription<AlarmSettings>? _ringSubscription;

  final TextEditingController _buddyController = TextEditingController();
  final AudioPlayer _previewPlayer = AudioPlayer();

  @override
  void initState() {
    super.initState();
    _loadPrefs();
    _ringSubscription = Alarm.ringStream.stream.listen((alarmSettings) {
      _openIncomingCallScreen(alarmSettings.id, 1, isTestCall: false);
    });
  }

  @override
  void dispose() {
    _ringSubscription?.cancel();
    _buddyController.dispose();
    _previewPlayer.dispose();
    super.dispose();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      isTamil = prefs.getBool('isTamil') ?? true;
      alarmEnabled = prefs.getBool('alarmEnabled') ?? false;
      maxRetries = prefs.getInt('maxRetries') ?? 3;
      preFajrMinutes = prefs.getInt('preFajrMinutes') ?? 0;
      streakCount = prefs.getInt('streakCount') ?? 0;
      selectedRingtone = prefs.getString('selectedRingtone') ?? 'adhan_makkah';
      lat = prefs.getDouble('lat') ?? 10.7672;
      lng = prefs.getDouble('lng') ?? 79.8449;
      locationName = prefs.getString('locationName') ?? 'Nagapattinam';
      buddyPhone = prefs.getString('buddyPhone') ?? '';
      _buddyController.text = buddyPhone;
      nextFajrTime = _calculateFajr(lat, lng, preFajrMinutes);
    });
  }

  Future<void> _savePrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isTamil', isTamil);
    await prefs.setBool('alarmEnabled', alarmEnabled);
    await prefs.setInt('maxRetries', maxRetries);
    await prefs.setInt('preFajrMinutes', preFajrMinutes);
    await prefs.setInt('streakCount', streakCount);
    await prefs.setString('selectedRingtone', selectedRingtone);
    await prefs.setDouble('lat', lat);
    await prefs.setDouble('lng', lng);
    await prefs.setString('locationName', locationName);
    await prefs.setString('buddyPhone', buddyPhone);
  }

  Future<String> _resolveRingtoneAsset(String key) async {
    if (key == 'adhan_makkah') {
      if (await _assetExists('assets/audio/adhan_makkah.mp3')) {
        return 'assets/audio/adhan_makkah.mp3';
      }
      return 'assets/audio/adhan_makkah.wav';
    } else if (key == 'adhan_madinah') {
      if (await _assetExists('assets/audio/adhan_madinah.mp3')) {
        return 'assets/audio/adhan_madinah.mp3';
      }
      return 'assets/audio/adhan_makkah.wav';
    } else {
      if (await _assetExists('assets/audio/heavy_alarm.mp3')) {
        return 'assets/audio/heavy_alarm.mp3';
      }
      return 'assets/audio/heavy_alarm.wav';
    }
  }

  Future<void> _togglePreview(String key) async {
    if (playingPreview == key) {
      await _previewPlayer.stop();
      setState(() => playingPreview = null);
      return;
    }
    await _previewPlayer.stop();
    final fullPath = await _resolveRingtoneAsset(key);
    final relativePath = fullPath.replaceFirst('assets/', '');
    await _previewPlayer.setVolume(1.0);
    await _previewPlayer.setReleaseMode(ReleaseMode.loop);
    await _previewPlayer.play(AssetSource(relativePath));
    setState(() => playingPreview = key);
  }

  DateTime _calculateFajr(double latitude, double longitude, int offsetMins) {
    final coordinates = Coordinates(latitude, longitude);
    final params = CalculationMethod.karachi.getParameters();
    params.madhab = Madhab.shafi;
    final prayerTimes = PrayerTimes.today(coordinates, params);
    DateTime fajr = prayerTimes.fajr.subtract(Duration(minutes: offsetMins));
    if (fajr.isBefore(DateTime.now())) {
      final tomorrow = DateComponents.from(DateTime.now().add(const Duration(days: 1)));
      final tomorrowPrayers = PrayerTimes(coordinates, tomorrow, params);
      fajr = tomorrowPrayers.fajr.subtract(Duration(minutes: offsetMins));
    }
    return fajr;
  }

  Future<void> _detectGPS() async {
    LocationPermission perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      _showSnack(isTamil ? 'GPS அனுமதி தேவை' : 'GPS Permission required');
      return;
    }
    final pos = await Geolocator.getCurrentPosition();
    setState(() {
      lat = pos.latitude;
      lng = pos.longitude;
      locationName = 'GPS (${lat.toStringAsFixed(2)}, ${lng.toStringAsFixed(2)})';
      nextFajrTime = _calculateFajr(lat, lng, preFajrMinutes);
    });
    await _savePrefs();
    if (alarmEnabled) await _scheduleAlarm();
    _showSnack(isTamil ? 'இடம் & ஃபஜர் நேரம் புதுப்பிக்கப்பட்டது' : 'Location & Fajr time updated');
  }

  Future<void> _requestBatteryAndNotification() async {
    await Permission.notification.request();
    await Permission.ignoreBatteryOptimizations.request();
    _showSnack(isTamil ? 'அலாரம் தடையின்றி வேலை செய்ய அனுமதி வழங்கப்பட்டது!' : 'Permissions granted for reliable alarms!');
  }

  Future<void> _scheduleAlarm() async {
    final target = _calculateFajr(lat, lng, preFajrMinutes);
    final audioPath = await _resolveRingtoneAsset(selectedRingtone);

    final settings = AlarmSettings(
      id: 101,
      dateTime: target,
      assetAudioPath: audioPath,
      loopAudio: true,
      vibrate: true,
      volume: 1.0,
      fadeDuration: 5.0,
      androidFullScreenIntent: true,
      notificationSettings: NotificationSettings(
        title: isTamil ? 'ஃபஜர் கால் (Fajr Call)' : 'Fajr Call',
        body: isTamil ? 'தூக்கத்தை விட தொழுகை மேலானது!' : 'Prayer is better than sleep!',
        stopButton: isTamil ? 'கால் எடு' : 'Answer',
      ),
    );
    await Alarm.set(alarmSettings: settings);
    setState(() {
      nextFajrTime = target;
      alarmEnabled = true;
    });
    await _savePrefs();
  }

  Future<void> _toggleAlarm(bool value) async {
    if (value) {
      await _scheduleAlarm();
      _showSnack(isTamil ? 'ஃபஜர் கால் இயக்கப்பட்டது!' : 'Fajr Call Activated!');
    } else {
      await Alarm.stop(101);
      setState(() => alarmEnabled = false);
      await _savePrefs();
      _showSnack(isTamil ? 'ஃபஜர் கால் நிறுத்தப்பட்டது' : 'Fajr Call Turned Off');
    }
  }

  Future<void> _callBuddyNow() async {
    final num = _buddyController.text.trim();
    if (num.isEmpty) {
      _showSnack(isTamil ? 'முதலில் நண்பர் எண்ணை உள்ளிடவும்' : 'Please enter buddy number first');
      return;
    }
    final uri = Uri(scheme: 'tel', path: num);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      _showSnack(isTamil ? 'கால் செய்ய முடியவில்லை' : 'Could not open dialer');
    }
  }

  Future<void> _whatsappBuddyNow() async {
    final raw = _buddyController.text.trim().replaceAll(RegExp(r'[^0-9]'), '');
    if (raw.isEmpty) {
      _showSnack(isTamil ? 'முதலில் நண்பர் எண்ணை உள்ளிடவும்' : 'Please enter buddy number first');
      return;
    }
    final text = Uri.encodeComponent(isTamil
        ? 'அஸ்ஸலாமு அலைக்கும்! நான் இன்னும் ஃபஜருக்கு எழவில்லை. தயவுசெய்து ஒரு கால் செய்து எழுப்பிவிடுங்கள்!'
        : 'Assalamu Alaikum! I missed my Fajr alarm. Please call and wake me up!');
    final uri = Uri.parse('https://wa.me/$raw?text=$text');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      _showSnack(isTamil ? 'WhatsApp திறக்க முடியவில்லை' : 'Could not open WhatsApp');
    }
  }

  void _openIncomingCallScreen(int alarmId, int attempt, {bool isTestCall = true}) async {
    await _previewPlayer.stop();
    setState(() => playingPreview = null);
    final ringtonePath = await _resolveRingtoneAsset(selectedRingtone);

    if (!mounted) return;
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => IncomingCallScreen(
          alarmId: alarmId,
          attempt: attempt,
          maxRetries: maxRetries,
          isTamil: isTamil,
          buddyPhone: buddyPhone,
          ringtoneAssetPath: ringtonePath,
          isTestCall: isTestCall,
        ),
      ),
    );
    if (result == true) {
      setState(() => streakCount += 1);
      await _savePrefs();
      _showSnack(isTamil
          ? 'மாஷா அல்லாஹ்! தொடர் சாதனை: $streakCount நாட்கள்'
          : 'Masha Allah! Fajr Streak: $streakCount days');
    }
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: const Color(0xFF0D2B22)),
    );
  }

  String _formatTime(DateTime? dt) {
    if (dt == null) return '--:--';
    final h = dt.hour > 12 ? dt.hour - 12 : (dt.hour == 0 ? 12 : dt.hour);
    final m = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '$h:$m $ampm';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF061A14),
        elevation: 0,
        title: Row(
          children: [
            const Icon(Icons.mosque, color: Color(0xFFD4AF37)),
            const SizedBox(width: 8),
            Text(
              isTamil ? 'ஃபஜர் கால்' : 'Fajr Call',
              style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFD4AF37)),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              setState(() => isTamil = !isTamil);
              _savePrefs();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFFD4AF37)),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                isTamil ? 'EN' : 'தமிழ்',
                style: const TextStyle(color: Color(0xFFD4AF37), fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        bottom: true,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
          children: [
            // Main Fajr Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0D2B22), Color(0xFF0A3D2E)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFD4AF37).withOpacity(0.4)),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isTamil ? 'அடுத்த ஃபஜர் கால்' : 'Next Fajr Call',
                        style: const TextStyle(color: Colors.white70, fontSize: 14),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD4AF37).withOpacity(0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          isTamil ? '🔥 $streakCount நாள் தொடர்' : '🔥 $streakCount Day Streak',
                          style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _formatTime(nextFajrTime),
                    style: const TextStyle(fontSize: 44, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.location_on, size: 16, color: Color(0xFFD4AF37)),
                      const SizedBox(width: 4),
                      Text(locationName, style: const TextStyle(color: Colors.white70)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      ElevatedButton.icon(
                        onPressed: _detectGPS,
                        icon: const Icon(Icons.my_location, size: 18),
                        label: Text(isTamil ? 'இடம் கண்டறி' : 'Detect GPS'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF144536),
                          foregroundColor: Colors.white,
                        ),
                      ),
                      Row(
                        children: [
                          Text(alarmEnabled ? (isTamil ? 'இயக்கத்தில்' : 'ON') : (isTamil ? 'ஆஃப்' : 'OFF')),
                          Switch(
                            value: alarmEnabled,
                            activeColor: const Color(0xFFD4AF37),
                            onChanged: _toggleAlarm,
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Test Call Button
            ElevatedButton.icon(
              onPressed: () => _openIncomingCallScreen(999, 1, isTestCall: true),
              icon: const Icon(Icons.call),
              label: Text(
                isTamil ? 'இப்போதே டெஸ்ட் கால் செய் (ரிங்டோன் உடன்)' : 'Test Fajr Call Now (With Ringtone)',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD4AF37),
                foregroundColor: const Color(0xFF061A14),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 16),

            // Pre-Fajr / Sehri Offset
            _buildSectionCard(
              title: isTamil ? 'முன்கூட்டியே எழுப்பு (தஹஜ்ஜுத் / ஸஹர்)' : 'Pre-Fajr / Sehri Offset',
              child: Wrap(
                spacing: 8,
                children: [0, 15, 30].map((mins) {
                  final selected = preFajrMinutes == mins;
                  return ChoiceChip(
                    label: Text(mins == 0
                        ? (isTamil ? 'சரியான நேரம்' : 'Exact Time')
                        : (isTamil ? '$mins நிமிடம் முன்பு' : '$mins mins early')),
                    selected: selected,
                    selectedColor: const Color(0xFFD4AF37),
                    labelStyle: TextStyle(color: selected ? Colors.black : Colors.white),
                    onSelected: (_) {
                      setState(() {
                        preFajrMinutes = mins;
                        nextFajrTime = _calculateFajr(lat, lng, preFajrMinutes);
                      });
                      _savePrefs();
                      if (alarmEnabled) _scheduleAlarm();
                    },
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 12),

            // Ringtone Selector with Preview Play Buttons
            _buildSectionCard(
              title: isTamil ? 'ரிங்டோன் தேர்வு (▶ அழுத்தி டெஸ்ட் செய்க)' : 'Ringtone (Tap ▶ to Preview)',
              child: Column(
                children: [
                  _buildRingtoneRow('adhan_makkah', isTamil ? 'மக்கா ஃபஜர் பாங்கு (Default)' : 'Makkah Fajr Adhan (Default)'),
                  _buildRingtoneRow('adhan_madinah', isTamil ? 'மதீனா ஃபஜர் பாங்கு' : 'Madinah Fajr Adhan'),
                  _buildRingtoneRow('heavy', isTamil ? 'ஹெவி அலாரம் ரிங் (100% MAX)' : 'Heavy Alarm Ring (100% MAX)'),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Retry Count
            _buildSectionCard(
              title: isTamil ? 'எத்தனை முறை கால் அடிக்க வேண்டும்?' : 'Number of Call Retries',
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [3, 4, 5].map((count) {
                  final selected = maxRetries == count;
                  return ChoiceChip(
                    label: Text('$count ${isTamil ? 'முறை' : 'Times'}'),
                    selected: selected,
                    selectedColor: const Color(0xFFD4AF37),
                    labelStyle: TextStyle(color: selected ? Colors.black : Colors.white),
                    onSelected: (_) {
                      setState(() => maxRetries = count);
                      _savePrefs();
                    },
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 12),

            // Wake-Up Buddy (Fixed with Save + Test Call + WhatsApp)
            _buildSectionCard(
              title: isTamil ? 'நண்பர் எழுப்பும் வசதி (Wake-Up Buddy)' : 'Wake-Up Buddy (Free)',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isTamil
                        ? 'நீங்கள் எழவில்லை என்றால் நண்பருக்கு கால்/WhatsApp அனுப்ப எண் சேமிக்கவும்:'
                        : 'Save a friend/family number to alert if you miss Fajr:',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _buddyController,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      hintText: '+91 9876543210',
                      filled: true,
                      fillColor: const Color(0xFF061A14),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.save, color: Color(0xFFD4AF37)),
                        onPressed: () {
                          FocusScope.of(context).unfocus();
                          setState(() => buddyPhone = _buddyController.text.trim());
                          _savePrefs();
                          _showSnack(isTamil ? '✅ நண்பர் எண் சேமிக்கப்பட்டது!' : '✅ Buddy number saved!');
                        },
                      ),
                    ),
                  ),
                  if (buddyPhone.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      isTamil ? '✅ சேமிக்கப்பட்டது: $buddyPhone' : '✅ Saved: $buddyPhone',
                      style: const TextStyle(color: Color(0xFF10B981), fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _callBuddyNow,
                          icon: const Icon(Icons.call, size: 16, color: Color(0xFFD4AF37)),
                          label: Text(isTamil ? 'டெஸ்ட் கால்' : 'Test Call', style: const TextStyle(color: Colors.white)),
                          style: OutlinedButton.styleFrom(side: const BorderSide(color: Color(0xFFD4AF37))),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _whatsappBuddyNow,
                          icon: const Icon(Icons.message, size: 16, color: Color(0xFF10B981)),
                          label: Text(isTamil ? 'WhatsApp அலர்ட்' : 'WhatsApp Alert', style: const TextStyle(color: Colors.white)),
                          style: OutlinedButton.styleFrom(side: const BorderSide(color: Color(0xFF10B981))),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 1-Tap Battery Check
            OutlinedButton.icon(
              onPressed: _requestBatteryAndNotification,
              icon: const Icon(Icons.verified_user, color: Color(0xFF10B981)),
              label: Text(
                isTamil ? '1-Tap பேட்டரி & நோட்டிபிகேஷன் சரிபார்ப்பு' : '1-Tap Battery & Notification Check',
                style: const TextStyle(color: Colors.white),
              ),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFF10B981)),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRingtoneRow(String key, String label) {
    final isPlaying = playingPreview == key;
    return Row(
      children: [
        Expanded(
          child: RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            title: Text(label, style: const TextStyle(fontSize: 14)),
            value: key,
            groupValue: selectedRingtone,
            activeColor: const Color(0xFFD4AF37),
            onChanged: (v) {
              setState(() => selectedRingtone = v!);
              _savePrefs();
            },
          ),
        ),
        IconButton(
          icon: Icon(
            isPlaying ? Icons.stop_circle : Icons.play_circle_fill,
            color: isPlaying ? Colors.redAccent : const Color(0xFFD4AF37),
            size: 30,
          ),
          onPressed: () => _togglePreview(key),
        ),
      ],
    );
  }

  Widget _buildSectionCard({required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0D2B22),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFD4AF37))),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class IncomingCallScreen extends StatefulWidget {
  final int alarmId;
  final int attempt;
  final int maxRetries;
  final bool isTamil;
  final String buddyPhone;
  final String ringtoneAssetPath;
  final bool isTestCall;

  const IncomingCallScreen({
    super.key,
    required this.alarmId,
    required this.attempt,
    required this.maxRetries,
    required this.isTamil,
    required this.buddyPhone,
    required this.ringtoneAssetPath,
    required this.isTestCall,
  });

  @override
  State<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends State<IncomingCallScreen> {
  bool answered = false;
  double progress = 0.0;
  Timer? _progressTimer;
  final FlutterTts _tts = FlutterTts();
  final AudioPlayer _ringPlayer = AudioPlayer();
  final AudioPlayer _voicePlayer = AudioPlayer();

  final String tamilScript =
      'தூக்கத்தை விட தொழுகை மேலானது. தூக்கத்தை விட தொழுகை மேலானது. எழுந்திருங்கள்! உங்கள் துஆவுக்காக அல்லாஹ் காத்துக் கொண்டிருக்கிறான். ஃபஜர் நேரம் ஆகிவிட்டது, எழுந்து தொழுகைக்குத் தயாராகுங்கள். இறைவனின் அன்பும் கருணையும் உங்களை வந்தடையட்டும்.';

  final String englishScript =
      'Prayer is better than sleep. Prayer is better than sleep. Wake up! Allah is waiting for your dua. It is Fajr time, rise and prepare for prayer. May the love and mercy of Allah reach you.';

  @override
  void initState() {
    super.initState();
    _startRinging();
  }

  Future<void> _startRinging() async {
    // Play ringtone immediately on Test Call (or as backup on real call)
    if (widget.isTestCall) {
      final relPath = widget.ringtoneAssetPath.replaceFirst('assets/', '');
      await _ringPlayer.setVolume(1.0);
      await _ringPlayer.setReleaseMode(ReleaseMode.loop);
      await _ringPlayer.play(AssetSource(relPath));
    }
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    _ringPlayer.dispose();
    _voicePlayer.dispose();
    _tts.stop();
    super.dispose();
  }

  Future<void> _answerCall() async {
    await _ringPlayer.stop();
    if (widget.alarmId != 999) {
      await Alarm.stop(widget.alarmId);
    }
    setState(() => answered = true);

    // Check if custom MP3 voice exists in assets/audio/
    final customVoice = widget.isTamil
        ? 'assets/audio/voice_ta_male.mp3'
        : 'assets/audio/voice_en_male.mp3';

    if (await _assetExists(customVoice)) {
      await _voicePlayer.setVolume(1.0);
      await _voicePlayer.play(AssetSource(customVoice.replaceFirst('assets/', '')));
    } else {
      await _tts.setLanguage(widget.isTamil ? 'ta-IN' : 'en-US');
      await _tts.setPitch(1.0); // Natural clear voice (no distortion)
      await _tts.setSpeechRate(0.46);
      await _tts.setVolume(1.0);
      _tts.speak(widget.isTamil ? tamilScript : englishScript);
    }

    const totalTicks = 150;
    int tick = 0;
    _progressTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      tick++;
      if (mounted) setState(() => progress = tick / totalTicks);
      if (tick >= totalTicks) {
        timer.cancel();
        _tts.stop();
        _voicePlayer.stop();
        if (mounted) Navigator.pop(context, true);
      }
    });
  }

  Future<void> _declineOrCutEarly() async {
    _progressTimer?.cancel();
    await _ringPlayer.stop();
    await _voicePlayer.stop();
    await _tts.stop();
    if (widget.alarmId != 999) {
      await Alarm.stop(widget.alarmId);
    }

    if (!widget.isTestCall && widget.attempt < widget.maxRetries) {
      final retryTime = DateTime.now().add(const Duration(minutes: 3));
      await Alarm.set(
        alarmSettings: AlarmSettings(
          id: 102,
          dateTime: retryTime,
          assetAudioPath: widget.ringtoneAssetPath,
          loopAudio: true,
          vibrate: true,
          volume: 1.0,
          fadeDuration: 3.0,
          androidFullScreenIntent: true,
          notificationSettings: NotificationSettings(
            title: widget.isTamil ? 'ஃபஜர் கால் (மீண்டும் அழைப்பு)' : 'Fajr Call (Retry)',
            body: widget.isTamil ? 'எழுந்திருங்கள்! தொழுகை நேரம்!' : 'Wake up! Time for Fajr!',
          ),
        ),
      );
    } else if (!widget.isTestCall && widget.buddyPhone.isNotEmpty) {
      final uri = Uri(scheme: 'tel', path: widget.buddyPhone);
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    if (mounted) Navigator.pop(context, false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
                    widget.isTamil
                        ? 'அழைப்பு ${widget.attempt} / ${widget.maxRetries}'
                        : 'Call Attempt ${widget.attempt} / ${widget.maxRetries}',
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
                    widget.isTamil ? 'ஃபஜர் கால்' : 'Fajr Call',
                    style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    answered
                        ? (widget.isTamil ? 'முழுமையாகக் கேளுங்கள்...' : 'Listen completely to dismiss...')
                        : (widget.isTamil ? 'தூக்கத்தை விட தொழுகை மேலானது' : 'Prayer is better than sleep'),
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
                      style: const TextStyle(color: Color(0xFFD4AF37), fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  FloatingActionButton.large(
                    heroTag: 'cut',
                    backgroundColor: Colors.redAccent,
                    onPressed: _declineOrCutEarly,
                    child: const Icon(Icons.call_end, color: Colors.white, size: 36),
                  ),
                  if (!answered)
                    FloatingActionButton.large(
                      heroTag: 'answer',
                      backgroundColor: const Color(0xFF10B981),
                      onPressed: _answerCall,
                      child: const Icon(Icons.call, color: Colors.white, size: 36),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
