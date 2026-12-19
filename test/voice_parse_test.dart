import 'package:expense_tracker/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final cats = defaultCategories();

  group('extractAmount', () {
    test('digits english and arabic', () {
      expect(extractAmount('صرفت 50 جنيه أكل'), 50);
      expect(extractAmount('دفعت ٢٠٠ فاتورة كهربا'), 200);
      expect(extractAmount('اشتريت بـ 1,500'), 1500);
    });
    test('number words', () {
      expect(extractAmount('صرفت خمسين جنيه أكل'), 50);
      expect(extractAmount('دفعت مية جنيه مواصلات'), 100);
      expect(extractAmount('دفعت متين فاتورة'), 200);
      expect(extractAmount('صرفت مية وخمسين'), 150);
      expect(extractAmount('قبضت ألف جنيه'), 1000);
      expect(extractAmount('قبضت ألف وخمسمية'), 1500);
      expect(extractAmount('قبضت خمسة آلاف'), 5000);
      expect(extractAmount('دفعت ألفين إيجار'), 2000);
      expect(extractAmount('صرفت خمسة وعشرين'), 25);
    });
    test('no amount', () {
      expect(extractAmount('صرفت فلوس أكل'), isNull);
    });
  });

  group('parseVoice', () {
    test('expense food', () {
      final r = parseVoice('صرفت خمسين جنيه أكل', cats);
      expect(r.amount, 50);
      expect(r.categoryId, 'food');
      expect(r.isIncome, false);
    });
    test('bills', () {
      final r = parseVoice('دفعت متين فاتورة كهربا', cats);
      expect(r.amount, 200);
      expect(r.categoryId, 'bills');
    });
    test('transport keywords', () {
      expect(parseVoice('حطيت بنزين بمية', cats).categoryId, 'transport');
      expect(parseVoice('ركبت تاكسي بخمسين', cats).categoryId, 'transport');
    });
    test('salary income', () {
      final r = parseVoice('قبضت المرتب خمسة آلاف', cats);
      expect(r.amount, 5000);
      expect(r.categoryId, 'salary');
      expect(r.isIncome, true);
    });
    test('unknown category stays null', () {
      final r = parseVoice('صرفت خمسين جنيه', cats);
      expect(r.amount, 50);
      expect(r.categoryId, isNull);
    });
  });
}
