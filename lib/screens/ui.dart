import 'package:flutter/material.dart';

const kGold = Color(0xFFD4AF37);
const kCard = Color(0xFF0D2B22);
const kBg = Color(0xFF061A14);

Widget sectionCard({required String title, required Widget child}) {
  return Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(16)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold, color: kGold)),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
}

InputDecoration inputDeco(String hint) => InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: kBg,
      isDense: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
    );

ButtonStyle goldButton() => ElevatedButton.styleFrom(
      backgroundColor: kGold,
      foregroundColor: kBg,
    );

String formatTime(DateTime? dt) {
  if (dt == null) return '--:--';
  final h = dt.hour > 12 ? dt.hour - 12 : (dt.hour == 0 ? 12 : dt.hour);
  final m = dt.minute.toString().padLeft(2, '0');
  return '$h:$m ${dt.hour >= 12 ? 'PM' : 'AM'}';
}
