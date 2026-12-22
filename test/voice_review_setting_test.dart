import 'package:expense_tracker/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('review voice before save setting', () {
    test('defaults to on so current behavior does not change suddenly',
        () async {
      final store = ExpenseStore();
      expect(store.reviewVoiceBeforeSave, isTrue);
      await store.load();
      expect(store.reviewVoiceBeforeSave, isTrue);
    });

    test('choice persists locally', () async {
      final store = ExpenseStore()..reviewVoiceBeforeSave = false;
      await store.save();
      final restored = ExpenseStore();
      await restored.load();
      expect(restored.reviewVoiceBeforeSave, isFalse);
    });

    test('direct save builds a single transaction', () {
      final store = ExpenseStore();
      final items = parseVoiceMulti('صرفت خمسين جنيه أكل', store.categories);
      final txs =
          buildVoiceTxs(items, listId: 'home', now: DateTime(2026, 12, 22, 15));
      expect(txs, hasLength(1));
      expect(txs!.single.amount, 50);
      expect(txs.single.categoryId, 'food');
      expect(txs.single.listId, 'home');
      expect(
          voiceSavedSummary(txs, store.categories), contains('مصروف 50 جنيه'));
      expect(voiceSavedSummary(txs, store.categories), contains('أكل'));
    });

    test('direct save builds multiple transactions and summary total', () {
      final store = ExpenseStore();
      final items = parseVoiceMulti(
          'صرفت ب 10 جنيه عيش و 15 فول و 20 جنيه مواصلات', store.categories);
      final txs = buildVoiceTxs(items,
          listId: kGeneralListId, now: DateTime(2026, 12, 22, 15));
      expect(txs, hasLength(3));
      expect(txs!.map((t) => t.amount), [10, 15, 20]);
      expect(voiceSavedSummary(txs, store.categories), contains('3 معاملات'));
      expect(voiceSavedSummary(txs, store.categories), contains('45 جنيه'));
    });

    test('missing amount is not saved directly', () {
      final items = [VoiceParse(heard: 'صرفت أكل')];
      expect(
          buildVoiceTxs(items,
              listId: kGeneralListId, now: DateTime(2026, 12, 22)),
          isNull);
    });
  });

  testWidgets('settings switch toggles review before save', (tester) async {
    final store = ExpenseStore()..loaded = true;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(brightness: Brightness.dark),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: Scaffold(body: SettingsScreen(store: store)),
    ));
    await tester.scrollUntilVisible(
        find.text('مراجعة المعاملة قبل الحفظ'), 300);
    await tester.pump();
    expect(find.text('مراجعة المعاملة قبل الحفظ'), findsOneWidget);
    final tile = find.ancestor(
        of: find.text('مراجعة المعاملة قبل الحفظ'),
        matching: find.byType(SwitchListTile));
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    await tester.tap(find.descendant(of: tile, matching: find.byType(Switch)));
    await tester.pump();
    expect(store.reviewVoiceBeforeSave, isFalse);
  });
}
