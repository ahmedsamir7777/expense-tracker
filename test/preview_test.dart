import 'dart:io';
import 'dart:typed_data';

import 'package:expense_tracker/main.dart';
import 'package:expense_tracker/updater.dart';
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

void main() {
  testWidgets('expense home preview', (tester) async {
    await tester.runAsync(() async {
      await _loadFont('NotoSansArabic',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf');
      await _loadFont('NotoSansArabicBold',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Bold.ttf');
      await _loadFont('MaterialIcons',
          '/home/hatch/workspace/android-dev/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      await _loadFont('NotoColorEmoji',
          '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
    });

    final now = DateTime.now();
    DateTime daysAgo(int d, [int hour = 12]) =>
        DateTime(now.year, now.month, now.day, hour)
            .subtract(Duration(days: d));
    final store = ExpenseStore()
      ..loaded = true
      ..monthlyBudget = 6000
      ..lists = [
        ExpenseList(id: kGeneralListId, name: 'عام', budget: 6000),
        ExpenseList(id: 'home', name: 'البيت', emoji: '🏠', budget: 3000),
        ExpenseList(id: 'work', name: 'الشغل', emoji: '💼', budget: 2000),
      ]
      ..txs = [
        Tx(
            id: '1',
            amount: 8500,
            isIncome: true,
            categoryId: 'salary',
            date: daysAgo(5),
            note: 'مرتب الشهر'),
        Tx(
            id: '2',
            amount: 50,
            isIncome: false,
            categoryId: 'food',
            date: daysAgo(0, 14),
            note: 'كشري مع الصحاب'),
        Tx(
            id: '3',
            amount: 30,
            isIncome: false,
            categoryId: 'transport',
            date: daysAgo(0, 10),
            note: 'مترو'),
        Tx(
            id: '4',
            amount: 420,
            isIncome: false,
            categoryId: 'bills',
            date: daysAgo(1),
            note: 'فاتورة كهربا'),
        Tx(
            id: '5',
            amount: 650,
            isIncome: false,
            categoryId: 'food',
            date: daysAgo(1),
            note: 'خضار وفاكهة الأسبوع'),
        Tx(
            id: '6',
            amount: 1200,
            isIncome: false,
            categoryId: 'home',
            date: daysAgo(3),
            note: 'جزء من الإيجار'),
        Tx(
            id: '7',
            amount: 180,
            isIncome: false,
            categoryId: 'health',
            date: daysAgo(4),
            note: 'صيدلية'),
        Tx(
            id: '8',
            amount: 300,
            isIncome: false,
            categoryId: 'fun',
            date: daysAgo(6),
            note: 'خروجة'),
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

    expect(find.textContaining('البيت'), findsWidgets);
    expect(find.textContaining('قائمة جديدة'), findsOneWidget);
    // أزرار الرئيسية على اليمين زي ما أحمد علّم بالسهم.
    expect(tester.getCenter(find.text('سجّل بصوتك')).dx, greaterThan(206));
    expect(tester.getCenter(find.byIcon(Icons.add).last).dx, greaterThan(206));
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
      await _loadFont('NotoColorEmoji',
          '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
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

  testWidgets('voice quantity confirmation preview v1.0.8', (tester) async {
    await tester.runAsync(() async {
      await _loadFont('NotoSansArabic',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf');
      await _loadFont('NotoSansArabicBold',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Bold.ttf');
      await _loadFont('MaterialIcons',
          '/home/hatch/workspace/android-dev/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      await _loadFont('NotoColorEmoji',
          '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
    });

    final store = ExpenseStore()
      ..loaded = true
      ..lists = [
        ExpenseList(id: kGeneralListId, name: 'عام'),
        ExpenseList(id: 'home', name: 'بيت', emoji: '🏠'),
      ]
      ..currentListId = 'home';
    const heard = '2 كيلو برتقال ب 70 جنيه و 10 كيلو بصل ب 100 جنيه';
    final items = parseVoiceMulti(heard, store.categories);
    expect(items.length, 2);
    expect(items.map((e) => e.amount).toList(), [70, 100]);
    expect(items.every((e) => e.categoryId == 'food'), true);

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

    expect(find.textContaining('الإجمالي: 170 جنيه'), findsOneWidget);
    await expectLater(find.byType(VoiceMultiForm),
        matchesGoldenFile('goldens/expense_voice_quantity_v1_0_8.png'));
  });

  testWidgets('voice fraction quantity confirmation preview', (tester) async {
    await tester.runAsync(() async {
      await _loadFont('NotoSansArabic',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf');
      await _loadFont('NotoSansArabicBold',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Bold.ttf');
      await _loadFont('MaterialIcons',
          '/home/hatch/workspace/android-dev/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      await _loadFont('NotoColorEmoji',
          '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
    });

    final store = ExpenseStore()
      ..loaded = true
      ..lists = [
        ExpenseList(id: kGeneralListId, name: 'عام'),
        ExpenseList(id: 'home', name: 'بيت', emoji: '🏠'),
      ]
      ..currentListId = 'home';
    const heard =
        '2 كيلو ونص برتقال ب90 وكيلو وربع لحمة ب300 ونص كيلو جبنة ب60';
    final items = parseVoiceMulti(heard, store.categories);
    expect(items.length, 3);
    expect(items.map((e) => e.amount).toList(), [90, 300, 60]);
    expect(items.every((e) => e.categoryId == 'food'), true);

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

    expect(find.textContaining('الإجمالي: 450 جنيه'), findsOneWidget);
    await expectLater(find.byType(VoiceMultiForm),
        matchesGoldenFile('goldens/expense_voice_fraction_quantity.png'));
  });

  testWidgets('multi-select delete preview', (tester) async {
    await tester.runAsync(() async {
      await _loadFont('NotoSansArabic',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf');
      await _loadFont('NotoSansArabicBold',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Bold.ttf');
      await _loadFont('MaterialIcons',
          '/home/hatch/workspace/android-dev/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      await _loadFont('NotoColorEmoji',
          '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
    });

    final now = DateTime.now();
    DateTime daysAgo(int d, [int hour = 12]) =>
        DateTime(now.year, now.month, now.day, hour)
            .subtract(Duration(days: d));
    final store = ExpenseStore()
      ..loaded = true
      ..monthlyBudget = 6000
      ..txs = [
        Tx(
            id: '1',
            amount: 8500,
            isIncome: true,
            categoryId: 'salary',
            date: daysAgo(5),
            note: 'مرتب الشهر'),
        Tx(
            id: '2',
            amount: 50,
            isIncome: false,
            categoryId: 'food',
            date: daysAgo(0, 14),
            note: 'كشري مع الصحاب'),
        Tx(
            id: '3',
            amount: 30,
            isIncome: false,
            categoryId: 'transport',
            date: daysAgo(0, 10),
            note: 'مترو'),
        Tx(
            id: '4',
            amount: 420,
            isIncome: false,
            categoryId: 'bills',
            date: daysAgo(1),
            note: 'فاتورة كهربا'),
        Tx(
            id: '5',
            amount: 650,
            isIncome: false,
            categoryId: 'food',
            date: daysAgo(1),
            note: 'خضار وفاكهة الأسبوع'),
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
      await _loadFont('NotoColorEmoji',
          '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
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

  testWidgets('recurring screen preview', (tester) async {
    await tester.runAsync(() async {
      await _loadFont('NotoSansArabic',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf');
      await _loadFont('NotoSansArabicBold',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Bold.ttf');
      await _loadFont('MaterialIcons',
          '/home/hatch/workspace/android-dev/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      await _loadFont('NotoColorEmoji',
          '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
    });

    final now = DateTime.now();
    final store = ExpenseStore()
      ..loaded = true
      ..monthlyBudget = 6000
      ..recurring = [
        RecurringTx(
            id: 'r1',
            amount: 3000,
            categoryId: 'home',
            dayOfMonth: 1,
            note: 'إيجار الشقة',
            createdAt: now),
        RecurringTx(
            id: 'r2',
            amount: 350,
            categoryId: 'bills',
            dayOfMonth: 10,
            note: 'فاتورة النت',
            createdAt: now),
        RecurringTx(
            id: 'r3',
            amount: 8500,
            categoryId: 'salary',
            dayOfMonth: 25,
            isIncome: true,
            note: 'المرتب',
            createdAt: now),
        RecurringTx(
            id: 'r4',
            amount: 200,
            categoryId: 'fun',
            dayOfMonth: 15,
            note: 'اشتراك قديم',
            enabled: false,
            createdAt: now),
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
      home: RecurringScreen(store: store),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('إيجار الشقة'), findsOneWidget);
    expect(find.byType(Switch), findsNWidgets(4));

    await expectLater(find.byType(RecurringScreen),
        matchesGoldenFile('goldens/expense_recurring_v1_0_4.png'));
  });

  testWidgets('stats chart and insights preview', (tester) async {
    await tester.runAsync(() async {
      await _loadFont('NotoSansArabic',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf');
      await _loadFont('NotoSansArabicBold',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Bold.ttf');
      await _loadFont('MaterialIcons',
          '/home/hatch/workspace/android-dev/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      await _loadFont('NotoColorEmoji',
          '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
    });

    final now = DateTime.now();
    DateTime dayOf(int d) => DateTime(now.year, now.month, d, 12);
    final store = ExpenseStore()
      ..loaded = true
      ..monthlyBudget = 6000
      ..customBudget = CustomBudget(
          amount: 2000,
          start: DateTime(now.year, now.month, now.day - 2),
          days: 10)
      ..txs = [
        Tx(
            id: 's',
            amount: 8500,
            isIncome: true,
            categoryId: 'salary',
            date: dayOf(1),
            note: 'مرتب'),
        for (var d = 1; d <= now.day; d++) ...[
          Tx(
              id: 'f$d',
              amount: 60 + (d % 5) * 35,
              isIncome: false,
              categoryId: 'food',
              date: dayOf(d),
              note: 'أكل'),
          if (d % 3 == 0)
            Tx(
                id: 't$d',
                amount: 40,
                isIncome: false,
                categoryId: 'transport',
                date: dayOf(d),
                note: 'مواصلات'),
        ],
        Tx(
            id: 'rent',
            amount: 1800,
            isIncome: false,
            categoryId: 'home',
            date: dayOf(1),
            note: 'إيجار'),
        Tx(
            id: 'prev',
            amount: 300,
            isIncome: false,
            categoryId: 'food',
            date: DateTime(now.year, now.month - 1, 5),
            note: 'أكل الشهر اللي فات'),
      ];

    tester.view.physicalSize = const Size(412 * 2, 1900 * 2);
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
      home: Scaffold(body: StatsScreen(store: store)),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(PeriodBarsChart), findsOneWidget);
    expect(find.textContaining('اقتراحات لميزانيتك'), findsOneWidget);
    expect(find.text('اليوم'), findsWidgets);
    expect(find.text('الأسبوع'), findsWidgets);
    expect(find.textContaining('ميزانية بعدد أيام'), findsWidgets);
    expect(
        find.textContaining('المعدل اليومي الآمن لباقي المدة'), findsOneWidget);

    await expectLater(find.byType(StatsScreen),
        matchesGoldenFile('goldens/expense_stats_v1_0_5.png'));
  });

  testWidgets('voice long listening dialog preview', (tester) async {
    await tester.runAsync(() async {
      await _loadFont('NotoSansArabic',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf');
      await _loadFont('NotoSansArabicBold',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Bold.ttf');
      await _loadFont('MaterialIcons',
          '/home/hatch/workspace/android-dev/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      await _loadFont('NotoColorEmoji',
          '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
    });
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
        colorScheme: ColorScheme.fromSeed(
            seedColor: kAccent, brightness: Brightness.dark, primary: kAccent),
      ),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: Scaffold(
        body: VoiceListenDialog(
          speech: SpeechToText(),
          previewText:
              'صرفت 10 جنيه عيش و15 فول و20 جنيه مواصلات وخدت 500 جنيه',
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('خلصت ✓'), findsOneWidget);
    expect(find.textContaining('مسح وابدأ من جديد'), findsOneWidget);
    // أزرار حوار التسجيل على اليمين زي ما أحمد علّم بالسهم.
    expect(tester.getCenter(find.text('خلصت ✓')).dx, greaterThan(206));
    expect(tester.getCenter(find.text('إلغاء')).dx, greaterThan(206));
    expect(
        tester.getCenter(find.text('مسح وابدأ من جديد')).dx, greaterThan(206));
    await expectLater(find.byType(VoiceListenDialog),
        matchesGoldenFile('goldens/expense_voice_long.png'));
  });

  testWidgets('settings review voice switch preview', (tester) async {
    await tester.runAsync(() async {
      await _loadFont('NotoSansArabic',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf');
      await _loadFont('NotoSansArabicBold',
          '/usr/share/fonts/truetype/noto/NotoSansArabic-Bold.ttf');
      await _loadFont('MaterialIcons',
          '/home/hatch/workspace/android-dev/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      await _loadFont('NotoColorEmoji',
          '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
    });
    final store = ExpenseStore()
      ..loaded = true
      ..monthlyBudget = 6000
      ..lists = [
        ExpenseList(id: kGeneralListId, name: 'عام', budget: 6000),
        ExpenseList(id: 'home', name: 'البيت', emoji: '🏠', budget: 3000),
        ExpenseList(id: 'work', name: 'الشغل', emoji: '💼', budget: 2000),
      ];
    tester.view.physicalSize = const Size(412 * 2, 1500 * 2);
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
      home: Scaffold(body: SettingsScreen(store: store)),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('مراجعة المعاملة قبل الحفظ'), findsOneWidget);
    await expectLater(find.byType(SettingsScreen),
        matchesGoldenFile('goldens/expense_settings_v1_0_7.png'));
  });
}
