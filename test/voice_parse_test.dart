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
    test('خدت money is income', () {
      final r = parseVoice('خدت 500 جنيه', cats);
      expect(r.amount, 500);
      expect(r.isIncome, true);
      expect(r.categoryId, 'income_other');
      final salary = parseVoice('خدت مرتبي خمسة آلاف', cats);
      expect(salary.amount, 5000);
      expect(salary.categoryId, 'salary');
      expect(salary.isIncome, true);
    });
    test('income verbs: استلمت / وصلني / جالي / أخدت', () {
      for (final phrase in [
        'استلمت ألف جنيه',
        'وصلني 300 جنيه',
        'جالي متين جنيه',
        'أخدت 750 جنيه',
      ]) {
        final r = parseVoice(phrase, cats);
        expect(r.isIncome, true, reason: phrase);
        expect(r.amount, isNotNull, reason: phrase);
      }
    });
    test('خدت vehicle is transport expense, not income', () {
      for (final phrase in [
        'خدت تاكسي بعشرين',
        'خدت ميكروباص بعشرة',
        'خدت أوبر بخمسين',
      ]) {
        final r = parseVoice(phrase, cats);
        expect(r.categoryId, 'transport', reason: phrase);
        expect(r.isIncome, false, reason: phrase);
      }
    });
    test('unknown category stays null', () {
      final r = parseVoice('صرفت خمسين جنيه', cats);
      expect(r.amount, 50);
      expect(r.categoryId, isNull);
    });
  });

  group('parseVoiceMulti', () {
    test('ahmed sentence: three expenses in one sentence', () {
      final r =
          parseVoiceMulti('صرفت ب 10 جنيه عيش و 15 فول و 20 جنيه مواصلات', cats);
      expect(r.length, 3);
      expect(r[0].amount, 10);
      expect(r[0].categoryId, 'food');
      expect(r[0].note, 'عيش');
      expect(r[1].amount, 15);
      expect(r[1].categoryId, 'food');
      expect(r[1].note, 'فول');
      expect(r[2].amount, 20);
      expect(r[2].categoryId, 'transport');
      expect(r[2].note, 'مواصلات');
      expect(r.every((e) => !e.isIncome), true);
    });
    test('description before amount with number words', () {
      final r = parseVoiceMulti('عيش بعشرة وفول بخمستاشر ومواصلات بعشرين', cats);
      expect(r.length, 3);
      expect(r.map((e) => e.amount).toList(), [10, 15, 20]);
      expect(r.map((e) => e.categoryId).toList(),
          ['food', 'food', 'transport']);
      expect(r.map((e) => e.note).toList(), ['عيش', 'فول', 'مواصلات']);
    });
    test('mixed digits and number words', () {
      final r = parseVoiceMulti('صرفت 50 أكل وخمسين مواصلات', cats);
      expect(r.length, 2);
      expect(r[0].amount, 50);
      expect(r[0].categoryId, 'food');
      expect(r[1].amount, 50);
      expect(r[1].categoryId, 'transport');
    });
    test('food keywords: tea, chicken, vegetables', () {
      final r = parseVoiceMulti('جبت شاي بعشرين وفراخ بمية وخضار بتلاتين', cats);
      expect(r.length, 3);
      expect(r.map((e) => e.amount).toList(), [20, 100, 30]);
      expect(r.every((e) => e.categoryId == 'food'), true);
    });
    test('two incomes', () {
      final r = parseVoiceMulti('قبضت مرتب خمسة آلاف ومكافأة ألف', cats);
      expect(r.length, 2);
      expect(r[0].amount, 5000);
      expect(r[0].categoryId, 'salary');
      expect(r[0].isIncome, true);
      expect(r[1].amount, 1000);
      expect(r[1].isIncome, true);
    });
    test('single expense stays single with note', () {
      final r = parseVoiceMulti('صرفت خمسين جنيه أكل', cats);
      expect(r.length, 1);
      expect(r.single.amount, 50);
      expect(r.single.categoryId, 'food');
      expect(r.single.note, 'أكل');
    });
    test('single ب+number word keeps amount and category', () {
      final bread = parseVoiceMulti('اشتريت عيش بعشرة', cats);
      expect(bread.single.amount, 10);
      expect(bread.single.categoryId, 'food');
      final med = parseVoiceMulti('اشتريت دوا بخمسين', cats);
      expect(med.single.amount, 50);
      expect(med.single.categoryId, 'health');
    });
    test('ميه as water is not 100', () {
      final water = parseVoiceMulti('جبت ميه معدنية بعشرين', cats);
      expect(water.length, 1);
      expect(water.single.amount, 20);
      expect(water.single.categoryId, 'food');
      final bill = parseVoiceMulti('دفعت فاتورة ميه', cats);
      expect(bill.single.amount, isNull);
      expect(bill.single.categoryId, 'bills');
    });
    test('خمسة عشر is fifteen', () {
      final r = parseVoiceMulti('جبت فول بخمسة عشر وعيش بعشرة', cats);
      expect(r.map((e) => e.amount).toList(), [15, 10]);
      expect(r.every((e) => e.categoryId == 'food'), true);
    });
    test('خدت income plus transport expense in one sentence', () {
      final r = parseVoiceMulti('خدت 500 جنيه وخدت تاكسي بعشرين', cats);
      expect(r.length, 2);
      expect(r[0].amount, 500);
      expect(r[0].isIncome, true);
      expect(r[1].amount, 20);
      expect(r[1].categoryId, 'transport');
      expect(r[1].isIncome, false);
    });
    test('compound number word is one amount, not two', () {
      final r = parseVoiceMulti('دفعت مية وخمسين فاتورة كهربا', cats);
      expect(r.length, 1);
      expect(r.single.amount, 150);
      expect(r.single.categoryId, 'bills');
    });
  });
}
