import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../buddy_api.dart';
import '../buddy_watch.dart';
import '../config.dart';
import '../health.dart';
import '../scheduler.dart';
import '../store.dart';
import 'info_screen.dart';
import 'phone_ready_card.dart';
import 'setup_screen.dart';
import 'ui.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.store});
  final AppStore store;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with WidgetsBindingObserver {
  AppStore get s => widget.store;
  late final BuddyApi api = BuddyApi(s);
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _buddyCode = TextEditingController();
  List<BuddyPerson> myBuddies = [];
  List<BuddyPerson> watching = [];
  bool loading = true;
  bool busy = false;
  String? error;
  List<HealthItem> health = [];

  bool get t => s.isTamil;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _name.text = s.myName;
    _phone.text = s.myPhone;
    _load();
    _checkHealth();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from a system settings page: re-check the permissions.
    if (state == AppLifecycleState.resumed) _checkHealth();
  }

  Future<void> _checkHealth() async {
    final h = await Health.check();
    if (mounted) setState(() => health = h);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _name.dispose();
    _phone.dispose();
    _buddyCode.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final (mine, w) = await api.overview();
      if (!mounted) return;
      setState(() {
        myBuddies = mine;
        watching = w;
      });
      // I may have just become someone's buddy: keep watching for them.
      BuddyWatch.checkAndReschedule();
    } on BuddyApiException catch (e) {
      if (mounted) setState(() => error = _err(e.code));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String _err(String code) {
    switch (code) {
      case 'network':
        return t ? 'இணைய இணைப்பு இல்லை. மீண்டும் முயற்சிக்கவும்.' : 'No internet. Please try again.';
      case 'buddy_not_found':
        return t ? 'இந்த கோட் கிடைக்கவில்லை. சரியாக உள்ளதா பாருங்கள்.' : 'Code not found. Please check it.';
      case 'too_many_buddies':
        return t ? 'அதிகபட்சம் 3 தோழர்கள் மட்டும்.' : 'Maximum 3 companions.';
      case 'self_buddy':
        return t ? 'உங்கள் சொந்த கோட்டை சேர்க்க முடியாது.' : 'You cannot add your own code.';
      default:
        return t ? 'பிழை ($code). மீண்டும் முயற்சிக்கவும்.' : 'Error ($code). Please try again.';
    }
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: const Color(0xFF0D2B22)));
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } on BuddyApiException catch (e) {
      _snack(_err(e.code));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _saveProfile() => _run(() async {
        FocusScope.of(context).unfocus();
        s.myName = _name.text.trim();
        s.myPhone = _phone.text.trim();
        await api.saveProfile();
        if (mounted) setState(() {});
        _snack(t ? '✅ சேமிக்கப்பட்டது' : '✅ Saved');
      });

  Future<void> _deleteMyData() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t ? 'என் தகவல்களை நீக்கவா?' : 'Delete my data?'),
        content: Text(t
            ? 'சர்வரில் உள்ள உங்கள் பெயர், ஃபோன் நம்பர், தோழர் இணைப்புகள், அலாரம் நேரங்கள் அனைத்தும் நிரந்தரமாக நீக்கப்படும். உங்கள் தோழர்களுக்கு இனி அலர்ட் போகாது. ஃபஜர் அலாரம் உங்கள் ஃபோனில் வழக்கம் போல் வேலை செய்யும்.'
            : 'Your name, phone number, companion links and alarm times on our server will be deleted permanently. Companions will no longer get alerts for you. Your Fajr alarm on this phone keeps working.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t ? 'வேண்டாம்' : 'Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(t ? 'நீக்கு' : 'Delete', style: const TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      await api.deleteMe();
      s.myCode = '';
      s.myName = '';
      s.myPhone = '';
      await s.setSentToken('');
      _name.clear();
      _phone.clear();
      if (mounted) setState(() { myBuddies = []; watching = []; });
      _snack(t ? '✅ உங்கள் தகவல்கள் நீக்கப்பட்டன' : '✅ Your data was deleted');
    });
  }

  Future<void> _addBuddy() => _run(() async {
        final code = _buddyCode.text.trim().toUpperCase();
        if (code.length != 6) {
          _snack(t ? '6 எழுத்து கோட் போடுங்கள்' : 'Enter the 6-letter code');
          return;
        }
        FocusScope.of(context).unfocus();
        final name = await api.addBuddy(code);
        _buddyCode.clear();
        _snack(t ? '✅ ${name.isEmpty ? code : name} சேர்க்கப்பட்டார்' : '✅ Added ${name.isEmpty ? code : name}');
        await _load();
      });

  Future<void> _removeBuddy(BuddyPerson p) => _run(() async {
        await api.removeBuddy(p.code);
        await _load();
      });

  Future<void> _shareCode() async {
    final code = s.myCode;
    if (code.isEmpty) return;
    final name = s.myName.isEmpty ? '' : ' (${s.myName})';
    final text = Uri.encodeComponent(t
        ? 'அஸ்ஸலாமு அலைக்கும்! 🌙\n\nநான்$name ஃபஜருக்கு எழ "Ezy Fajrcall" ஆப் பயன்படுத்துகிறேன். நான் எழவில்லை என்றால் என்னை எழுப்ப நீங்கள் என் தோழராக இருக்க முடியுமா?\n\n1️⃣ ஆப் டவுன்லோட்: $kDownloadUrl\n2️⃣ ஆப் → ⚙️ Settings → "தோழரை சேர்க்க" → இந்த கோட் போடுங்கள்: *$code*\n\nஜஸாக்கல்லாஹு ஹைரன் 🤲'
        : 'Assalamu Alaikum! 🌙\n\nI$name use the "Ezy Fajrcall" app to wake up for Fajr. Will you be my companion and wake me if I miss it?\n\n1️⃣ Download: $kDownloadUrl\n2️⃣ App → ⚙️ Settings → "Add a companion" → enter my code: *$code*\n\nJazakAllahu khairan 🤲');
    await launchUrl(Uri.parse('https://wa.me/?text=$text'),
        mode: LaunchMode.externalApplication);
  }

  Future<void> _setAttempts(int n) async {
    s.attempts = n;
    setState(() {});
    if (s.masterOn) await FajrScheduler.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF061A14),
        title: Text(t ? 'அமைப்புகள்' : 'Settings',
            style: const TextStyle(color: Color(0xFFD4AF37))),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 60),
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 6),
                child: Text(t ? 'ஃபோன் அனுமதிகள்' : 'Phone permissions',
                    style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFD4AF37))),
              ),
              PhoneReadyCard(
                health: health,
                isTamil: t,
                onFix: (id) async {
                  await Health.fix(id);
                  await _checkHealth();
                },
                onOpenSetup: () async {
                  await Navigator.push(context,
                      MaterialPageRoute<bool>(builder: (_) => const SetupScreen()));
                  await _checkHealth();
                },
                onOpenInfo: () => Navigator.push(context,
                    MaterialPageRoute<void>(builder: (_) => InfoScreen(isTamil: t))),
              ),
              const SizedBox(height: 12),
              sectionCard(
                title: t ? 'தோழர்கள் (Companions) – எழுப்பும் வசதி' : 'Companions (தோழர்கள்) – wake-up help',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t
                          ? 'நீங்கள் எல்லா அழைப்புகளையும் எடுக்கவில்லை என்றால், நீங்கள் தேர்ந்தெடுத்த தோழர்களின் ஃபோனில் (அவர்களிடமும் இந்த ஆப் இருக்க வேண்டும்) உடனே அலர்ட் வரும். அவர்கள் உங்களுக்கு கால் செய்து எழுப்புவார்கள். இலவசம் – இன்டர்நெட் மட்டும் போதும்.'
                          : 'If you miss all calls, the companions you choose (they need this app too) get an alert on their phone right away, so they can call and wake you. Free – only internet needed.',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    Text(t ? 'உங்கள் தோழர் கோட்' : 'Your companion code',
                        style: const TextStyle(color: Colors.white70)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        SelectableText(
                          s.myCode.isEmpty ? '------' : s.myCode,
                          style: const TextStyle(
                              fontSize: 30, letterSpacing: 4, fontWeight: FontWeight.bold, color: Color(0xFFD4AF37)),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Copy',
                          icon: const Icon(Icons.copy, color: Colors.white70),
                          onPressed: s.myCode.isEmpty
                              ? null
                              : () {
                                  Clipboard.setData(ClipboardData(text: s.myCode));
                                  _snack(t ? 'காப்பி செய்யப்பட்டது' : 'Copied');
                                },
                        ),
                        IconButton(
                          tooltip: 'WhatsApp',
                          icon: const Icon(Icons.share, color: Color(0xFF10B981)),
                          onPressed: s.myCode.isEmpty ? null : _shareCode,
                        ),
                      ],
                    ),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: s.myCode.isEmpty ? null : _shareCode,
                        icon: const Icon(Icons.chat),
                        label: Text(t ? 'WhatsApp-ல் தோழரை அழைக்க' : 'Invite a companion on WhatsApp'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF25D366),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _name,
                      decoration: inputDeco(t ? 'உங்கள் பெயர் (தோழருக்கு தெரியும்)' : 'Your name (shown to companions)'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      decoration: inputDeco(t ? 'உங்கள் ஃபோன் நம்பர் (தோழர் கால் செய்ய)' : 'Your phone number (so companions can call you)'),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: ElevatedButton.icon(
                        onPressed: busy ? null : _saveProfile,
                        icon: const Icon(Icons.save),
                        label: Text(t ? 'சேமி' : 'Save'),
                        style: goldButton(),
                      ),
                    ),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        TextButton.icon(
                          onPressed: () => launchUrl(Uri.parse(kPrivacyUrl),
                              mode: LaunchMode.externalApplication),
                          icon: const Icon(Icons.privacy_tip_outlined, size: 18, color: Colors.white54),
                          label: Text(t ? 'தனியுரிமைக் கொள்கை' : 'Privacy policy',
                              style: const TextStyle(color: Colors.white54, fontSize: 12)),
                        ),
                        TextButton.icon(
                          onPressed: busy || s.myCode.isEmpty ? null : _deleteMyData,
                          icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                          label: Text(t ? 'என் தகவல்களை நீக்கு' : 'Delete my data',
                              style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                        ),
                      ],
                    ),
                    const Divider(height: 28, color: Colors.white24),
                    Text(t ? 'தோழரை சேர்க்க (அவர்களின் கோட்)' : 'Add a companion (their code)',
                        style: const TextStyle(color: Colors.white70)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _buddyCode,
                            textCapitalization: TextCapitalization.characters,
                            maxLength: 6,
                            decoration: inputDeco('AB12CD').copyWith(counterText: ''),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: busy ? null : _addBuddy,
                          style: goldButton(),
                          child: Text(t ? 'சேர்' : 'Add'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (loading)
                      const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator()))
                    else if (error != null)
                      Row(children: [
                        Expanded(child: Text(error!, style: const TextStyle(color: Colors.redAccent))),
                        TextButton(onPressed: _load, child: Text(t ? 'மீண்டும்' : 'Retry')),
                      ])
                    else ...[
                      Text(
                        t ? 'என்னை எழுப்பும் தோழர்கள் (${myBuddies.length}/3)' : 'My companions (${myBuddies.length}/3)',
                        style: const TextStyle(color: Color(0xFFD4AF37), fontWeight: FontWeight.bold),
                      ),
                      if (myBuddies.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(t ? 'இன்னும் யாரும் இல்லை. 2-3 தோழர்களை சேர்க்கவும்.' : 'None yet. Add 2-3 companions.',
                              style: const TextStyle(color: Colors.white54)),
                        ),
                      if (myBuddies.isNotEmpty)
                        Text(
                          t
                              ? 'வரிசைப்படி அலர்ட்: 1வது தோழர் முதலில். 2 நிமிடத்தில் அவர் "கால் செய்" அழுத்தவில்லை என்றால் 2வது, பிறகு 3வது (அதிகபட்சம் 3).'
                              : 'Alerted in order: companion 1 first. If they don\'t press "Call now" within 2 minutes: companion 2, then companion 3 (max 3).',
                          style: const TextStyle(color: Colors.white54, fontSize: 11),
                        ),
                      ...myBuddies.indexed.map((e) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: CircleAvatar(
                              radius: 14,
                              backgroundColor: const Color(0xFF10B981),
                              child: Text('${e.$1 + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                            ),
                            title: Text(e.$2.name.isEmpty ? e.$2.code : e.$2.name),
                            subtitle: Text(e.$2.code),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                              onPressed: busy ? null : () => _removeBuddy(e.$2),
                            ),
                          )),
                      const SizedBox(height: 8),
                      Text(
                        t ? 'நான் எழுப்ப வேண்டியவர்கள்' : 'I am companion for',
                        style: const TextStyle(color: Color(0xFFD4AF37), fontWeight: FontWeight.bold),
                      ),
                      if (watching.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(t ? 'யாரும் இல்லை' : 'Nobody yet', style: const TextStyle(color: Colors.white54)),
                        ),
                      ...watching.map((p) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.notifications_active, color: Color(0xFFD4AF37)),
                            title: Text(p.name.isEmpty ? p.code : p.name),
                            subtitle: Text(p.code),
                          )),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              sectionCard(
                title: t ? 'எத்தனை முறை கால் அடிக்க வேண்டும்?' : 'How many calls?',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      children: kAttemptChoices.map((n) {
                        final sel = s.attempts == n;
                        return ChoiceChip(
                          label: Text('$n ${t ? 'முறை' : 'times'}'),
                          selected: sel,
                          selectedColor: const Color(0xFFD4AF37),
                          labelStyle: TextStyle(color: sel ? Colors.black : Colors.white),
                          onSelected: (_) => _setAttempts(n),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      t
                          ? 'ஒவ்வொரு அழைப்பும் 1 நிமிடம் ரிங் ஆகும். எடுக்கவில்லை / பாதியில் நிறுத்தினால் 2 நிமிடத்தில் மீண்டும் அழைக்கும். கடைசி அழைப்பும் தவறினால் தோழர்களுக்கு அலர்ட்.'
                          : 'Each call rings for 1 minute. Missed or stopped early: it calls again after 2 minutes. If the last call is missed too, your companions are alerted.',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              sectionCard(
                title: t ? 'மொழி / Language' : 'Language / மொழி',
                child: Wrap(spacing: 8, children: [
                  ChoiceChip(
                    label: const Text('தமிழ்'),
                    selected: t,
                    selectedColor: const Color(0xFFD4AF37),
                    labelStyle: TextStyle(color: t ? Colors.black : Colors.white),
                    onSelected: (_) async {
                      s.isTamil = true;
                      setState(() {});
                      if (s.masterOn) await FajrScheduler.refresh();
                    },
                  ),
                  ChoiceChip(
                    label: const Text('English'),
                    selected: !t,
                    selectedColor: const Color(0xFFD4AF37),
                    labelStyle: TextStyle(color: !t ? Colors.black : Colors.white),
                    onSelected: (_) async {
                      s.isTamil = false;
                      setState(() {});
                      if (s.masterOn) await FajrScheduler.refresh();
                    },
                  ),
                ]),
              ),
              ezyLinkFooter(),
            ],
          ),
        ),
      ),
    );
  }
}
