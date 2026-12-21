import 'package:flutter/material.dart';

import '../kinds.dart';
import 'ui.dart';

/// Shown after the user listened to the whole call: the authentic dua on
/// waking up (Sahih al-Bukhari 6312), Arabic + reading + meaning.
Future<void> showWakeDua(BuildContext context, bool t, String headline) {
  return showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: kCard,
      title: Text(headline, style: const TextStyle(color: kGold, fontSize: 18)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t ? 'தூக்கத்திலிருந்து எழுந்ததும் ஓதும் துஆ' : 'Dua on waking up',
                style: const TextStyle(color: Colors.white70, fontSize: 13)),
            const SizedBox(height: 12),
            const Text(
              wakeDuaArabic,
              textAlign: TextAlign.center,
              textDirection: TextDirection.rtl,
              style: TextStyle(fontSize: 24, color: Colors.white, height: 1.7),
            ),
            const SizedBox(height: 12),
            Text(
              t ? wakeDuaTamilReading : wakeDuaEnglishReading,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, color: kGold, fontStyle: FontStyle.italic),
            ),
            const SizedBox(height: 12),
            Text(
              t ? wakeDuaTamilMeaning : wakeDuaEnglishMeaning,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, color: Colors.white),
            ),
            const SizedBox(height: 10),
            Text(
              t ? 'ஆதாரம்: ஸஹீஹ் புகாரி 6312' : 'Source: $wakeDuaSource',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Colors.white54),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: Text(t ? 'ஆமீன் ✅' : 'Ameen ✅'),
        ),
      ],
    ),
  );
}
