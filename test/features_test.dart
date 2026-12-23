import 'package:expense_tracker/main.dart';
import 'package:flutter_test/flutter_test.dart';

RecurringTx rec({
  int day = 1,
  bool enabled = true,
  DateTime? created,
  String? lastPosted,
}) =>
    RecurringTx(
      id: 'r1',
      amount: 3000,
      categoryId: 'home',
      dayOfMonth: day,
      note: 'إيجار',
      enabled: enabled,
      createdAt: created ?? DateTime(2026, 12, 1),
      lastPostedMonth: lastPosted,
    );

void main() {
  group('recurring', () {
    test('posts on its day, once per month', () {
      final r = rec(day: 5, created: DateTime(2026, 12, 1));
      final first = materializeRecurring([r], DateTime(2026, 12, 5, 10));
      expect(first.length, 1);
      expect(first.single.amount, 3000);
      expect(first.single.date.day, 5);
      // Same month again: nothing.
      expect(materializeRecurring([r], DateTime(2026, 12, 20)), isEmpty);
      // Next month on/after the day: posts again.
      final jan = materializeRecurring([r], DateTime(2027, 1, 6));
      expect(jan.length, 1);
      expect(jan.single.id, 'rec-r1-2027-01');
    });

    test('not before its day', () {
      final r = rec(day: 25, created: DateTime(2026, 12, 1));
      expect(materializeRecurring([r], DateTime(2026, 12, 20)), isEmpty);
      expect(r.lastPostedMonth, isNull);
    });

    test('created after the day starts next month, no backdating', () {
      final r = rec(day: 1, created: DateTime(2026, 12, 20));
      expect(materializeRecurring([r], DateTime(2026, 12, 20)), isEmpty);
      final jan = materializeRecurring([r], DateTime(2027, 1, 1, 12));
      expect(jan.length, 1);
      expect(jan.single.date, DateTime(2027, 1, 1, 9));
    });

    test('day 31 clamps to short month end', () {
      final r = rec(day: 31, created: DateTime(2027, 1, 15));
      final feb = materializeRecurring([r], DateTime(2027, 2, 28, 12));
      // January 31 also due (created Jan 15, day 31 after creation).
      expect(feb.map((t) => t.date.day).toList(), [31, 28]);
    });

    test('catches up missed months, disabled never posts', () {
      final r = rec(day: 10, created: DateTime(2026, 10, 1));
      final due = materializeRecurring([r], DateTime(2026, 12, 15));
      expect(due.length, 3); // Oct, Nov, Dec
      final off = rec(day: 1, enabled: false, created: DateTime(2026, 1, 1));
      expect(materializeRecurring([off], DateTime(2026, 12, 31)), isEmpty);
    });
  });

  group('budget thresholds', () {
    test('80 then 100, each once', () {
      expect(
          budgetThresholdsCrossed(
              monthExpense: 700, budget: 1000, alreadyNotified: {}),
          isEmpty);
      expect(
          budgetThresholdsCrossed(
              monthExpense: 800, budget: 1000, alreadyNotified: {}),
          [80]);
      expect(
          budgetThresholdsCrossed(
              monthExpense: 900, budget: 1000, alreadyNotified: {80}),
          isEmpty);
      expect(
          budgetThresholdsCrossed(
              monthExpense: 1200, budget: 1000, alreadyNotified: {80}),
          [100]);
      expect(
          budgetThresholdsCrossed(
              monthExpense: 1200, budget: 1000, alreadyNotified: {80, 100}),
          isEmpty);
    });

    test('jump over both reports both; no budget reports none', () {
      expect(
          budgetThresholdsCrossed(
              monthExpense: 1500, budget: 1000, alreadyNotified: {}),
          [80, 100]);
      expect(
          budgetThresholdsCrossed(
              monthExpense: 1500, budget: null, alreadyNotified: {}),
          isEmpty);
      expect(
          budgetThresholdsCrossed(
              monthExpense: 1500, budget: 0, alreadyNotified: {}),
          isEmpty);
    });
  });

  group('budget insights', () {
    Tx tx(String id, double amount, String cat, DateTime date,
            {bool income = false}) =>
        Tx(id: id, amount: amount, isIncome: income, categoryId: cat, date: date);

    test('daily average, projection, safe limit from real data', () {
      final now = DateTime(2026, 12, 10); // 31-day month, 10 days elapsed
      final txs = [
        tx('1', 1000, 'food', DateTime(2026, 12, 2)),
        tx('2', 500, 'transport', DateTime(2026, 12, 5)),
        tx('3', 500, 'food', DateTime(2026, 12, 9)),
        tx('4', 9000, 'salary', DateTime(2026, 12, 1), income: true),
      ];
      final r = budgetInsights(
          txs: txs, categories: defaultCategories(), budget: 3100, now: now);
      expect(r.hasEnoughData, isTrue);
      expect(r.dailyAverage, 200); // 2000 / 10
      expect(r.projectedMonthEnd, 6200); // 200 * 31
      // remaining 22 days incl today: (3100-2000)/22 = 50
      expect(r.safeDailyLimit, 50);
      expect(r.tips.first, contains('أكل'));
      expect(r.tips.first, contains('75٪'));
      expect(r.tips.any((t) => t.contains('هتعدي ميزانيتك')), isTrue);
      expect(r.tips.any((t) => t.contains('الحد الآمن')), isTrue);
    });

    test('little data says so instead of inventing tips', () {
      final r = budgetInsights(
          txs: [tx('1', 50, 'food', DateTime(2026, 12, 3))],
          categories: defaultCategories(),
          budget: 3000,
          now: DateTime(2026, 12, 10));
      expect(r.hasEnoughData, isFalse);
      expect(r.tips.single, contains('قليلة'));
    });

    test('category growth vs last month is flagged', () {
      final txs = [
        tx('1', 400, 'food', DateTime(2026, 11, 5)),
        tx('2', 900, 'food', DateTime(2026, 12, 3)),
        tx('3', 100, 'transport', DateTime(2026, 12, 4)),
        tx('4', 100, 'bills', DateTime(2026, 12, 6)),
      ];
      final r = budgetInsights(
          txs: txs,
          categories: defaultCategories(),
          budget: null,
          now: DateTime(2026, 12, 10));
      expect(r.tips.any((t) => t.contains('زاد عن الشهر اللي فات')), isTrue);
      expect(r.safeDailyLimit, isNull);
    });

    test('daily expenses bucket by day, income excluded', () {
      final days = dailyExpenses([
        tx('1', 100, 'food', DateTime(2026, 12, 1)),
        tx('2', 50, 'food', DateTime(2026, 12, 1, 18)),
        tx('3', 999, 'salary', DateTime(2026, 12, 1), income: true),
        tx('4', 70, 'food', DateTime(2026, 11, 30)),
      ], DateTime(2026, 12, 20));
      expect(days.length, 31);
      expect(days[0], 150);
      expect(days.fold(0.0, (a, b) => a + b), 150);
    });
  });
}
