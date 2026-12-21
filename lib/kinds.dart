/// The three wake-up alarms. Fajr is the default; Sahar (Ramadan pre-dawn
/// meal) and Tahajjud (night prayer) are optional, each at a time the user
/// picks, with the same calls + companions chain.
///
/// Every morning of every alarm has its own "day" number, used for alarm ids
/// and on the server:
///   Fajr      yyyymmdd                 (e.g. 20261205)
///   Full test 30000000 + n             (always a Fajr test)
///   Sahar     40000000 + yymmdd-ish    (40000000 + yyyymmdd - 20000000)
///   Tahajjud  50000000 + ...
enum WakeKind { fajr, sahar, tahajjud }

const int _saharBase = 40000000;
const int _tahajjudBase = 50000000;

WakeKind kindOfDay(int day) {
  if (day >= _tahajjudBase) return WakeKind.tahajjud;
  if (day >= _saharBase) return WakeKind.sahar;
  return WakeKind.fajr;
}

int _ymd(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

int dayFor(WakeKind k, DateTime date) {
  final ymd = _ymd(date);
  switch (k) {
    case WakeKind.fajr:
      return ymd;
    case WakeKind.sahar:
      return _saharBase + ymd - 20000000;
    case WakeKind.tahajjud:
      return _tahajjudBase + ymd - 20000000;
  }
}

/// Separate alarm-id block per alarm type, so the same date never clashes.
int idSlotOfDay(int day) {
  if (day >= _tahajjudBase) return 3;
  if (day >= _saharBase) return 2;
  if (day >= 30000000) return 1; // full test
  return 0;
}

String kindName(WakeKind k, bool t) {
  switch (k) {
    case WakeKind.fajr:
      return t ? 'ஃபஜர்' : 'Fajr';
    case WakeKind.sahar:
      return t ? 'சஹர்' : 'Sahar';
    case WakeKind.tahajjud:
      return t ? 'தஹஜ்ஜுத்' : 'Tahajjud';
  }
}

/// "Fajr Call", "Sahar Call", ...
String callTitle(WakeKind k, bool t) => t ? '${kindName(k, t)} கால்' : '${kindName(k, t)} Call';

/// "for Fajr" in a sentence: "X has not woken up for Fajr".
String forKind(WakeKind k, bool t) {
  switch (k) {
    case WakeKind.fajr:
      return t ? 'ஃபஜருக்கு' : 'for Fajr';
    case WakeKind.sahar:
      return t ? 'சஹருக்கு' : 'for Sahar';
    case WakeKind.tahajjud:
      return t ? 'தஹஜ்ஜுத்துக்கு' : 'for Tahajjud';
  }
}

/// Short line under the call title.
String callTagline(WakeKind k, bool t) {
  switch (k) {
    case WakeKind.fajr:
      return t ? 'தூக்கத்தை விட தொழுகை மேலானது' : 'Prayer is better than sleep';
    case WakeKind.sahar:
      return t ? 'சஹர் உணவில் பரக்கத் உள்ளது' : 'There is blessing in Sahar';
    case WakeKind.tahajjud:
      return t ? 'இரவின் கடைசிப் பகுதியில் அல்லாஹ் அழைக்கிறான்' : 'Allah calls in the last part of the night';
  }
}

/// Spoken message (text-to-speech) for Sahar / Tahajjud. Fajr uses the
/// recorded voice files.
String spokenMessage(WakeKind k, bool t) {
  switch (k) {
    case WakeKind.sahar:
      return t
          ? 'சஹர் நேரம் ஆகிவிட்டது. எழுந்திருங்கள்! சஹர் உணவு உண்ணுங்கள், அதில் பரக்கத் இருக்கிறது. அல்லாஹ் உங்கள் நோன்பை ஏற்றுக்கொள்வானாக.'
          : 'It is Sahar time. Wake up! Eat your Sahar, there is blessing in it. May Allah accept your fast.';
    case WakeKind.tahajjud:
      return t
          ? 'தஹஜ்ஜுத் நேரம் ஆகிவிட்டது. எழுந்திருங்கள்! இரவின் கடைசிப் பகுதியில் அல்லாஹ் உங்கள் துஆவை ஏற்கக் காத்திருக்கிறான். எழுந்து தொழுங்கள்.'
          : 'It is Tahajjud time. Wake up! In the last part of the night Allah waits to answer your dua. Rise and pray.';
    case WakeKind.fajr:
      return t
          ? 'தூக்கத்தை விட தொழுகை மேலானது. எழுந்திருங்கள்! ஃபஜர் நேரம் ஆகிவிட்டது.'
          : 'Prayer is better than sleep. Wake up! It is Fajr time.';
  }
}

/// Dua on waking up (Sahih al-Bukhari 6312), shown after the call.
const String wakeDuaArabic =
    'الْحَمْدُ لِلَّهِ الَّذِي أَحْيَانَا بَعْدَ مَا أَمَاتَنَا وَإِلَيْهِ النُّشُورُ';
const String wakeDuaTamilReading =
    'அல்ஹம்து லில்லாஹில்லதீ அஹ்யானா பஃத மா அமாதனா வ இலைஹின் நுஷூர்';
const String wakeDuaTamilMeaning =
    'எங்களை மரணிக்கச் செய்த (தூங்கச் செய்த) பின் உயிர்ப்பித்த (எழுப்பிய) அல்லாஹ்வுக்கே எல்லாப் புகழும். அவனிடமே (நாம்) திரும்பிச் செல்ல வேண்டியுள்ளது.';
const String wakeDuaEnglishReading =
    'Alhamdu lillahil-ladhi ahyana ba\'da ma amatana wa ilaihin-nushur';
const String wakeDuaEnglishMeaning =
    'All praise is for Allah, who gave us life after having taken it from us (sleep), and to Him is the return.';
const String wakeDuaSource = 'Sahih al-Bukhari 6312';
