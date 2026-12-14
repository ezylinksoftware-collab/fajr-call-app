import 'package:flutter/material.dart';

import '../buddy_api.dart';
import '../health.dart';
import '../scheduler.dart';
import '../store.dart';
import 'info_screen.dart';
import 'ui.dart';

/// First launch: language, name/phone, and every permission in one place.
/// Also opened later from the home screen when something is missing.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> with WidgetsBindingObserver {
  AppStore? s;
  List<HealthItem> items = [];
  final _name = TextEditingController();
  final _phone = TextEditingController();
  bool busy = false;

  bool get t => s?.isTamil ?? true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from a system settings page: re-check.
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _load() async {
    s = await AppStore.load();
    _name.text = s!.myName;
    _phone.text = s!.myPhone;
    await _refresh();
  }

  Future<void> _refresh() async {
    final h = await Health.check();
    if (mounted) setState(() => items = h);
  }

  Future<void> _fix(String id) async {
    await Health.fix(id);
    await _refresh();
  }

  Future<void> _allowAll() async {
    setState(() => busy = true);
    try {
      await Health.fixAll();
      await _refresh();
      final auto = items.where((i) => i.id == 'autostart' && !i.ok);
      if (auto.isNotEmpty) await Health.openAutostart();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _finish() async {
    final st = s!;
    final missing = items.where((i) => !i.ok).toList();
    if (missing.isNotEmpty) {
      final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: kCard,
          title: Text(t ? '⚠️ அனுமதி இல்லை' : '⚠️ Permission missing'),
          content: Text(
            (t
                    ? 'இவை இல்லாமல் ஃபஜர் கால் சரியாக வேலை செய்யாது:\n\n'
                    : 'Without these, Fajr Call will NOT work properly:\n\n') +
                missing.map((i) => '• ${healthLabel(i.id, t)}').join('\n'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, true),
                child: Text(t ? 'பிறகு செய்கிறேன்' : 'Later')),
            ElevatedButton(style: goldButton(), onPressed: () => Navigator.pop(c, false),
                child: Text(t ? 'இப்போதே அனுமதி' : 'Allow now')),
          ],
        ),
      );
      if (go != true) return;
    }
    setState(() => busy = true);
    st.myName = _name.text.trim();
    st.myPhone = _phone.text.trim();
    try {
      await BuddyApi(st).saveProfile();
    } catch (_) {
      // Offline: saved locally, synced later from Settings.
    }
    if (!st.setupDone) {
      if (!st.masterChosen) st.masterOn = true; // new install: ON by default
      st.setupDone = true;
    }
    await FajrScheduler.refresh();
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final st = s;
    if (st == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final allOk = items.isNotEmpty && items.every((i) => i.ok);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kBg,
        automaticallyImplyLeading: st.setupDone,
        title: Text(t ? 'ஆப் அமைப்பு (ஒரு முறை)' : 'One-time setup',
            style: const TextStyle(color: kGold)),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Wrap(spacing: 8, children: [
              ChoiceChip(
                label: const Text('தமிழ்'),
                selected: t,
                selectedColor: kGold,
                labelStyle: TextStyle(color: t ? Colors.black : Colors.white),
                onSelected: (_) => setState(() => st.isTamil = true),
              ),
              ChoiceChip(
                label: const Text('English'),
                selected: !t,
                selectedColor: kGold,
                labelStyle: TextStyle(color: !t ? Colors.black : Colors.white),
                onSelected: (_) => setState(() => st.isTamil = false),
              ),
            ]),
            const SizedBox(height: 12),
            sectionCard(
              title: t ? '1. உங்கள் விவரம் (தோழர்கள் கால் செய்ய)' : '1. About you (so companions can call you)',
              child: Column(children: [
                TextField(controller: _name, decoration: inputDeco(t ? 'உங்கள் பெயர்' : 'Your name')),
                const SizedBox(height: 8),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: inputDeco(t ? 'ஃபோன் நம்பர் (எ.கா. +91 98765 43210)' : 'Phone (e.g. +91 98765 43210)'),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            sectionCard(
              title: t ? '2. ஃபோன் அனுமதிகள் (கட்டாயம்)' : '2. Phone permissions (required)',
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  t
                      ? 'ஸ்க்ரீன் ஆஃப், லாக், சைலண்ட், ஆப் மூடியிருந்தாலும் கால் அடிக்க இவை எல்லாம் வேண்டும்.'
                      : 'All of these are needed so the call rings with the screen off, locked, silent or the app closed.',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: busy || allOk ? null : _allowAll,
                    style: goldButton(),
                    icon: const Icon(Icons.verified_user),
                    label: Text(allOk
                        ? (t ? '✅ எல்லாம் அனுமதிக்கப்பட்டது' : '✅ All allowed')
                        : (t ? 'எல்லாவற்றையும் அனுமதி' : 'Allow all')),
                  ),
                ),
                const SizedBox(height: 6),
                ...items.map(_row),
                TextButton.icon(
                  onPressed: () => Navigator.push(context,
                      MaterialPageRoute<void>(builder: (_) => InfoScreen(isTamil: t))),
                  icon: const Icon(Icons.verified_user_outlined, size: 18, color: kGold),
                  label: Text(t ? 'ஒவ்வொரு அனுமதியும் ஏன்? ஆப் பாதுகாப்பானதா?' : 'Why each permission? Is the app safe?',
                      style: const TextStyle(color: Colors.white70, fontSize: 13)),
                ),
              ]),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: busy ? null : _finish,
              style: ElevatedButton.styleFrom(
                backgroundColor: allOk ? kGold : Colors.white24,
                foregroundColor: kBg,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: Text(t ? 'முடிந்தது' : 'Done',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
            ezyLinkFooter(),
          ],
        ),
      ),
    );
  }

  Widget _row(HealthItem h) {
    final st = s!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(h.ok ? Icons.check_circle : Icons.error,
            color: h.ok ? const Color(0xFF10B981) : Colors.redAccent),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(healthLabel(h.id, t), style: const TextStyle(fontWeight: FontWeight.bold)),
            Text(healthWhy(h.id, t), style: const TextStyle(color: Colors.white60, fontSize: 12)),
            if (h.id == 'autostart')
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: st.autostartDone,
                onChanged: (v) {
                  st.autostartDone = v ?? false;
                  setState(() {});
                  Future<void>.delayed(const Duration(milliseconds: 300), _refresh);
                },
                title: Text(t ? 'ON செய்துவிட்டேன்' : 'I turned it on'),
              ),
          ]),
        ),
        if (!h.ok || h.id == 'autostart')
          TextButton(
            onPressed: () => _fix(h.id),
            child: Text(h.id == 'autostart' ? (t ? 'திற' : 'Open') : (t ? 'அனுமதி' : 'Allow'),
                style: const TextStyle(color: kGold)),
          ),
      ]),
    );
  }
}
