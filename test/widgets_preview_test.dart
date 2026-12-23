import 'dart:io';

import 'package:expense_tracker/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:speech_to_text/speech_to_text.dart';

Future<void> _loadFont(String family, String path) async {
  final bytes = await File(path).readAsBytes();
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(Uint8List.fromList(bytes))));
  await loader.load();
}

// معاينة مرسومة مطابقة لتخطيطات الويدجتات النيتف الأربعة المنفصلة.
Widget _card(String title, String amount, String sub, {double? pct}) {
  return Container(
    width: 170,
    height: 170,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: kCard,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: const Color(0xFF262C34)),
    ),
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Text(title, style: const TextStyle(color: kSub, fontSize: 13)),
      Text(amount,
          style: const TextStyle(
              color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
      Text(sub,
          textAlign: TextAlign.center,
          style: const TextStyle(color: kAccent, fontSize: 13)),
      if (pct != null) ...[
        const SizedBox(height: 8),
        LinearProgressIndicator(
            value: pct, color: kAccent, backgroundColor: const Color(0xFF262C34)),
      ],
    ]),
  );
}

void main() {
  testWidgets('separated widgets + voice dialog preview', (tester) async {
    await tester.runAsync(() async {
      await _loadFont('NotoSansArabic',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf');
      await _loadFont('NotoColorEmoji',
          '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
    });
    tester.view.physicalSize = const Size(412 * 2, 900 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: kBg,
        fontFamily: 'NotoSansArabic',
        fontFamilyFallback: const ['NotoColorEmoji'],
        cardColor: kCard,
        colorScheme: ColorScheme.fromSeed(
            seedColor: kAccent, brightness: Brightness.dark, primary: kAccent),
      ),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              const Text('ويدجتات مصروفاتي المنفصلة',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 14),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                _card('💰 مصروف النهاردة', '80 جنيه', 'عام'),
                _card('🎯 فاضل من الميزانية', '4,170 جنيه', 'من 6,000 · عام',
                    pct: 0.3),
              ]),
              const SizedBox(height: 14),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                _card('📅 مصروف الشهر', '1,830 جنيه', 'الأكبر: 🍔 أكل 730 جنيه'),
                Container(
                  width: 82,
                  height: 82,
                  padding: const EdgeInsets.all(6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: kCard,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: const Color(0xFF262C34)),
                  ),
                  child: const Text('🎤\nسجّل بصوتك',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: kAccent,
                          fontSize: 14,
                          fontWeight: FontWeight.bold)),
                ),
              ]),
              const SizedBox(height: 18),
              VoiceListenDialog(
                speech: SpeechToText(),
                previewText: 'صرفت خمسين جنيه أكل وعشرين مواصلات',
              ),
            ]),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('مصروف النهاردة'), findsWidgets);
    await expectLater(find.byType(Scaffold),
        matchesGoldenFile('goldens/expense_widgets_v1_0_5.png'));
  });
}
