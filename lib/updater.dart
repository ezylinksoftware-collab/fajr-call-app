import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'config.dart';
import 'screens/ui.dart';

/// In-app update: every CI build publishes a GitHub release tagged
/// "v<version>-b<build>" with the APK. On start the app compares its own
/// build number and offers the newer APK (download, then Android installs it).
class Updater {
  static const _latest =
      'https://api.github.com/repos/ezylinksoftware-collab/fajr-call-app/releases/latest';
  static bool _asked = false;

  static int? _buildOf(String tag) {
    final m = RegExp(r'-b(\d+)$').firstMatch(tag);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  static Future<void> check(BuildContext context, bool t) async {
    if (_asked) return;
    final mine = int.tryParse(kAppBuild) ?? 0;
    if (mine == 0) return; // local/dev build
    try {
      final r = await http
          .get(Uri.parse(_latest), headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return;
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      final tag = j['tag_name'] as String? ?? '';
      final build = _buildOf(tag);
      if (build == null || build <= mine) return;
      final assets = (j['assets'] as List? ?? []).cast<Map<String, dynamic>>();
      final apk = assets
          .map((a) => a['browser_download_url'] as String? ?? '')
          .firstWhere((u) => u.endsWith('.apk'), orElse: () => '');
      if (apk.isEmpty || !context.mounted) return;
      _asked = true;
      final name = tag.replaceFirst(RegExp(r'-b\d+$'), '');
      final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: kCard,
          title: Text(t ? '🆕 புதிய அப்டேட் ($name)' : '🆕 New update ($name)'),
          content: Text(t
              ? 'புதிய வெர்ஷன் ரெடி. "அப்டேட்" அழுத்தினால் டவுன்லோட் ஆகும். பிறகு அதைத் திறந்து Install அழுத்துங்கள். உங்கள் செட்டிங்ஸ், தோழர்கள் அப்படியே இருக்கும்.\n\nஇப்போது: v$kAppVersion'
              : 'A new version is ready. Tap "Update" to download it, then open it and tap Install. Your settings and companions stay.\n\nYou have: v$kAppVersion'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false),
                child: Text(t ? 'பிறகு' : 'Later')),
            ElevatedButton(style: goldButton(), onPressed: () => Navigator.pop(c, true),
                child: Text(t ? 'அப்டேட்' : 'Update')),
          ],
        ),
      );
      if (go == true) {
        await launchUrl(Uri.parse(apk), mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      debugPrint('update check failed: $e');
    }
  }
}
