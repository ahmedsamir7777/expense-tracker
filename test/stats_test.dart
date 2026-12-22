import 'package:expense_tracker/main.dart';
import 'package:flutter_test/flutter_test.dart';

Tx tx(String id, double amount, String cat, DateTime date,
        {bool income = false, String list = kGeneralListId}) =>
    Tx(
        id: id,
        amount: amount,
        isIncome: income,
        categoryId: cat,
        date: date,
        listId: list);

void main() {
  group('period ranges and navigation', () {
    test('week starts Saturday (Egypt)', () {
      // 2026-12-19 is a Saturday, 2026-12-25 a Friday.
      expect(startOfWeek(DateTime(2026, 12, 19)), DateTime(2026, 12, 19));
      expect(startOfWeek(DateTime(2026, 12, 20)), DateTime(2026, 12, 19));
      expect(startOfWeek(DateTime(2026, 12, 25)), DateTime(2026, 12, 19));
      expect(startOfWeek(DateTime(2026, 12, 26)), DateTime(2026, 12, 26));
    });

    test('day/week/month ranges, end exclusive', () {
      final d = periodRange(StatsPeriod.day, DateTime(2026, 12, 22, 15));
      expect(d.start, DateTime(2026, 12, 22));
      expect(d.end, DateTime(2026, 12, 23));
      final w = periodRange(StatsPeriod.week, DateTime(2026, 12, 22));
      expect(w.start, DateTime(2026, 12, 19));
      expect(w.end, DateTime(2026, 12, 26));
      final m = periodRange(StatsPeriod.month, DateTime(2026, 12, 22));
      expect(m.start, DateTime(2026, 12, 1));
      expect(m.end, DateTime(2027, 1, 1));
    });

    test('shift back a year of months and forward again', () {
      var a = DateTime(2026, 12, 22);
      a = shiftPeriod(StatsPeriod.month, a, -12);
      expect(a, DateTime(2025, 12, 1));
      a = shiftPeriod(StatsPeriod.month, a, 12);
      expect(a, DateTime(2026, 12, 1));
      expect(shiftPeriod(StatsPeriod.week, DateTime(2026, 12, 22), -1),
          DateTime(2026, 12, 15));
      expect(shiftPeriod(StatsPeriod.day, DateTime(2027, 1, 1), -1),
          DateTime(2026, 12, 31));
    });
  });

  group('period stats', () {
    final txs = [
      tx('1', 100, 'food', DateTime(2026, 12, 22, 9)),
      tx('2', 50, 'transport', DateTime(2026, 12, 22, 18)),
      tx('3', 200, 'food', DateTime(2026, 12, 21, 12)),
      tx('4', 9000, 'salary', DateTime(2026, 12, 1), income: true),
      tx('5', 700, 'bills', DateTime(2026, 11, 15)),
      tx('6', 300, 'food', DateTime(2025, 12, 22, 10)),
    ];

    test('day stats separate, hourly bars', () {
      final s = periodStats(txs, StatsPeriod.day, DateTime(2026, 12, 22));
      expect(s.expense, 150);
      expect(s.income, 0);
      expect(s.count, 2);
      expect(s.bars.length, 24);
      expect(s.bars[9], 100);
      expect(s.bars[18], 50);
      expect(s.biggest!.amount, 100);
    });

    test('week stats Saturday to Friday, daily bars', () {
      // Week of Sat 2026-12-19 .. Fri 2026-12-25.
      final s = periodStats(txs, StatsPeriod.week, DateTime(2026, 12, 22));
      expect(s.expense, 350);
      expect(s.bars.length, 7);
      expect(s.bars[2], 200); // Monday 21
      expect(s.bars[3], 150); // Tuesday 22
    });

    test('month stats and old month a year back', () {
      final s = periodStats(txs, StatsPeriod.month, DateTime(2026, 12, 22));
      expect(s.expense, 350);
      expect(s.income, 9000);
      expect(s.balance, 8650);
      expect(s.bars.length, 31);
      expect(s.byCategory['food'], 300);
      final old = periodStats(
          txs, StatsPeriod.month, shiftPeriod(StatsPeriod.month, DateTime(2026, 12, 22), -12));
      expect(old.expense, 300);
      expect(old.count, 1);
    });
  });

  group('custom budget by chosen days', () {
    test('10 days from January, mid-period safe daily', () {
      final b = CustomBudget(
          amount: 2000, start: DateTime(2027, 1, 1), days: 10);
      expect(b.endDay, DateTime(2027, 1, 10));
      final txs = [
        tx('1', 500, 'food', DateTime(2027, 1, 2)),
        tx('2', 300, 'transport', DateTime(2027, 1, 5)),
        tx('3', 999, 'food', DateTime(2027, 1, 20)), // outside period
        tx('4', 5000, 'salary', DateTime(2027, 1, 3), income: true),
      ];
      // On Jan 6: elapsed 6 days, remaining 5 incl today.
      final r = customBudgetResult(b, txs, DateTime(2027, 1, 6));
      expect(r.spent, 800);
      expect(r.remaining, 1200);
      expect(r.elapsedDays, 6);
      expect(r.remainingDays, 5);
      expect(r.safeDaily, 240);
      expect(r.dailyAverage, closeTo(133.33, 0.01));
    });

    test('before start and after end', () {
      final b = CustomBudget(
          amount: 1000, start: DateTime(2027, 1, 10), days: 5);
      final txs = [tx('1', 1200, 'food', DateTime(2027, 1, 12))];
      final before = customBudgetResult(b, txs, DateTime(2027, 1, 1));
      expect(before.elapsedDays, 0);
      expect(before.remainingDays, 5);
      expect(before.safeDaily, -40); // already over, spread over the period
      final after = customBudgetResult(b, txs, DateTime(2027, 2, 1));
      expect(after.elapsedDays, 5);
      expect(after.remainingDays, 0);
      expect(after.remaining, -200);
    });

    test('respects its list', () {
      final b = CustomBudget(
          amount: 1000,
          start: DateTime(2026, 12, 1),
          days: 31,
          listId: 'home');
      final txs = [
        tx('1', 400, 'food', DateTime(2026, 12, 5), list: 'home'),
        tx('2', 600, 'food', DateTime(2026, 12, 5), list: 'work'),
      ];
      final r = customBudgetResult(b, txs, DateTime(2026, 12, 10));
      expect(r.spent, 400);
    });

    test('json round trip', () {
      final b = CustomBudget(
          amount: 2500,
          start: DateTime(2027, 3, 15),
          days: 12,
          listId: 'work');
      final back = CustomBudget.fromJson(b.toJson());
      expect(back.amount, 2500);
      expect(back.start, DateTime(2027, 3, 15));
      expect(back.days, 12);
      expect(back.listId, 'work');
      expect(back.endDay, DateTime(2027, 3, 26));
    });
  });
}
