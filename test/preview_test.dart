import 'dart:io';
import 'dart:typed_data';

import 'package:expense_tracker/main.dart';
import 'package:expense_tracker/updater.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _loadFont(String family, String path) async {
  final bytes = await File(path).readAsBytes();
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(Uint8List.fromList(bytes))));
  await loader.load();
}

void main() {
  testWidgets('expense home preview', (tester) async {
    await tester.runAsync(() async {
      await _loadFont('NotoSansArabic',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf');
      await _loadFont('NotoSansArabicBold',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Bold.ttf');
      await _loadFont('MaterialIcons',
          '/home/hatch/workspace/android-dev/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      await _loadFont(
          'NotoColorEmoji', '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
    });

    final now = DateTime.now();
    DateTime daysAgo(int d, [int hour = 12]) =>
        DateTime(now.year, now.month, now.day, hour)
            .subtract(Duration(days: d));
    final store = ExpenseStore()
      ..loaded = true
      ..monthlyBudget = 6000
      ..txs = [
        Tx(id: '1', amount: 8500, isIncome: true, categoryId: 'salary',
            date: daysAgo(5), note: 'مرتب الشهر'),
        Tx(id: '2', amount: 50, isIncome: false, categoryId: 'food',
            date: daysAgo(0, 14), note: 'كشري مع الصحاب'),
        Tx(id: '3', amount: 30, isIncome: false, categoryId: 'transport',
            date: daysAgo(0, 10), note: 'مترو'),
        Tx(id: '4', amount: 420, isIncome: false, categoryId: 'bills',
            date: daysAgo(1), note: 'فاتورة كهربا'),
        Tx(id: '5', amount: 650, isIncome: false, categoryId: 'food',
            date: daysAgo(1), note: 'خضار وفاكهة الأسبوع'),
        Tx(id: '6', amount: 1200, isIncome: false, categoryId: 'home',
            date: daysAgo(3), note: 'جزء من الإيجار'),
        Tx(id: '7', amount: 180, isIncome: false, categoryId: 'health',
            date: daysAgo(4), note: 'صيدلية'),
        Tx(id: '8', amount: 300, isIncome: false, categoryId: 'fun',
            date: daysAgo(6), note: 'خروجة'),
      ];

    tester.view.physicalSize = const Size(412 * 2, 915 * 2);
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
        dividerColor: const Color(0xFF262C34),
        colorScheme: ColorScheme.fromSeed(
            seedColor: kAccent, brightness: Brightness.dark, primary: kAccent),
      ),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: HomeShell(store: store),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await expectLater(find.byType(HomeShell),
        matchesGoldenFile('goldens/expense_home_v1_0_0.png'));
  });

  testWidgets('voice multi confirmation preview', (tester) async {
    await tester.runAsync(() async {
      await _loadFont('NotoSansArabic',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf');
      await _loadFont('NotoSansArabicBold',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Bold.ttf');
      await _loadFont('MaterialIcons',
          '/home/hatch/workspace/android-dev/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      await _loadFont(
          'NotoColorEmoji', '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
    });

    final store = ExpenseStore()..loaded = true;
    const heard = 'صرفت ب 10 جنيه عيش و 15 فول و 20 جنيه مواصلات';
    final items = parseVoiceMulti(heard, store.categories);

    tester.view.physicalSize = const Size(412 * 2, 1100 * 2);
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
        dividerColor: const Color(0xFF262C34),
        colorScheme: ColorScheme.fromSeed(
            seedColor: kAccent, brightness: Brightness.dark, primary: kAccent),
      ),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: Scaffold(
        backgroundColor: kCard,
        body: SafeArea(
          child: VoiceMultiForm(store: store, heardText: heard, items: items),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await expectLater(find.byType(VoiceMultiForm),
        matchesGoldenFile('goldens/expense_voice_multi_v1_0_1.png'));
  });

  testWidgets('multi-select delete preview', (tester) async {
    await tester.runAsync(() async {
      await _loadFont('NotoSansArabic',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf');
      await _loadFont('NotoSansArabicBold',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Bold.ttf');
      await _loadFont('MaterialIcons',
          '/home/hatch/workspace/android-dev/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      await _loadFont(
          'NotoColorEmoji', '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
    });

    final now = DateTime.now();
    DateTime daysAgo(int d, [int hour = 12]) =>
        DateTime(now.year, now.month, now.day, hour)
            .subtract(Duration(days: d));
    final store = ExpenseStore()
      ..loaded = true
      ..monthlyBudget = 6000
      ..txs = [
        Tx(id: '1', amount: 8500, isIncome: true, categoryId: 'salary',
            date: daysAgo(5), note: 'مرتب الشهر'),
        Tx(id: '2', amount: 50, isIncome: false, categoryId: 'food',
            date: daysAgo(0, 14), note: 'كشري مع الصحاب'),
        Tx(id: '3', amount: 30, isIncome: false, categoryId: 'transport',
            date: daysAgo(0, 10), note: 'مترو'),
        Tx(id: '4', amount: 420, isIncome: false, categoryId: 'bills',
            date: daysAgo(1), note: 'فاتورة كهربا'),
        Tx(id: '5', amount: 650, isIncome: false, categoryId: 'food',
            date: daysAgo(1), note: 'خضار وفاكهة الأسبوع'),
      ];

    tester.view.physicalSize = const Size(412 * 2, 915 * 2);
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
        dividerColor: const Color(0xFF262C34),
        colorScheme: ColorScheme.fromSeed(
            seedColor: kAccent, brightness: Brightness.dark, primary: kAccent),
      ),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: HomeShell(store: store),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Long-press enters selection mode; tap adds another.
    await tester.longPress(find.text('كشري مع الصحاب'));
    await tester.pump();
    await tester.tap(find.text('مترو'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('تم تحديد 2'), findsOneWidget);
    expect(find.byType(Checkbox), findsWidgets);
    final checks = tester
        .widgetList<Checkbox>(find.byType(Checkbox))
        .map((c) => c.value)
        .toList();
    expect(checks.take(2).toList(), [true, true]);

    await expectLater(find.byType(HomeShell),
        matchesGoldenFile('goldens/expense_selection_v1_0_2.png'));
  });

  testWidgets('update download dialog preview', (tester) async {
    await tester.runAsync(() async {
      await _loadFont('NotoSansArabic',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf');
      await _loadFont('NotoSansArabicBold',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Bold.ttf');
      await _loadFont('MaterialIcons',
          '/home/hatch/workspace/android-dev/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      await _loadFont(
          'NotoColorEmoji', '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
    });

    tester.view.physicalSize = const Size(412 * 2, 915 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final progress = ValueNotifier<UpdateProgress>(
        const UpdateProgress(8 * 1024 * 1024, 18 * 1024 * 1024));
    addTearDown(progress.dispose);

    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: kBg,
        fontFamily: 'NotoSansArabic',
        fontFamilyFallback: const ['NotoColorEmoji'],
        cardColor: kCard,
        dividerColor: const Color(0xFF262C34),
        colorScheme: ColorScheme.fromSeed(
            seedColor: kAccent, brightness: Brightness.dark, primary: kAccent),
      ),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: Scaffold(
        backgroundColor: kBg,
        body: Center(
          child: UpdateDownloadDialog(
            version: '1.0.3',
            progress: progress,
            onCancel: () {},
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('إلغاء التنزيل'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await expectLater(find.byType(UpdateDownloadDialog),
        matchesGoldenFile('goldens/expense_update_v1_0_3.png'));
  });
}
