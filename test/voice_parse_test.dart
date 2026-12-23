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
      final r = parseVoiceMulti(
          'صرفت ب 10 جنيه عيش و 15 فول و 20 جنيه مواصلات', cats);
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
      final r =
          parseVoiceMulti('عيش بعشرة وفول بخمستاشر ومواصلات بعشرين', cats);
      expect(r.length, 3);
      expect(r.map((e) => e.amount).toList(), [10, 15, 20]);
      expect(
          r.map((e) => e.categoryId).toList(), ['food', 'food', 'transport']);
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
      final r =
          parseVoiceMulti('جبت شاي بعشرين وفراخ بمية وخضار بتلاتين', cats);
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

  group('quantity numbers are not amounts', () {
    test('ahmed sentence: kilos with prices are two transactions', () {
      final r = parseVoiceMulti(
          '2 كيلو برتقال ب 70 جنيه و 10 كيلو بصل ب 100 جنيه', cats);
      expect(r.length, 2);
      expect(r.map((e) => e.amount).toList(), [70, 100]);
      expect(r.every((e) => e.categoryId == 'food'), true);
      expect(r.map((e) => e.note).toList(), ['2 كيلو برتقال', '10 كيلو بصل']);
      expect(r.fold(0.0, (s, e) => s + (e.amount ?? 0)), 170);
    });
    test('unit without quantity number', () {
      final r = parseVoiceMulti('كيلو بصل ب100', cats);
      expect(r.length, 1);
      expect(r.single.amount, 100);
      expect(r.single.categoryId, 'food');
      expect(r.single.note, 'كيلو بصل');
    });
    test('boxes with word price', () {
      final r = parseVoiceMulti('3 علب لبن بخمسين', cats);
      expect(r.length, 1);
      expect(r.single.amount, 50);
      expect(r.single.categoryId, 'food');
      expect(r.single.note, '3 علب لبن');
    });
    test('fractions: نص كيلو / ربع كيلو', () {
      final meat = parseVoiceMulti('نص كيلو لحمة ب200', cats);
      expect(meat.length, 1);
      expect(meat.single.amount, 200);
      expect(meat.single.categoryId, 'food');
      expect(meat.single.note, 'نص كيلو لحمة');
      final cheese = parseVoiceMulti('ربع كيلو جبنة ب40', cats);
      expect(cheese.length, 1);
      expect(cheese.single.amount, 40);
      expect(cheese.single.categoryId, 'food');
      expect(cheese.single.note, 'ربع كيلو جبنة');
    });
    test('quantity in words with word price', () {
      final r = parseVoiceMulti('اتنين كيلو برتقال بسبعين', cats);
      expect(r.length, 1);
      expect(r.single.amount, 70);
      expect(r.single.categoryId, 'food');
    });
    test('bare quantity before product with بـ price', () {
      final r = parseVoiceMulti('2 برتقال ب70 و3 بصل ب100', cats);
      expect(r.map((e) => e.amount).toList(), [70, 100]);
      expect(r.every((e) => e.categoryId == 'food'), true);
    });
    test('grams, liters, loaves, pieces, bag', () {
      final r = parseVoiceMulti('500 جرام جبنة ب80 و2 لتر لبن ب60', cats);
      expect(r.map((e) => e.amount).toList(), [80, 60]);
      expect(r.every((e) => e.categoryId == 'food'), true);
      final bread = parseVoiceMulti('5 أرغفة عيش بعشرة', cats);
      expect(bread.single.amount, 10);
      expect(bread.single.categoryId, 'food');
      final chicken = parseVoiceMulti('4 قطع فراخ بمية', cats);
      expect(chicken.single.amount, 100);
      expect(chicken.single.categoryId, 'food');
      final rice = parseVoiceMulti('كيس رز ب90', cats);
      expect(rice.single.amount, 90);
      expect(rice.single.categoryId, 'food');
    });
    test('quantity with no price is not an amount', () {
      final r = parseVoiceMulti('جبت 2 كيلو برتقال', cats);
      expect(r.length, 1);
      expect(r.single.amount, isNull);
      expect(r.single.categoryId, 'food');
    });
    test('extractAmount skips quantities', () {
      expect(extractAmount('2 كيلو برتقال ب70 جنيه'), 70);
      expect(extractAmount('اتنين كيلو برتقال بسبعين'), 70);
      expect(extractAmount('2 برتقال ب70'), 70);
      expect(extractAmount('جبت 2 كيلو برتقال'), isNull);
    });
    test('fruit and vegetable keywords are food', () {
      final r =
          parseVoiceMulti('جبت ليمون بعشرين وخيار بخمستاشر وموز بتلاتين', cats);
      expect(r.length, 3);
      expect(r.map((e) => e.amount).toList(), [20, 15, 30]);
      expect(r.every((e) => e.categoryId == 'food'), true);
    });
  });

  group('fractions and إلا prices', () {
    test('quantity with ونص/وربع/إلا ربع stays quantity', () {
      final cases = <String, (double, String)>{
        '2 كيلو ونص برتقال ب90': (90, '2 كيلو ونص برتقال'),
        'كيلو وربع لحمة ب300': (300, 'كيلو وربع لحمة'),
        '3 كيلو إلا ربع بصل ب80': (80, '3 كيلو إلا ربع بصل'),
        'نص كيلو وربع جبنة ب60': (60, 'نص كيلو وربع جبنة'),
        'خمسة كيلو بطاطس بمية': (100, 'خمسة كيلو بطاطس'),
        '2 ونص كيلو برتقال ب90': (90, '2 ونص كيلو برتقال'),
        'اتنين ونص كيلو برتقال بسبعين': (70, 'اتنين ونص كيلو برتقال'),
        '3 وربع كيلو بصل ب80': (80, '3 وربع كيلو بصل'),
        '5 إلا ربع كيلو بطاطس بمية': (100, '5 إلا ربع كيلو بطاطس'),
        'خمسة إلا ربع كيلو بطاطس بمية': (100, 'خمسة إلا ربع كيلو بطاطس'),
        'لتر ونص لبن ب75': (75, 'لتر ونص لبن'),
        'نص دستة بيض ب90': (90, 'نص دستة بيض'),
      };
      cases.forEach((phrase, expected) {
        final r = parseVoiceMulti(phrase, cats);
        expect(r.length, 1, reason: phrase);
        expect(r.single.amount, expected.$1, reason: phrase);
        expect(r.single.categoryId, 'food', reason: phrase);
        expect(r.single.note, expected.$2, reason: phrase);
      });
      // كمية من غير سعر مش مبلغ.
      expect(
          parseVoiceMulti('جبت 2 ونص كيلو برتقال', cats).single.amount, isNull);
      expect(parseVoiceMulti('خمسة إلا ربع كيلو بطاطس', cats).single.amount,
          isNull);
    });

    test('mixed market sentence with fractions is three transactions', () {
      final r = parseVoiceMulti(
          '2 كيلو ونص برتقال ب90 وكيلو وربع لحمة ب300 ونص كيلو جبنة ب60', cats);
      expect(r.length, 3);
      expect(r.map((e) => e.amount).toList(), [90, 300, 60]);
      expect(r.every((e) => e.categoryId == 'food'), true);
      expect(r.map((e) => e.note).toList(),
          ['2 كيلو ونص برتقال', 'كيلو وربع لحمة', 'نص كيلو جبنة']);
    });

    test('price before وكيلو next item is not swallowed as quantity', () {
      final r = parseVoiceMulti('جبت برتقال ب90 وكيلو بصل ب80', cats);
      expect(r.map((e) => e.amount).toList(), [90, 80]);
      expect(r.every((e) => e.categoryId == 'food'), true);
      final boxes =
          parseVoiceMulti('اشتريت 3 علب لبن بخمسين وعلبة جبنة ب40', cats);
      expect(boxes.map((e) => e.amount).toList(), [50, 40]);
      expect(boxes.every((e) => e.categoryId == 'food'), true);
      final rice = parseVoiceMulti('جبت 5 كيلو رز ب200 وكيلو سكر ب40', cats);
      expect(rice.map((e) => e.amount).toList(), [200, 40]);
    });

    test('ونص/وربع after price adds fraction of a pound', () {
      expect(
          parseVoiceMulti('جبت برتقال بسبعين ونص', cats).single.amount, 70.5);
      expect(parseVoiceMulti('جبت برتقال بخمسة وسبعين ونص', cats).single.amount,
          75.5);
      expect(
          parseVoiceMulti('جبت برتقال بسبعين وربع', cats).single.amount, 70.25);
      expect(parseVoiceMulti('جبت برتقال ب70 ونص', cats).single.amount, 70.5);
      expect(
          parseVoiceMulti('جبت أكل بسبعين جنيه ونص', cats).single.amount, 70.5);
      expect(
          parseVoiceMulti('ركبت ميكروباص بخمسة ونص', cats).single.amount, 5.5);
      expect(parseVoiceMulti('دفعت سبعين ونص فاتورة كهربا', cats).single.amount,
          70.5);
      expect(
          parseVoiceMulti('دفعت سبعين ونص فاتورة كهربا', cats)
              .single
              .categoryId,
          'bills');
    });

    test('ونص after ألف is half a thousand', () {
      expect(parseVoiceMulti('اشتريت هدوم بألف ونص', cats).single.amount, 1500);
      expect(parseVoiceMulti('دفعت إيجار ألفين ونص', cats).single.amount, 2500);
      final salary = parseVoiceMulti('قبضت مرتب خمسة آلاف ونص', cats);
      expect(salary.single.amount, 5500);
      expect(salary.single.categoryId, 'salary');
      expect(salary.single.isIncome, true);
      expect(parseVoiceMulti('خدت ألف ونص', cats).single.amount, 1500);
      expect(parseVoiceMulti('خدت ألف ونص', cats).single.isIncome, true);
      expect(parseVoiceMulti('دفعت 1000 ونص إيجار', cats).single.amount, 1500);
      final bonus =
          parseVoiceMulti('قبضت مرتب خمسة آلاف ومكافأة ألف ونص', cats);
      expect(bonus.map((e) => e.amount).toList(), [5000, 1500]);
      expect(bonus.every((e) => e.isIncome), true);
    });

    test('ونص كيلو after a price is next item quantity, not fraction', () {
      final r = parseVoiceMulti('جبت برتقال ب90 ونص كيلو جبنة ب60', cats);
      expect(r.map((e) => e.amount).toList(), [90, 60]);
      expect(r.map((e) => e.note).toList(), ['برتقال', 'نص كيلو جبنة']);
      final words =
          parseVoiceMulti('جبت برتقال بسبعين ونص كيلو جبنة بستين', cats);
      expect(words.map((e) => e.amount).toList(), [70, 60]);
      final chicken = parseVoiceMulti('جبت أكل بخمسين ونص فرخة ب100', cats);
      expect(chicken.map((e) => e.amount).toList(), [50, 100]);
      expect(chicken.every((e) => e.categoryId == 'food'), true);
    });

    test('إلا subtracts from price instead of a second transaction', () {
      final meat = parseVoiceMulti('جبت لحمة بمية إلا عشرة', cats);
      expect(meat.length, 1);
      expect(meat.single.amount, 90);
      expect(meat.single.categoryId, 'food');
      expect(parseVoiceMulti('جبت لحمة بتلتمية إلا خمسين', cats).single.amount,
          250);
      expect(
          parseVoiceMulti('جبت برتقال بمية جنيه إلا عشرة', cats).single.amount,
          90);
      expect(
          parseVoiceMulti('صرفت 100 إلا 10 على أكل', cats).single.amount, 90);
      final income = parseVoiceMulti('خدت ألف إلا مية', cats);
      expect(income.single.amount, 900);
      expect(income.single.isIncome, true);
      expect(income.single.categoryId, 'income_other');
      final mixed = parseVoiceMulti('خدت ألف إلا مية وخدت تاكسي بعشرين', cats);
      expect(mixed.map((e) => e.amount).toList(), [900, 20]);
      expect(mixed[0].isIncome, true);
      expect(mixed[1].categoryId, 'transport');
      expect(mixed[1].isIncome, false);
      final market = parseVoiceMulti(
          '2 كيلو برتقال بسبعين ونص و3 كيلو بصل بمية إلا عشرة', cats);
      expect(market.map((e) => e.amount).toList(), [70.5, 90]);
      expect(market.every((e) => e.categoryId == 'food'), true);
    });

    test('إلا ربع after price subtracts a quarter', () {
      expect(parseVoiceMulti('ركبت ميكروباص بخمسة إلا ربع', cats).single.amount,
          4.75);
      expect(parseVoiceMulti('جبت أكل بخمسة جنيه إلا ربع', cats).single.amount,
          4.75);
      expect(
          parseVoiceMulti('جبت لحمة ب300 إلا ربع', cats).single.amount, 299.75);
    });

    test('بجنيه and نص جنيه are amounts', () {
      expect(parseVoiceMulti('اشتريت عيش بجنيه', cats).single.amount, 1);
      expect(parseVoiceMulti('اشتريت عيش بجنيه ونص', cats).single.amount, 1.5);
      expect(parseVoiceMulti('اشتريت عيش بنص جنيه', cats).single.amount, 0.5);
      expect(parseVoiceMulti('اشتريت عيش بربع جنيه', cats).single.amount, 0.25);
      expect(
          parseVoiceMulti('اشتريت عيش بجنيهين ونص', cats).single.amount, 2.5);
      expect(parseVoiceMulti('اشتريت عيش بجنيه ونص', cats).single.categoryId,
          'food');
    });

    test('non-market quantities: recharge, rides, bills, income', () {
      final recharge = parseVoiceMulti('شحنت 3 كروت ب100', cats);
      expect(recharge.single.amount, 100);
      expect(recharge.single.categoryId, 'bills');
      expect(
          parseVoiceMulti('شحنت 3 كروت بمية إلا عشرة', cats).single.amount, 90);
      final rides = parseVoiceMulti('ركبت 2 ميكروباص ب20', cats);
      expect(rides.single.amount, 20);
      expect(rides.single.categoryId, 'transport');
      expect(parseVoiceMulti('اشتريت 4 تذاكر مترو ب40', cats).single.categoryId,
          'transport');
      expect(parseVoiceMulti('دفعت 3 فواتير ب600', cats).single.categoryId,
          'bills');
      final transfers = parseVoiceMulti('خدت 3 حوالات ب1000', cats);
      expect(transfers.single.amount, 1000);
      expect(transfers.single.isIncome, true);
    });

    test('extractAmount agrees on fractions and إلا', () {
      expect(extractAmount('جبت برتقال بسبعين ونص'), 70.5);
      expect(extractAmount('جبت لحمة بمية إلا عشرة'), 90);
      expect(extractAmount('اشتريت هدوم بألف ونص'), 1500);
      expect(extractAmount('قبضت مرتب خمسة آلاف ونص'), 5500);
      expect(extractAmount('اشتريت عيش بجنيه ونص'), 1.5);
      expect(extractAmount('اشتريت عيش بنص جنيه'), 0.5);
      expect(extractAmount('2 ونص كيلو برتقال ب90'), 90);
      expect(extractAmount('اتنين ونص كيلو برتقال بسبعين'), 70);
      expect(extractAmount('5 إلا ربع كيلو بطاطس بمية'), 100);
      expect(extractAmount('شحنت 3 كروت بمية إلا عشرة'), 90);
      expect(extractAmount('جبت برتقال ب90 وكيلو بصل ب80'), 90);
      expect(extractAmount('كيلو وربع لحمة بتلتمية'), 300);
    });
  });
}
