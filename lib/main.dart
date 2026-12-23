import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'updater.dart';

const kBg = Color(0xFF0B0D10);
const kCard = Color(0xFF1A1E24);
const kAccent = Color(0xFF9BD189);
const kSub = Color(0xFF9AA4AE);
const kRed = Color(0xFFE57373);
const kOrange = Color(0xFFF5B041);

// ---------- Models ----------
class Category {
  Category(
      {required this.id,
      required this.name,
      required this.emoji,
      required this.colorValue,
      this.isIncome = false});
  String id;
  String name;
  String emoji;
  int colorValue;
  bool isIncome;
  Color get color => Color(colorValue);
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'emoji': emoji,
        'color': colorValue,
        'income': isIncome,
      };
  factory Category.fromJson(Map<String, dynamic> j) => Category(
        id: j['id'] as String,
        name: j['name'] as String,
        emoji: j['emoji'] as String? ?? '📦',
        colorValue: j['color'] as int? ?? 0xFF9BD189,
        isIncome: j['income'] as bool? ?? false,
      );
}

const kGeneralListId = 'general';
const kAllListsId = 'all';

/// قائمة مصروفات منفصلة (محفظة): البيت، الشغل... لكل قائمة ميزانيتها.
class ExpenseList {
  ExpenseList(
      {required this.id, required this.name, this.emoji = '📋', this.budget});
  String id;
  String name;
  String emoji;
  double? budget;
  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'emoji': emoji, 'budget': budget};
  factory ExpenseList.fromJson(Map<String, dynamic> j) => ExpenseList(
        id: j['id'] as String,
        name: j['name'] as String? ?? 'قائمة',
        emoji: j['emoji'] as String? ?? '📋',
        budget: (j['budget'] as num?)?.toDouble(),
      );
}

List<ExpenseList> defaultExpenseLists({double? generalBudget}) => [
      ExpenseList(
          id: kGeneralListId, name: 'عام', emoji: '📋', budget: generalBudget),
    ];

class Tx {
  Tx(
      {required this.id,
      required this.amount,
      required this.isIncome,
      required this.categoryId,
      required this.date,
      this.note = '',
      this.listId = kGeneralListId});
  String id;
  double amount;
  bool isIncome;
  String categoryId;
  DateTime date;
  String note;
  String listId;
  Map<String, dynamic> toJson() => {
        'id': id,
        'amount': amount,
        'income': isIncome,
        'cat': categoryId,
        'date': date.toIso8601String(),
        'note': note,
        'list': listId,
      };
  factory Tx.fromJson(Map<String, dynamic> j) => Tx(
        id: j['id'] as String,
        amount: (j['amount'] as num).toDouble(),
        isIncome: j['income'] as bool? ?? false,
        categoryId: j['cat'] as String,
        date: DateTime.parse(j['date'] as String),
        note: j['note'] as String? ?? '',
        // بيانات قديمة من غير قائمة تروح «عام» من غير ما تتكسر.
        listId: j['list'] as String? ?? kGeneralListId,
      );
}

// ---------- Recurring transactions ----------
class RecurringTx {
  RecurringTx(
      {required this.id,
      required this.amount,
      required this.categoryId,
      required this.dayOfMonth,
      this.isIncome = false,
      this.note = '',
      this.listId = kGeneralListId,
      this.enabled = true,
      required this.createdAt,
      this.lastPostedMonth});
  String id;
  double amount;
  String categoryId;
  int dayOfMonth; // 1..31, clamped to the month's last day
  bool isIncome;
  String note;
  String listId;
  bool enabled;
  DateTime createdAt;
  String? lastPostedMonth; // 'yyyy-MM' of the last month already posted
  Map<String, dynamic> toJson() => {
        'id': id,
        'amount': amount,
        'cat': categoryId,
        'day': dayOfMonth,
        'income': isIncome,
        'note': note,
        'list': listId,
        'enabled': enabled,
        'created': createdAt.toIso8601String(),
        'lastPosted': lastPostedMonth,
      };
  factory RecurringTx.fromJson(Map<String, dynamic> j) => RecurringTx(
        id: j['id'] as String,
        amount: (j['amount'] as num).toDouble(),
        categoryId: j['cat'] as String,
        dayOfMonth: (j['day'] as num?)?.toInt() ?? 1,
        isIncome: j['income'] as bool? ?? false,
        note: j['note'] as String? ?? '',
        listId: j['list'] as String? ?? kGeneralListId,
        enabled: j['enabled'] as bool? ?? true,
        createdAt:
            DateTime.tryParse(j['created'] as String? ?? '') ?? DateTime.now(),
        lastPostedMonth: j['lastPosted'] as String?,
      );
}

String monthKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}';

int daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// The date a recurring item falls on in [year]/[month] (day clamped).
DateTime recurringDateIn(RecurringTx r, int year, int month) {
  final last = daysInMonth(year, month);
  return DateTime(year, month, r.dayOfMonth > last ? last : r.dayOfMonth, 9);
}

/// Pure: creates every due transaction up to [now] (catching up months the
/// app was not opened, capped at 24) and advances lastPostedMonth so the
/// same month never posts twice. A month whose due date is before the item
/// was created is skipped, so creating on the 20th with day 1 starts next
/// month instead of backdating.
List<Tx> materializeRecurring(List<RecurringTx> recs, DateTime now) {
  final created = <Tx>[];
  for (final r in recs) {
    if (!r.enabled) continue;
    var cursor = r.lastPostedMonth != null
        ? DateTime(int.parse(r.lastPostedMonth!.substring(0, 4)),
            int.parse(r.lastPostedMonth!.substring(5, 7)) + 1)
        : DateTime(r.createdAt.year, r.createdAt.month);
    var guard = 0;
    while (guard++ < 24) {
      final due = recurringDateIn(r, cursor.year, cursor.month);
      if (due.isAfter(now)) break;
      final createdDay =
          DateTime(r.createdAt.year, r.createdAt.month, r.createdAt.day);
      if (!DateTime(due.year, due.month, due.day).isBefore(createdDay)) {
        created.add(Tx(
          id: 'rec-${r.id}-${monthKey(due)}',
          amount: r.amount,
          isIncome: r.isIncome,
          categoryId: r.categoryId,
          date: due,
          note: r.note,
          listId: r.listId,
        ));
      }
      r.lastPostedMonth = monthKey(due);
      cursor = DateTime(cursor.year, cursor.month + 1);
    }
  }
  return created;
}

/// Pure: which budget thresholds (80 / 100 percent) are newly crossed.
List<int> budgetThresholdsCrossed(
    {required double monthExpense,
    required double? budget,
    required Set<int> alreadyNotified}) {
  if (budget == null || budget <= 0) return const [];
  final ratio = monthExpense / budget;
  return [
    if (ratio >= 0.8 && !alreadyNotified.contains(80)) 80,
    if (ratio >= 1.0 && !alreadyNotified.contains(100)) 100,
  ];
}

List<Category> defaultCategories() => [
      Category(id: 'food', name: 'أكل', emoji: '🍔', colorValue: 0xFFF5B041),
      Category(
          id: 'transport',
          name: 'مواصلات',
          emoji: '🚌',
          colorValue: 0xFF76C7C0),
      Category(
          id: 'bills', name: 'فواتير', emoji: '💡', colorValue: 0xFFFFD54F),
      Category(
          id: 'shopping', name: 'تسوق', emoji: '🛒', colorValue: 0xFFBB8FCE),
      Category(id: 'health', name: 'صحة', emoji: '💊', colorValue: 0xFFE57373),
      Category(id: 'fun', name: 'ترفيه', emoji: '🎮', colorValue: 0xFF64B5F6),
      Category(id: 'home', name: 'بيت', emoji: '🏠', colorValue: 0xFF81C784),
      Category(id: 'other', name: 'أخرى', emoji: '📦', colorValue: 0xFF9AA4AE),
      Category(
          id: 'salary',
          name: 'مرتب',
          emoji: '💼',
          colorValue: 0xFF9BD189,
          isIncome: true),
      Category(
          id: 'income_other',
          name: 'دخل آخر',
          emoji: '💵',
          colorValue: 0xFF4DB6AC,
          isIncome: true),
    ];

// ---------- Voice parsing (pure, unit-tested) ----------
class VoiceParse {
  VoiceParse(
      {this.amount,
      this.categoryId,
      this.isIncome = false,
      this.heard = '',
      this.note = ''});
  double? amount;
  String? categoryId;
  bool isIncome;
  String heard;
  String note;
}

String normalizeArabic(String s) {
  var t = s;
  const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < 10; i++) {
    t = t.replaceAll(arabicDigits[i], '$i');
  }
  t = t.replaceAll('٬', '').replaceAll('٫', '.');
  t = t.replaceAll(RegExp(r'[ً-ٰٟ]'), ''); // diacritics
  t = t.replaceAll('إ', 'ا').replaceAll('أ', 'ا').replaceAll('آ', 'ا');
  t = t.replaceAll('ة', 'ه').replaceAll('ى', 'ي');
  return t.toLowerCase();
}

const _units = {
  'واحد': 1,
  'واحده': 1,
  'اتنين': 2,
  'اثنين': 2,
  'تلاته': 3,
  'ثلاثه': 3,
  'اربعه': 4,
  'خمسه': 5,
  'سته': 6,
  'سبعه': 7,
  'تمانيه': 8,
  'ثمانيه': 8,
  'تسعه': 9,
  'عشره': 10,
  'عشر': 10,
  'احد': 1,
  'اثنا': 2,
  'حداشر': 11,
  'اتناشر': 12,
  'تلتاشر': 13,
  'اربعتاشر': 14,
  'خمستاشر': 15,
  'ستاشر': 16,
  'سبعتاشر': 17,
  'تمنتاشر': 18,
  'تسعتاشر': 19,
};
const _tens = {
  'عشرين': 20,
  'تلاتين': 30,
  'ثلاثين': 30,
  'اربعين': 40,
  'خمسين': 50,
  'ستين': 60,
  'سبعين': 70,
  'تمانين': 80,
  'ثمانين': 80,
  'تسعين': 90,
};
const _hundreds = {
  'ميه': 100,
  'مائه': 100,
  'مايه': 100,
  'متين': 200,
  'ميتين': 200,
  'مائتين': 200,
  'تلتميه': 300,
  'ثلاثمائه': 300,
  'ربعمية': 400,
  'اربعمية': 400,
  'اربعمائه': 400,
  'خمسميه': 500,
  'خمسمائه': 500,
  'ستمية': 600,
  'ستمائه': 600,
  'سبعمية': 700,
  'سبعمائه': 700,
  'تمنمية': 800,
  'ثمانمائه': 800,
  'تسعمية': 900,
  'تسعمائه': 900,
};

/// وحدات كمية: الرقم قبلها كمية مش مبلغ
/// («2 كيلو برتقال ب70» السعر 70، و«3 علب لبن بخمسين» السعر خمسين).
const _quantityUnits = {
  'كيلو',
  'كيلوين',
  'كيلوجرام',
  'كيلوغرام',
  'جرام',
  'غرام',
  'لتر',
  'لترين',
  'علبه',
  'علب',
  'علبتين',
  'كيس',
  'اكياس',
  'كيسين',
  'رغيف',
  'ارغفه',
  'رغيفين',
  'قطعه',
  'قطع',
  'قطعتين',
  'حبه',
  'حبات',
  'حبتين',
  'دسته',
  'كرتونه',
  'كراتين',
  'ازازه',
  'قزازه',
  'ازايز',
  'طبق',
  'اطباق',
  'كوبايه',
  'معلقه',
  'شوال',
  'صندوق',
  'صناديق',
  'باكو',
  'ظرف',
  'لفه',
  'حزمه',
  'ربطه',
  'قرص',
  'اقراص',
  'برطمان',
  'جردل',
  'صفيحه',
  'متر',
  'سم',
};

bool _isQuantityUnit(String normToken) {
  // «وكيلو» بواو العطف بداية صنف جديد، مش وحدة للرقم اللي قبلها:
  // «برتقال ب90 وكيلو بصل ب80» السعر 90 مش كمية.
  return _quantityUnits.contains(normToken);
}

/// كسور منطوقة: نص/ربع. بعد السعر «بسبعين ونص» = 70.5،
/// وبعد ألف «ألف ونص» = 1500 (نص الألف)، و«خمسة آلاف ونص» = 5500.
const _fractionWords = {'نص': 0.5, 'نصف': 0.5, 'ربع': 0.25};

/// قيمة «ونص/وربع» لو الكلمة كده، وإلا null.
double? _waFraction(String normToken) {
  if (normToken.startsWith('و') && normToken.length > 1) {
    return _fractionWords[normToken.substring(1)];
  }
  return null;
}

bool _isGeniehWord(String normToken) =>
    normToken == 'جنيه' || normToken == 'جنيها' || normToken == 'جنيهات';

/// الكسر بيتحسب من الألف/المليون لو آخر كلمة في المبلغ كده
/// («ألف ونص» 1500)، ولو المبلغ رقم صحيح من الآلاف («1000 ونص» 1500)،
/// وغير كده كسر جنيه («بسبعين ونص» 70.5).
double _scaledFraction(double base, double fraction, String lastNormToken) {
  var last = lastNormToken;
  if ((last.startsWith('ب') || last.startsWith('و')) && last.length > 1) {
    last = last.substring(1);
  }
  if (last == 'الف' || last == 'الاف' || last == 'الفين') {
    return fraction * 1000;
  }
  if (last == 'مليون') return fraction * 1000000;
  if (base >= 1000 && base % 1000 == 0) return fraction * 1000;
  return fraction;
}

/// رقم منطوق واحد عند موضع معين (أرقام أو كلمات مركبة زي «خمسة وعشرين»)
/// وقيمته وعدد كلماته، عشان «إلا» تطرح الرقم اللي بعدها بس.
(double, int)? _spokenNumberAt(List<String> words, int start) {
  if (start >= words.length) return null;
  final digit = RegExp(r'^[وب]?(\d[\d,]*(?:\.\d+)?)$').firstMatch(words[start]);
  if (digit != null) {
    final v = double.tryParse(digit.group(1)!.replaceAll(',', ''));
    return v == null ? null : (v, 1);
  }
  if (!_isNumberWord(words[start])) return null;
  var j = start + 1;
  while (j < words.length &&
      _isNumberWord(words[j]) &&
      (words[j].startsWith('و') ||
          words[j] == 'عشر' ||
          words[j] == 'الف' ||
          words[j] == 'الاف' ||
          words[j] == 'مليون')) {
    j++;
  }
  final v = extractAmount(words.sublist(start, j).join(' '));
  return v == null ? null : (v, j - start);
}

/// Extract an amount from spoken Arabic: digits (٥٠ / 50 / 1,500) or number
/// words (خمسين، مية وخمسين، ألف وخمسمية، خمسة آلاف، ألفين).
/// أرقام الكمية قبل وحدة (2 كيلو) أو قبل منتج وسعره بعده بـ«بـ»
/// (2 برتقال ب70) مش مبالغ وتتخطى.
double? extractAmount(String raw) {
  final t = normalizeArabic(raw);
  for (final digitMatch in RegExp(r'\d[\d,]*(?:\.\d+)?').allMatches(t)) {
    final afterWords = t
        .substring(digitMatch.end)
        .replaceAll(RegExp(r'[^0-9a-zA-Z\u0600-\u06FF\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final nextWord = afterWords.isEmpty ? '' : afterWords.first;
    if (_isQuantityUnit(nextWord)) continue; // 2 كيلو = كمية
    // «2 ونص كيلو برتقال ب90» و«5 إلا ربع كيلو بطاطس بمية» كمية،
    // لكن «ب90 ونص كيلو جبنة ب60» التسعين سعر والنص كمية اللي بعده.
    final digitPriceMarked =
        t.substring(0, digitMatch.start).trimRight().endsWith('ب');
    if (!digitPriceMarked &&
        _waFraction(nextWord) != null &&
        afterWords.length > 1 &&
        _isQuantityUnit(afterWords[1])) {
      continue;
    }
    if (!digitPriceMarked &&
        nextWord == 'الا' &&
        afterWords.length > 2 &&
        (_fractionWords.containsKey(afterWords[1]) ||
            _isNumberWord(afterWords[1]) ||
            RegExp(r'^\d').hasMatch(afterWords[1])) &&
        _isQuantityUnit(afterWords[2])) {
      continue;
    }
    final before = t.substring(0, digitMatch.start);
    final priceMarked = before.endsWith('ب') || _isGeniehWord(nextWord);
    if (!priceMarked) {
      // رقم عارٍ قبل منتج وسعره جاي بعده في نفس العبارة = كمية
      // («3 كروت بمية»، «2 ونص برتقال ب90»). «ونص» مش فاصل صنف.
      var quantity = false;
      for (var j = 0; j < afterWords.length; j++) {
        final w = afterWords[j];
        if (_waFraction(w) != null && j == 0) continue;
        if (w.startsWith('و') && w.length > 1) break;
        if (w == 'و') break;
        if (w.startsWith('ب') &&
            (_isNumberWord(w) || RegExp(r'^ب\d').hasMatch(w))) {
          quantity = true;
          break;
        }
      }
      if (quantity) continue;
    }
    final parsed = double.tryParse(digitMatch.group(0)!.replaceAll(',', ''));
    if (parsed == null || parsed <= 0) continue;
    var v = parsed;
    var k = 0;
    if (k < afterWords.length && _isGeniehWord(afterWords[k])) k++;
    final fraction = k < afterWords.length ? _waFraction(afterWords[k]) : null;
    if (fraction != null) {
      // «ب90 ونص كيلو جبنة ب60» النص كمية الصنف اللي بعده، مش كسر سعر.
      final quantityNext =
          k + 1 < afterWords.length && _isQuantityUnit(afterWords[k + 1]);
      var productPriceNext = false;
      if (!quantityNext) {
        for (var j = k + 1; j < afterWords.length; j++) {
          final w = afterWords[j];
          if (w.startsWith('و') && w.length > 1) break;
          if (w.startsWith('ب') &&
              (_isNumberWord(w) || RegExp(r'^ب\d').hasMatch(w))) {
            productPriceNext = j > k + 1;
            break;
          }
        }
      }
      if (!quantityNext && !productPriceNext) {
        v += _scaledFraction(v, fraction, '');
      }
    } else if (k + 1 < afterWords.length && afterWords[k] == 'الا') {
      // «100 إلا 10» = 90، و«300 إلا ربع» = 299.75.
      final subWord = afterWords[k + 1];
      final subFraction = _fractionWords[subWord];
      if (subFraction != null) {
        final quantityNext =
            k + 2 < afterWords.length && _isQuantityUnit(afterWords[k + 2]);
        if (!quantityNext) v -= _scaledFraction(v, subFraction, '');
      } else {
        final subInfo = _spokenNumberAt(afterWords, k + 1);
        if (subInfo != null) {
          final (sub, subLen) = subInfo;
          final quantityNext = k + 1 + subLen < afterWords.length &&
              _isQuantityUnit(afterWords[k + 1 + subLen]);
          if (!quantityNext && sub < v) v -= sub;
        }
      }
    }
    if (v > 0) return v;
  }
  final words = t
      .replaceAll(RegExp(r'[^0-9a-zA-Z\u0600-\u06FF\s]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  var total = 0.0;
  var group = 0.0;
  var adjustment = 0.0; // «ونص» بتزود و«إلا عشرة» بتنقص
  var found = false;
  // آخر كلمة مبلغ اتحسبت فعلًا، عشان «ونص» بعدها بس تتزود
  // («كيلو ونص لحمة بتلتمية» النص كمية، و«بسبعين ونص» كسر سعر).
  var lastAmountIdx = -2;
  for (var idx = 0; idx < words.length; idx++) {
    final rawWord = words[idx];
    // «بجنيه» = 1، «بجنيهين» = 2، «بنص جنيه» = 0.5، «بربع جنيه» = 0.25.
    final geniehMatch = RegExp(r'^[وب]?(جنيهين|جنيه)$').firstMatch(rawWord);
    if (geniehMatch != null &&
        (rawWord.startsWith('ب') ||
            rawWord.startsWith('و') ||
            (idx + 1 < words.length && _waFraction(words[idx + 1]) != null)) &&
        lastAmountIdx != idx - 1) {
      group += geniehMatch.group(1) == 'جنيهين' ? 2 : 1;
      found = true;
      lastAmountIdx = idx;
      continue;
    }
    final fractionGenieh = RegExp(r'^[وب]?(نص|نصف|ربع)$').firstMatch(rawWord);
    if (fractionGenieh != null &&
        idx + 1 < words.length &&
        words[idx + 1] == 'جنيه') {
      group += _fractionWords[fractionGenieh.group(1)]!;
      found = true;
      lastAmountIdx = idx + 1;
      idx++; // كلمة «جنيه» اتحسبت خلاص
      continue;
    }
    // «ونص/وربع» بعد مبلغ: «بسبعين ونص» 70.5، «ألف ونص» 1500.
    // لو بعدها وحدة كمية أو منتج وسعره بعده فهي كمية الصنف اللي بعده:
    // «بسبعين ونص كيلو جبنة بستين» و«بخمسين ونص فرخة ب100».
    final waFraction = _waFraction(rawWord);
    if (waFraction != null) {
      final afterAmount = found &&
          (lastAmountIdx == idx - 1 ||
              (idx >= 2 &&
                  _isGeniehWord(words[idx - 1]) &&
                  lastAmountIdx == idx - 2));
      final quantityNext =
          idx + 1 < words.length && _isQuantityUnit(words[idx + 1]);
      var productPriceNext = false;
      if (!quantityNext) {
        for (var j = idx + 1; j < words.length; j++) {
          if (words[j].startsWith('و') && words[j].length > 1) break;
          if (words[j].startsWith('ب') && _isNumberWord(words[j])) {
            productPriceNext = j > idx + 1;
            break;
          }
        }
      }
      if (afterAmount && !quantityNext && !productPriceNext) {
        adjustment += _scaledFraction(
            total + group + adjustment, waFraction, words[lastAmountIdx]);
        lastAmountIdx = idx;
      }
      continue;
    }
    // «إلا» بعد مبلغ بتنقص اللي بعدها: «بمية إلا عشرة» 90،
    // «ألف إلا مية» 900، «بخمسة جنيه إلا ربع» 4.75.
    // قبل وحدة كمية فهي كمية: «خمسة إلا ربع كيلو» و«كيلو إلا ربع لحمة».
    if (rawWord == 'الا' && found && idx + 1 < words.length) {
      final subFraction = _fractionWords[words[idx + 1]];
      if (subFraction != null) {
        final quantityNext =
            idx + 2 < words.length && _isQuantityUnit(words[idx + 2]);
        if (!quantityNext) {
          adjustment -= _scaledFraction(
              total + group + adjustment, subFraction, words[lastAmountIdx]);
          lastAmountIdx = idx + 1;
          idx++;
        }
        continue;
      }
      final subInfo = _spokenNumberAt(words, idx + 1);
      if (subInfo != null) {
        final (sub, subLen) = subInfo;
        final quantityNext = idx + 1 + subLen < words.length &&
            _isQuantityUnit(words[idx + 1 + subLen]);
        if (!quantityNext && sub < total + group + adjustment) {
          adjustment -= sub;
          lastAmountIdx = idx + subLen;
          idx += subLen;
        }
        continue;
      }
    }
    var w = rawWord;
    if ((w.startsWith('و') || w.startsWith('ب')) && w.length > 1) {
      final stripped = w.substring(1);
      if (_units.containsKey(stripped) ||
          _tens.containsKey(stripped) ||
          _hundreds.containsKey(stripped) ||
          stripped == 'الف' ||
          stripped == 'الاف' ||
          stripped == 'الفين' ||
          stripped == 'مليون') {
        w = stripped;
      }
    }
    // «ميه» after فاتورة or before معدنية is water, not 100.
    if ((w == 'ميه' || w == 'مايه') &&
        ((idx > 0 && words[idx - 1] == 'فاتوره') ||
            (idx + 1 < words.length && words[idx + 1] == 'معدنيه'))) {
      continue;
    }
    if (!_isNumberWord(rawWord)) continue;
    // كمية بالحروف قبل وحدة: «اتنين كيلو برتقال بسبعين»،
    // وقبل كسر ووحدة: «اتنين ونص كيلو»، وقبل «إلا» ووحدة:
    // «خمسة إلا ربع كيلو بطاطس بمية».
    if (idx + 1 < words.length && _isQuantityUnit(words[idx + 1])) {
      continue;
    }
    if (!rawWord.startsWith('ب') &&
        idx + 2 < words.length &&
        _waFraction(words[idx + 1]) != null &&
        _isQuantityUnit(words[idx + 2])) {
      continue;
    }
    if (!rawWord.startsWith('ب') &&
        idx + 3 < words.length &&
        words[idx + 1] == 'الا' &&
        (_fractionWords.containsKey(words[idx + 2]) ||
            _isNumberWord(words[idx + 2])) &&
        _isQuantityUnit(words[idx + 3])) {
      continue;
    }
    // كمية عارية قبل منتج وسعره بعده بـ«بـ» في نفس العبارة:
    // «اتنين برتقال بسبعين» و«اتنين ونص برتقال بسبعين» السعر سبعين بس.
    if (!rawWord.startsWith('ب') &&
        idx + 1 < words.length &&
        !_isNumberWord(words[idx + 1])) {
      var quantity = false;
      for (var j = idx + 1; j < words.length; j++) {
        if (words[j].startsWith('و') &&
            !(j == idx + 1 && _waFraction(words[j]) != null)) {
          break;
        }
        if (words[j].startsWith('ب') && _isNumberWord(words[j])) {
          quantity = true;
          break;
        }
      }
      if (quantity) continue;
    }
    if (_units.containsKey(w)) {
      group += _units[w]!;
    } else if (_tens.containsKey(w)) {
      group += _tens[w]!;
    } else if (_hundreds.containsKey(w)) {
      group += _hundreds[w]!;
    } else if (w == 'الف' || w == 'الاف') {
      total += (group == 0 ? 1 : group) * 1000;
      group = 0;
    } else if (w == 'الفين') {
      total += 2000;
    } else if (w == 'مليون') {
      total += (group == 0 ? 1 : group) * 1000000;
      group = 0;
    } else {
      continue;
    }
    found = true;
    lastAmountIdx = idx;
  }
  final result = total + group + adjustment;
  return (found && result > 0) ? result : null;
}

const _categoryKeywords = <String, List<String>>{
  'food': [
    'اكل',
    'مطعم',
    'فطار',
    'غدا',
    'عشا',
    'قهوه',
    'كشري',
    'بيتزا',
    'سندوتش',
    'خضار',
    'فاكهه',
    'لحمه',
    'فراخ',
    'فرخه',
    'عيش',
    'سوبر ماركت',
    'بقاله',
    'فول',
    'طعميه',
    'شاي',
    'سكر',
    'رز',
    'مكرونه',
    'جبنه',
    'بيض',
    'لبن',
    'عسل',
    'سمك',
    'كبده',
    'حواوشي',
    'بطاطس',
    'طماطم',
    'بصل',
    'زيت',
    'دقيق',
    'حلويات',
    'عصير',
    'مياه معدنيه',
    'ميه معدنيه',
    // فواكه وخضار شائعة
    'برتقال',
    'ليمون',
    'موز',
    'تفاح',
    'عنب',
    'بطيخ',
    'مانجو',
    'مانجه',
    'فراوله',
    'خوخ',
    'مشمش',
    'كمثري',
    'جوافه',
    'رمان',
    'بلح',
    'اناناس',
    'كيوي',
    'افوكادو',
    'خيار',
    'جزر',
    'كوسه',
    'بتنجان',
    'باذنجان',
    'فلفل',
    'جرجير',
    'بقدونس',
    'كزبره',
    'شبت',
    'نعناع',
    'ثوم',
    'بطاطا',
    'قلقاس',
    'ملوخيه',
    'سبانخ',
    'بسله',
    'فاصوليا',
    'لوبيا',
    'عدس',
    'حمص',
    'ترمس',
    'فشار',
    'مكسرات',
    'سوداني',
    'زبيب',
    'سمنه',
    'زبده',
    'قشطه',
    'زبادي',
    'مربي',
    'حلاوه',
    'طحينه',
    'بهارات',
    'توابل',
    'نسكافيه',
    'كاكاو',
    'شيكولاته',
    'بسكوت',
    'كيك',
    'جاتوه',
    'كنافه',
    'بسبوسه',
    'فطير',
    'كرواسون',
    'توست',
    'فينو',
    'جمبري',
    'كابوريا',
    'سجق',
    'بسطرمه',
    'لانشون',
    'كفته',
    'برجر',
    'شاورما',
    'محشي',
    'ممبار',
    'كوارع',
    'ارانب'
  ],
  'transport': [
    'مواصلات',
    'بنزين',
    'تاكسي',
    'اوبر',
    'مترو',
    'اتوبيس',
    'ميكروباص',
    'توكتوك',
    'عربيه',
    'كاوتش',
    'زيت العربيه'
  ],
  'bills': [
    'فاتوره',
    'فواتير',
    'كهربا',
    'كهرباء',
    'مياه',
    'غاز',
    'نت',
    'انترنت',
    'موبايل',
    'شحن',
    'رصيد'
  ],
  'shopping': [
    'تسوق',
    'هدوم',
    'ملابس',
    'جزمه',
    'مول',
    'قميص',
    'بنطلون',
    'فستان',
    'عبايه',
    'جاكيت'
  ],
  'health': ['صيدليه', 'دوا', 'دواء', 'دكتور', 'كشف', 'تحليل', 'مستشفي'],
  'fun': ['سينما', 'لعبه', 'العاب', 'خروجه', 'فسحه', 'اشتراك', 'نتفليكس'],
  'home': ['ايجار', 'بيت', 'صيانه', 'سباك', 'نجار', 'تنضيف'],
  'salary': ['مرتب', 'قبضت', 'راتب'],
  // «خدت» = received money (income) unless a vehicle follows it:
  // transport keywords (تاكسي/ميكروباص/أوبر) are longer, so they win
  // the longest-match in «خدت تاكسي بعشرين».
  'income_other': [
    'جالي',
    'دخل',
    'مكافاه',
    'حواله',
    'بعت',
    'خدت',
    'اخدت',
    'استلمت',
    'وصلني'
  ],
};

/// Longest keyword match wins so «فاتورة كهربا» beats a stray short hit.
String? matchCategory(String raw, List<Category> categories) {
  final t = normalizeArabic(raw);
  String? bestId;
  var bestLen = 0;
  _categoryKeywords.forEach((id, keys) {
    for (final k in keys) {
      if (t.contains(normalizeArabic(k)) && k.length > bestLen) {
        // Only accept if that category still exists.
        if (categories.any((c) => c.id == id)) {
          bestId = id;
          bestLen = k.length;
        }
      }
    }
  });
  // Also match a category by its own name (covers user-added categories).
  for (final c in categories) {
    final name = normalizeArabic(c.name);
    if (name.length > bestLen && t.contains(name)) {
      bestId = c.id;
      bestLen = name.length;
    }
  }
  return bestId;
}

VoiceParse parseVoice(String raw, List<Category> categories) {
  final t = normalizeArabic(raw);
  final result = VoiceParse(heard: raw, amount: extractAmount(raw));
  final bestId = matchCategory(raw, categories);
  result.categoryId = bestId;
  if (bestId != null) {
    result.isIncome = categories.firstWhere((c) => c.id == bestId).isIncome;
  } else if (t.contains('قبضت') ||
      t.contains('مرتب') ||
      t.contains('خدت') ||
      t.contains('اخدت') ||
      t.contains('استلمت') ||
      t.contains('وصلني') ||
      t.contains('جالي')) {
    result.isIncome = true;
  }
  return result;
}

// ---------- Multi-transaction voice parsing ----------
// «صرفت ب 10 جنيه عيش و 15 فول و 20 جنيه مواصلات» →
// 10 أكل (عيش)، 15 أكل (فول)، 20 مواصلات.
// Also handles description-before-amount: «عيش بعشرة وفول بخمستاشر».

const _fillerWords = {
  'صرفت',
  'دفعت',
  'اشتريت',
  'جبت',
  'حطيت',
  'ركبت',
  'شحنت',
  'قبضت',
  'اخدت',
  'خدت',
  'استلمت',
  'وصلني',
  'جالي',
  'ب',
  'جنيه',
  'جنيها',
  'جنيهات',
  'فلوس',
  'كمان',
  'وبعدين',
  'بعدين',
  'النهارده',
  'امبارح',
  'علي', // على بعد التطبيع
  'في',
  'من',
  'حق',
  'ثمن',
  'سعر',
};

bool _isNumberWord(String w) {
  bool check(String s) =>
      _units.containsKey(s) ||
      _tens.containsKey(s) ||
      _hundreds.containsKey(s) ||
      s == 'الف' ||
      s == 'الاف' ||
      s == 'الفين' ||
      s == 'مليون';
  if (check(w)) return true;
  if ((w.startsWith('و') || w.startsWith('ب')) && w.length > 1) {
    return check(w.substring(1));
  }
  return false;
}

class _AmountSpan {
  _AmountSpan(this.start, this.end, this.value);
  final int start; // token index, inclusive
  int end; // token index, exclusive (بيتمد مع «ونص»/«إلا عشرة»)
  double value;
}

/// Parse one spoken sentence into one or more transactions. A single
/// transaction behaves exactly like [parseVoice] (plus a note when a
/// description was spoken).
List<VoiceParse> parseVoiceMulti(String raw, List<Category> categories) {
  final tokens = raw
      .replaceAll(RegExp(r'[،,؛;]'), ' ')
      .split(RegExp(r'\s+'))
      .map((w) => w.replaceAll(RegExp(r'^[«"“”]+|[»"“”\.]+$'), ''))
      .where((w) => w.isNotEmpty)
      .toList();
  final norm = tokens.map(normalizeArabic).toList();

  // Find amount spans: digit tokens (10 / ب10 / و15) and number-word
  // sequences (خمسين، مية وخمسين، خمسة آلاف).
  final digitSpans = <_AmountSpan>[];
  final wordSpans = <_AmountSpan>[];
  final digitRe = RegExp(r'^[وب]?(\d[\d,]*(?:\.\d+)?)$');
  var i = 0;
  while (i < norm.length) {
    final m = digitRe.firstMatch(norm[i]);
    if (m != null) {
      final v = double.tryParse(m.group(1)!.replaceAll(',', ''));
      if (v != null && v > 0) digitSpans.add(_AmountSpan(i, i + 1, v));
      i++;
      continue;
    }
    // «بجنيه» = 1، «بجنيهين» = 2، «بنص جنيه» = 0.5، «بربع جنيه» = 0.25.
    final fractionGenieh = RegExp(r'^[وب]?(نص|نصف|ربع)$').firstMatch(norm[i]);
    if (fractionGenieh != null &&
        i + 1 < norm.length &&
        norm[i + 1] == 'جنيه') {
      wordSpans
          .add(_AmountSpan(i, i + 2, _fractionWords[fractionGenieh.group(1)]!));
      i += 2;
      continue;
    }
    final genieh = RegExp(r'^[وب]?(جنيهين|جنيه)$').firstMatch(norm[i]);
    if (genieh != null &&
        (norm[i].startsWith('ب') ||
            norm[i].startsWith('و') ||
            (i > 0 && norm[i - 1] == 'الا') ||
            (i + 1 < norm.length && _waFraction(norm[i + 1]) != null)) &&
        ![...digitSpans, ...wordSpans].any((span) => span.end == i)) {
      wordSpans.add(_AmountSpan(i, i + 1, genieh.group(1) == 'جنيهين' ? 2 : 1));
      i++;
      continue;
    }
    final bare = (norm[i].startsWith('و') || norm[i].startsWith('ب')) &&
            norm[i].length > 1
        ? norm[i].substring(1)
        : norm[i];
    final waterMiya = (bare == 'ميه' || bare == 'مايه') &&
        ((i > 0 && norm[i - 1] == 'فاتوره') ||
            (i + 1 < norm.length && norm[i + 1] == 'معدنيه'));
    if (_isNumberWord(norm[i]) && !waterMiya) {
      var j = i + 1;
      while (j < norm.length &&
          _isNumberWord(norm[j]) &&
          // A و-prefixed number word continues this amount (مية وخمسين);
          // a plain one only continues thousands (خمسة آلاف).
          (norm[j].startsWith('و') ||
              norm[j] == 'عشر' ||
              norm[j] == 'الف' ||
              norm[j] == 'الاف' ||
              norm[j] == 'مليون')) {
        j++;
      }
      final seq = tokens.sublist(i, j).toList();
      if (normalizeArabic(seq.first).startsWith('ب')) {
        seq[0] = seq.first.substring(1); // بعشرة → عشرة
      }
      final v = extractAmount(seq.join(' '));
      if (v != null && v > 0) wordSpans.add(_AmountSpan(i, j, v));
      i = j;
      continue;
    }
    i++;
  }
  bool priceMarked(_AmountSpan s) =>
      norm[s.start].startsWith('ب') ||
      (s.start > 0 && norm[s.start - 1] == 'ب') ||
      (s.end < norm.length && _isGeniehWord(norm[s.end]));
  final allSpans = [...digitSpans, ...wordSpans]
    ..sort((a, b) => a.start.compareTo(b.start));

  // «ونص/وربع» بعد السعر بتتزود عليه («بسبعين ونص» 70.5، «ألف ونص»
  // 1500)، و«إلا» بتطرح اللي بعدها («بمية إلا عشرة» 90) بدل ما تبقى
  // معاملة تانية. لو الكسر كمية صنف بعده («بسبعين ونص كيلو جبنة
  // بستين»، «بخمسين ونص فرخة ب100») أو «إلا» قبل وحدة كمية
  // («خمسة إلا ربع كيلو») ما بيتلزقش في السعر.
  final mergedSpans = <_AmountSpan>{};
  for (final span in allSpans) {
    if (mergedSpans.contains(span)) continue;
    var probeEnd = span.end;
    if (probeEnd < norm.length && _isGeniehWord(norm[probeEnd])) probeEnd++;
    if (probeEnd >= norm.length) continue;
    final fraction = _waFraction(norm[probeEnd]);
    if (fraction != null) {
      final quantityNext =
          probeEnd + 1 < norm.length && _isQuantityUnit(norm[probeEnd + 1]);
      var productPriceNext = false;
      if (!quantityNext) {
        for (final later in allSpans) {
          if (later.start <= probeEnd || !priceMarked(later)) continue;
          var boundary = norm[later.start].startsWith('و');
          for (var t = probeEnd + 1; t < later.start && !boundary; t++) {
            if (norm[t] == 'و' ||
                (norm[t].startsWith('و') && norm[t].length > 1)) {
              boundary = true;
            }
          }
          productPriceNext = !boundary && later.start > probeEnd + 1;
          break;
        }
      }
      if (!quantityNext && !productPriceNext) {
        span.value += _scaledFraction(span.value, fraction, norm[span.end - 1]);
        span.end = probeEnd + 1;
      }
      continue;
    }
    if (norm[probeEnd] == 'الا' && probeEnd + 1 < norm.length) {
      final subFraction = _fractionWords[norm[probeEnd + 1]];
      if (subFraction != null) {
        final quantityNext =
            probeEnd + 2 < norm.length && _isQuantityUnit(norm[probeEnd + 2]);
        if (!quantityNext) {
          span.value -=
              _scaledFraction(span.value, subFraction, norm[span.end - 1]);
          span.end = probeEnd + 2;
        }
        continue;
      }
      for (final later in allSpans) {
        if (later.start != probeEnd + 1 || mergedSpans.contains(later)) {
          continue;
        }
        final quantityNext =
            later.end < norm.length && _isQuantityUnit(norm[later.end]);
        if (!quantityNext && later.value < span.value) {
          span.value -= later.value;
          span.end = later.end;
          mergedSpans.add(later);
        }
        break;
      }
    }
  }
  digitSpans.removeWhere(mergedSpans.contains);
  wordSpans.removeWhere(mergedSpans.contains);
  allSpans.removeWhere(mergedSpans.contains);

  // أرقام الكمية مش مبالغ: «2 كيلو برتقال ب70 و10 كيلو بصل ب100»
  // معاملتان بس (70 و100)، و«3 علب لبن بخمسين» معاملة واحدة (50).
  // الكمية تفضل في الوصف/الملاحظة، وتتشال من المبالغ بس.
  bool isQuantity(_AmountSpan s) {
    // رقم ملاصق لوحدة كمية: 2 كيلو / 3 علب / اتنين كيلو
    // (حتى لو قبله «بـ»: اشتريت بـ2 كيلو برتقال ب70).
    if (s.end < norm.length && _isQuantityUnit(norm[s.end])) return true;
    // «ب90 ونص كيلو جبنة ب60» التسعين سعر والنص كمية الصنف اللي بعده.
    if (priceMarked(s)) return false;
    // «2 ونص كيلو» و«خمسة إلا ربع كيلو» كمية حتى من غير سعر بعدها.
    if (s.end + 1 < norm.length &&
        _waFraction(norm[s.end]) != null &&
        _isQuantityUnit(norm[s.end + 1])) {
      return true;
    }
    if (s.end + 2 < norm.length &&
        norm[s.end] == 'الا' &&
        (_fractionWords.containsKey(norm[s.end + 1]) ||
            _isNumberWord(norm[s.end + 1])) &&
        _isQuantityUnit(norm[s.end + 2])) {
      return true;
    }
    // رقم عارٍ قبل اسم منتج وسعره بعده بـ«بـ» في نفس العبارة
    // (من غير «و» فاصلة): 2 برتقال ب70، و«2 ونص برتقال ب90»
    // «ونص» جزء من الكمية مش فاصل صنف.
    for (final later in allSpans) {
      if (later.start <= s.start) continue;
      if (!priceMarked(later)) continue;
      var boundary = norm[later.start].startsWith('و');
      for (var t = s.end; t < later.start && !boundary; t++) {
        if (norm[t] == 'و' ||
            (norm[t].startsWith('و') &&
                norm[t].length > 1 &&
                !(t == s.end && _waFraction(norm[t]) != null))) {
          boundary = true;
        }
      }
      if (!boundary) return true;
      break;
    }
    return false;
  }

  digitSpans.removeWhere(isQuantity);
  wordSpans.removeWhere(isQuantity);

  // With 2+ digit amounts, ignore number words (e.g. «فاتورة ميه» is water,
  // not 100). Mixed digit/word sentences still work otherwise.
  final spans = digitSpans.length >= 2
      ? digitSpans
      : ([...digitSpans, ...wordSpans]
        ..sort((a, b) => a.start.compareTo(b.start)));

  if (spans.length <= 1) {
    final single = parseVoice(raw, categories);
    if (spans.length == 1) {
      single.amount = spans.first.value;
      final desc = _cleanDesc([
        ...tokens.sublist(0, spans.first.start),
        ...tokens.sublist(spans.first.end),
      ]);
      if (desc.isNotEmpty) single.note = desc;
    }
    return [single];
  }

  // Description words around each amount. Between two amounts, a «و»
  // separates the previous item's description from the next one's:
  // «10 عيش وفول 15» → عيش for 10, فول for 15.
  final descs = List<String>.filled(spans.length, '');
  final pre = _cleanDesc(tokens.sublist(0, spans.first.start));
  final descBefore = pre.isNotEmpty;
  if (descBefore) descs[0] = pre;
  for (var k = 0; k + 1 < spans.length; k++) {
    final between = tokens.sublist(spans[k].end, spans[k + 1].start);
    var splitAt = -1;
    for (var t = 0; t < between.length; t++) {
      final n = normalizeArabic(between[t]);
      if (n == 'و' || (n.startsWith('و') && n.length > 1)) {
        splitAt = t;
        break;
      }
    }
    if (splitAt >= 0) {
      final before = _cleanDesc(between.sublist(0, splitAt));
      final after = _cleanDesc(between.sublist(splitAt));
      if (before.isNotEmpty) descs[k] = before;
      if (after.isNotEmpty) descs[k + 1] = after;
    } else if (between.isNotEmpty) {
      final cleaned = _cleanDesc(between);
      if (cleaned.isNotEmpty) {
        if (descBefore || descs[k].isNotEmpty) {
          descs[k + 1] = cleaned;
        } else {
          descs[k] = cleaned;
        }
      }
    }
  }
  final post = _cleanDesc(tokens.sublist(spans.last.end));
  if (post.isNotEmpty) {
    descs[spans.length - 1] = descs.last.isEmpty ? post : '${descs.last} $post';
  }

  final globalIncome = norm.any((w) =>
      w == 'قبضت' ||
      w == 'مرتب' ||
      w == 'راتب' ||
      w == 'خدت' ||
      w == 'اخدت' ||
      w == 'استلمت' ||
      w == 'وصلني' ||
      w == 'جالي');
  return [
    for (var k = 0; k < spans.length; k++)
      () {
        final catId = matchCategory(descs[k], categories);
        final isIncome = catId != null
            ? categories.firstWhere((c) => c.id == catId).isIncome
            : globalIncome;
        return VoiceParse(
          amount: spans[k].value,
          categoryId: catId,
          isIncome: isIncome,
          heard: raw,
          note: descs[k],
        );
      }(),
  ];
}

/// Strip filler/currency/verb words and leading «و»/«ب» from a description.
String _cleanDesc(List<String> words) {
  final out = <String>[];
  for (var w in words) {
    var n = normalizeArabic(w);
    if (n == 'و' || n.isEmpty) continue;
    // «ونص/وربع» في نص الوصف تفضل بواوها: «2 كيلو ونص برتقال».
    if (n.startsWith('و') &&
        n.length > 1 &&
        !_isNumberWord(n) &&
        !(_waFraction(n) != null && out.isNotEmpty)) {
      w = w.substring(1);
      n = n.substring(1);
    }
    if (_fillerWords.contains(n)) continue;
    if (n.startsWith('ب') &&
        n.length > 2 &&
        _fillerWords.contains(n.substring(1))) {
      continue;
    }
    out.add(w);
  }
  return out.join(' ').trim();
}

// ---------- Store ----------

/// يبني معاملات جاهزة للحفظ المباشر من نتيجة التحليل الصوتي.
/// يرجع null لو أي مبلغ ناقص أو مش صالح، عشان ما يتحفظش رقم غلط
/// وساعتها نفتح صفحة المراجعة بدل ما نضيّع الكلام.
List<Tx>? buildVoiceTxs(List<VoiceParse> items,
    {required String listId, required DateTime now}) {
  if (items.isEmpty) return null;
  final out = <Tx>[];
  for (var i = 0; i < items.length; i++) {
    final p = items[i];
    final amount = p.amount;
    if (amount == null || amount <= 0) return null;
    out.add(Tx(
      id: '${now.microsecondsSinceEpoch}_$i',
      amount: amount,
      isIncome: p.isIncome,
      categoryId: p.categoryId ?? (p.isIncome ? 'income_other' : 'other'),
      date: now,
      note: p.note,
      listId: listId,
    ));
  }
  return out;
}

/// ملخص قصير لرسالة ما بعد الحفظ المباشر.
String voiceSavedSummary(List<Tx> saved, List<Category> categories) {
  String catName(String id) {
    for (final c in categories) {
      if (c.id == id) return '${c.emoji} ${c.name}';
    }
    return '📦 أخرى';
  }

  if (saved.length == 1) {
    final t = saved.single;
    final kind = t.isIncome ? 'دخل' : 'مصروف';
    return 'اتحفظ على طول ✅ $kind ${fmtMoney(t.amount)} جنيه · ${catName(t.categoryId)}';
  }
  final total = saved.fold(0.0, (sum, t) => sum + t.amount);
  return 'اتحفظ على طول ✅ ${saved.length} معاملات · المجموع ${fmtMoney(total)} جنيه';
}

class ExpenseStore extends ChangeNotifier {
  List<Category> categories = defaultCategories();
  List<Tx> txs = [];
  List<RecurringTx> recurring = [];
  List<ExpenseList> lists = defaultExpenseLists();
  String currentListId = kAllListsId;
  double? monthlyBudget; // legacy: ميزانية «عام» قبل القوائم
  bool budgetAlertsOn = true;
  // مفعّل افتراضيًا: صفحة تأكيد/تعديل بعد التسجيل الصوتي قبل الحفظ.
  bool reviewVoiceBeforeSave = true;
  CustomBudget? customBudget; // ميزانية بعدد أيام يختاره أحمد
  // monthKey -> thresholds already notified that month (80 / 100)
  Map<String, Set<int>> budgetNotified = {};
  bool loaded = false;
  bool _checkingAlerts = false;

  ExpenseList listById(String id) => lists.firstWhere((l) => l.id == id,
      orElse: () => ExpenseList(id: id, name: 'عام', emoji: '📋'));

  bool inCurrentList(Tx t) =>
      currentListId == kAllListsId || t.listId == currentListId;

  List<Tx> get filteredTxs => txs.where(inCurrentList).toList();

  String get currentListName => currentListId == kAllListsId
      ? 'الكل'
      : '${listById(currentListId).emoji} ${listById(currentListId).name}';

  /// القائمة اللي تتسجل فيها معاملة جديدة افتراضيًا.
  String get defaultNewListId =>
      currentListId == kAllListsId ? kGeneralListId : currentListId;

  /// ميزانية العرض الحالي: قائمة بعينها، أو مجموع ميزانيات القوائم في «الكل».
  double? get currentBudget {
    if (currentListId != kAllListsId) return listById(currentListId).budget;
    final budgets = lists.map((l) => l.budget).whereType<double>().toList();
    if (budgets.isEmpty) return null;
    return budgets.fold<double>(0, (a, b) => a + b);
  }

  void setCurrentBudget(double? v) {
    if (currentListId == kAllListsId) {
      // في «الكل» الميزانية تتظبط من كل قائمة لوحدها؛ هنا نعدّل «عام».
      listById(kGeneralListId).budget = v;
      monthlyBudget = v;
    } else {
      listById(currentListId).budget = v;
      if (currentListId == kGeneralListId) monthlyBudget = v;
    }
  }

  void setCurrentList(String id) {
    currentListId = id;
    save();
  }

  void addList(ExpenseList l) {
    lists.add(l);
    save();
  }

  void updateList(ExpenseList l) {
    final i = lists.indexWhere((e) => e.id == l.id);
    if (i >= 0) lists[i] = l;
    if (l.id == kGeneralListId) monthlyBudget = l.budget;
    save();
  }

  /// حذف قائمة ينقل معاملاتها ومتكرراتها لـ«عام»، ما بيحذفش حاجة.
  void deleteList(String id) {
    if (id == kGeneralListId) return;
    for (final t in txs) {
      if (t.listId == id) t.listId = kGeneralListId;
    }
    for (final r in recurring) {
      if (r.listId == id) r.listId = kGeneralListId;
    }
    lists.removeWhere((l) => l.id == id);
    if (currentListId == id) currentListId = kAllListsId;
    save();
  }

  Category categoryById(String id) => categories.firstWhere((c) => c.id == id,
      orElse: () =>
          Category(id: id, name: 'أخرى', emoji: '📦', colorValue: 0xFF9AA4AE));

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final catsJson = prefs.getString('categories_v1');
    if (catsJson != null) {
      categories = (jsonDecode(catsJson) as List)
          .map((e) => Category.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    final txJson = prefs.getString('txs_v1');
    if (txJson != null) {
      txs = (jsonDecode(txJson) as List)
          .map((e) => Tx.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    monthlyBudget = prefs.getDouble('monthly_budget');
    final listsJson = prefs.getString('lists_v1');
    if (listsJson != null) {
      lists = (jsonDecode(listsJson) as List)
          .map((e) => ExpenseList.fromJson(e as Map<String, dynamic>))
          .toList();
      if (!lists.any((l) => l.id == kGeneralListId)) {
        lists.insert(
            0,
            ExpenseList(
                id: kGeneralListId,
                name: 'عام',
                emoji: '📋',
                budget: monthlyBudget));
      }
    } else {
      // ترحيل: بياناته الحالية كلها في «عام» بميزانيتها القديمة.
      lists = defaultExpenseLists(generalBudget: monthlyBudget);
    }
    currentListId = prefs.getString('current_list') ?? kAllListsId;
    if (currentListId != kAllListsId &&
        !lists.any((l) => l.id == currentListId)) {
      currentListId = kAllListsId;
    }
    final recJson = prefs.getString('recurring_v1');
    if (recJson != null) {
      recurring = (jsonDecode(recJson) as List)
          .map((e) => RecurringTx.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    budgetAlertsOn = prefs.getBool('budget_alerts_on') ?? true;
    reviewVoiceBeforeSave = prefs.getBool('review_voice_before_save') ?? true;
    final customJson = prefs.getString('custom_budget_v1');
    if (customJson != null) {
      try {
        customBudget = CustomBudget.fromJson(
            jsonDecode(customJson) as Map<String, dynamic>);
      } catch (_) {
        customBudget = null;
      }
    }
    final notifiedJson = prefs.getString('budget_notified_v1');
    if (notifiedJson != null) {
      budgetNotified = (jsonDecode(notifiedJson) as Map<String, dynamic>).map(
          (k, v) =>
              MapEntry(k, (v as List).map((e) => (e as num).toInt()).toSet()));
    }
    loaded = true;
    // Post any recurring items that fell due, then refresh widget + alerts.
    final posted = applyRecurringNow();
    notifyListeners();
    if (posted) {
      await save();
    } else {
      syncWidget();
      checkBudgetAlerts();
    }
  }

  /// Posts due recurring transactions (deduplicated by deterministic id).
  /// Returns true when something was added.
  bool applyRecurringNow() {
    final due = materializeRecurring(recurring, DateTime.now());
    final existing = txs.map((t) => t.id).toSet();
    final fresh = due.where((t) => !existing.contains(t.id)).toList();
    if (fresh.isEmpty) return false;
    txs.addAll(fresh);
    return true;
  }

  double get todayExpense {
    final now = DateTime.now();
    return sumWhere((t) =>
        t.date.year == now.year &&
        t.date.month == now.month &&
        t.date.day == now.day);
  }

  double get monthExpense {
    final now = DateTime.now();
    return sumWhere(
        (t) => t.date.year == now.year && t.date.month == now.month);
  }

  Future<void> syncWidget() async {
    try {
      final now = DateTime.now();
      final budget = currentBudget;
      final left = budget == null ? null : budget - monthExpense;
      // أكبر تصنيف مصروف في الشهر الحالي ضمن القائمة المختارة.
      final byCat = <String, double>{};
      for (final t in txs) {
        if (t.isIncome) continue;
        if (currentListId != kAllListsId && t.listId != currentListId) continue;
        if (t.date.year != now.year || t.date.month != now.month) continue;
        byCat[t.categoryId] = (byCat[t.categoryId] ?? 0) + t.amount;
      }
      String topText = 'لسه مفيش مصروف الشهر ده';
      if (byCat.isNotEmpty) {
        final top = byCat.entries.reduce((a, b) => a.value >= b.value ? a : b);
        final c = categoryById(top.key);
        topText = 'الأكبر: ${c.emoji} ${c.name} ${fmtMoney(top.value)} جنيه';
      }
      // كل ويدجت صغيرة ليها بياناتها لوحدها (زي عاداتي).
      await HomeWidget.saveWidgetData<String>(
          'w_today_amount', '${fmtMoney(todayExpense)} جنيه');
      await HomeWidget.saveWidgetData<String>('w_list_name', currentListName);
      await HomeWidget.saveWidgetData<String>(
          'w_budget_left',
          budget == null || budget <= 0
              ? 'مش محددة'
              : left! >= 0
                  ? '${fmtMoney(left)} جنيه'
                  : 'عديتها بـ${fmtMoney(-left)}');
      await HomeWidget.saveWidgetData<String>(
          'w_budget_label',
          budget == null || budget <= 0
              ? 'حدد ميزانية من الإعدادات'
              : 'من ${fmtMoney(budget)} · $currentListName');
      await HomeWidget.saveWidgetData<int>(
          'w_budget_pct',
          budget == null || budget <= 0
              ? 0
              : (monthExpense / budget * 100).round().clamp(0, 100));
      await HomeWidget.saveWidgetData<String>(
          'w_month_amount', '${fmtMoney(monthExpense)} جنيه');
      await HomeWidget.saveWidgetData<String>('w_top_category', topText);
      await HomeWidget.saveWidgetData<String>('expense_date',
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}');
      for (final name in [
        'ExpenseWidgetProvider',
        'BudgetLeftWidgetProvider',
        'MonthTopWidgetProvider',
        'VoiceQuickWidgetProvider',
      ]) {
        await HomeWidget.updateWidget(
            androidName: name,
            qualifiedAndroidName: 'com.ahmed.expense_tracker.$name');
      }
    } catch (_) {
      // No widget host (tests / unsupported): the app itself is unaffected.
    }
  }

  /// Fires at most one notification per threshold per month per list.
  Future<void> checkBudgetAlerts() async {
    if (!budgetAlertsOn || _checkingAlerts) return;
    _checkingAlerts = true;
    try {
      final now = DateTime.now();
      var changed = false;
      for (final list in lists) {
        final budget = list.budget;
        if (budget == null || budget <= 0) continue;
        final expense = sumWhere(
            (t) =>
                t.listId == list.id &&
                t.date.year == now.year &&
                t.date.month == now.month,
            filtered: false);
        final key = '${monthKey(now)}:${list.id}';
        final already = budgetNotified[key] ?? <int>{};
        final crossed = budgetThresholdsCrossed(
            monthExpense: expense, budget: budget, alreadyNotified: already);
        for (final threshold in crossed) {
          final sent = await BudgetNotifications.show(
            id: threshold + list.id.hashCode.abs() % 1000,
            title: threshold >= 100
                ? '⚠️ عديت ميزانية ${list.name}'
                : 'قربت تخلص ميزانية ${list.name}',
            body: threshold >= 100
                ? 'صرفت ${fmtMoney(expense)} من ${fmtMoney(budget)} جنيه في ${list.name} الشهر ده.'
                : 'صرفت ${fmtMoney(expense)} من ${fmtMoney(budget)} جنيه في ${list.name}، فاضل ${fmtMoney(budget - expense)} جنيه.',
          );
          already.add(threshold);
          changed = true;
          if (!sent) break;
        }
        if (crossed.isNotEmpty) budgetNotified[key] = already;
      }
      if (!changed) return;
      final keys = budgetNotified.keys.toList()..sort();
      while (keys.length > 12) {
        budgetNotified.remove(keys.removeAt(0));
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('budget_notified_v1',
          jsonEncode(budgetNotified.map((k, v) => MapEntry(k, v.toList()))));
    } catch (_) {
      // Notifications are best-effort; never break saving.
    } finally {
      _checkingAlerts = false;
    }
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('categories_v1',
        jsonEncode(categories.map((c) => c.toJson()).toList()));
    await prefs.setString(
        'txs_v1', jsonEncode(txs.map((t) => t.toJson()).toList()));
    if (monthlyBudget == null) {
      await prefs.remove('monthly_budget');
    } else {
      await prefs.setDouble('monthly_budget', monthlyBudget!);
    }
    await prefs.setString(
        'lists_v1', jsonEncode(lists.map((l) => l.toJson()).toList()));
    await prefs.setString('current_list', currentListId);
    await prefs.setString(
        'recurring_v1', jsonEncode(recurring.map((r) => r.toJson()).toList()));
    await prefs.setBool('budget_alerts_on', budgetAlertsOn);
    await prefs.setBool('review_voice_before_save', reviewVoiceBeforeSave);
    if (customBudget == null) {
      await prefs.remove('custom_budget_v1');
    } else {
      await prefs.setString(
          'custom_budget_v1', jsonEncode(customBudget!.toJson()));
    }
    notifyListeners();
    syncWidget();
    checkBudgetAlerts();
  }

  void addTx(Tx tx) {
    txs.add(tx);
    save();
  }

  void addTxs(List<Tx> items) {
    txs.addAll(items);
    save();
  }

  void updateTx(Tx tx) {
    final i = txs.indexWhere((t) => t.id == tx.id);
    if (i >= 0) txs[i] = tx;
    save();
  }

  void deleteTx(String id) {
    txs.removeWhere((t) => t.id == id);
    save();
  }

  void deleteTxs(Set<String> ids) {
    txs.removeWhere((t) => ids.contains(t.id));
    save();
  }

  void addRecurring(RecurringTx r) {
    recurring.add(r);
    applyRecurringNow();
    save();
  }

  void updateRecurring(RecurringTx r) {
    final i = recurring.indexWhere((e) => e.id == r.id);
    if (i >= 0) recurring[i] = r;
    applyRecurringNow();
    save();
  }

  void deleteRecurring(String id) {
    recurring.removeWhere((r) => r.id == id);
    save();
  }

  double sumWhere(bool Function(Tx) test,
          {bool income = false, bool filtered = true}) =>
      txs
          .where((t) =>
              t.isIncome == income &&
              test(t) &&
              (!filtered || inCurrentList(t)))
          .fold(0.0, (s, t) => s + t.amount);
}

String fmtMoney(double v) {
  final s =
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
  final parts = s.split('.');
  final buf = StringBuffer();
  final digits = parts[0];
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
    buf.write(digits[i]);
  }
  return parts.length > 1 ? '$buf.${parts[1]}' : buf.toString();
}

const _monthNames = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر'
];
String dayLabel(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  if (day == today) return 'النهاردة';
  if (day == today.subtract(const Duration(days: 1))) return 'إمبارح';
  return '${d.day} ${_monthNames[d.month - 1]} ${d.year}';
}

// ---------- Flexible stats periods (pure, unit-tested) ----------
/// فترات الإحصاءات: يوم / أسبوع / شهر، وكل فترة ليها إحصاءاتها لوحدها
/// وتقدر ترجع لأي فترة قديمة بعد شهور أو سنة.
enum StatsPeriod { day, week, month }

/// الأسبوع يبدأ السبت (زي مصر: إجازة الجمعة والسبت).
DateTime startOfWeek(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  // Saturday=6 -> 0, Sunday=7 -> 1, Monday=1 -> 2 ... Friday=5 -> 6.
  return day.subtract(Duration(days: (day.weekday + 1) % 7));
}

/// بداية الفترة اللي فيها [anchor] ونهايتها (النهاية غير شاملة).
({DateTime start, DateTime end}) periodRange(StatsPeriod p, DateTime anchor) {
  switch (p) {
    case StatsPeriod.day:
      final s = DateTime(anchor.year, anchor.month, anchor.day);
      return (start: s, end: s.add(const Duration(days: 1)));
    case StatsPeriod.week:
      final s = startOfWeek(anchor);
      return (start: s, end: s.add(const Duration(days: 7)));
    case StatsPeriod.month:
      final s = DateTime(anchor.year, anchor.month);
      return (start: s, end: DateTime(anchor.year, anchor.month + 1));
  }
}

/// التنقل بين الفترات: [steps] موجب لقدام وسالب لورا.
DateTime shiftPeriod(StatsPeriod p, DateTime anchor, int steps) {
  switch (p) {
    case StatsPeriod.day:
      return DateTime(anchor.year, anchor.month, anchor.day + steps);
    case StatsPeriod.week:
      return DateTime(anchor.year, anchor.month, anchor.day + 7 * steps);
    case StatsPeriod.month:
      return DateTime(anchor.year, anchor.month + steps, 1);
  }
}

bool inRange(DateTime d, DateTime start, DateTime end) =>
    !d.isBefore(start) && d.isBefore(end);

class PeriodStats {
  PeriodStats(
      {required this.expense,
      required this.income,
      required this.count,
      required this.byCategory,
      required this.bars,
      required this.biggest});
  final double expense;
  final double income;
  final int count;
  final Map<String, double> byCategory; // expense only
  final List<double> bars; // day: per hour, week: per day, month: per day
  final Tx? biggest; // biggest expense in the period
  double get balance => income - expense;
}

/// Pure: إحصاءات فترة واحدة من معاملات (مفلترة أصلًا على القائمة المختارة).
PeriodStats periodStats(List<Tx> txs, StatsPeriod p, DateTime anchor) {
  final range = periodRange(p, anchor);
  final barCount = switch (p) {
    StatsPeriod.day => 24,
    StatsPeriod.week => 7,
    StatsPeriod.month => daysInMonth(anchor.year, anchor.month),
  };
  final bars = List<double>.filled(barCount, 0);
  final byCat = <String, double>{};
  var expense = 0.0, income = 0.0;
  var count = 0;
  Tx? biggest;
  for (final t in txs) {
    if (!inRange(t.date, range.start, range.end)) continue;
    count++;
    if (t.isIncome) {
      income += t.amount;
      continue;
    }
    expense += t.amount;
    byCat[t.categoryId] = (byCat[t.categoryId] ?? 0) + t.amount;
    final idx = switch (p) {
      StatsPeriod.day => t.date.hour,
      StatsPeriod.week => t.date.difference(range.start).inDays,
      StatsPeriod.month => t.date.day - 1,
    };
    if (idx >= 0 && idx < barCount) bars[idx] += t.amount;
    if (biggest == null || t.amount > biggest.amount) biggest = t;
  }
  return PeriodStats(
      expense: expense,
      income: income,
      count: count,
      byCategory: byCat,
      bars: bars,
      biggest: biggest);
}

/// ميزانية بعدد أيام يختاره أحمد من أي شهر: مبلغ لمدة تبدأ في يوم
/// وتستمر عدد أيام يحدده (مثال: 2000 جنيه لـ10 أيام من يناير).
class CustomBudget {
  CustomBudget(
      {required this.amount,
      required this.start,
      required this.days,
      this.listId = kAllListsId});
  double amount;
  DateTime start; // أول يوم في المدة
  int days; // عدد أيام المدة
  String listId; // القائمة اللي اتعملت عليها (أو الكل)
  DateTime get endDay =>
      DateTime(start.year, start.month, start.day + days - 1);
  DateTime get endExclusive =>
      DateTime(start.year, start.month, start.day + days);
  Map<String, dynamic> toJson() => {
        'amount': amount,
        'start': DateTime(start.year, start.month, start.day).toIso8601String(),
        'days': days,
        'list': listId,
      };
  factory CustomBudget.fromJson(Map<String, dynamic> j) => CustomBudget(
        amount: (j['amount'] as num).toDouble(),
        start: DateTime.parse(j['start'] as String),
        days: (j['days'] as num?)?.toInt() ?? 30,
        listId: j['list'] as String? ?? kAllListsId,
      );
}

class CustomBudgetResult {
  CustomBudgetResult(
      {required this.spent,
      required this.remaining,
      required this.elapsedDays,
      required this.remainingDays,
      required this.safeDaily,
      required this.dailyAverage});
  final double spent; // المصروف الفعلي في المدة لحد النهاردة
  final double remaining; // الفاضل (سالب لو عدى)
  final int elapsedDays; // أيام عدت من المدة شاملة النهاردة
  final int remainingDays; // أيام فاضلة شاملة النهاردة
  final double safeDaily; // المعدل اليومي الآمن لباقي المدة
  final double dailyAverage; // متوسط المصروف اليومي لحد دلوقتي
}

/// Pure: حساب الميزانية المخصصة من معاملات قائمتها.
CustomBudgetResult customBudgetResult(
    CustomBudget b, List<Tx> txs, DateTime now) {
  final start = DateTime(b.start.year, b.start.month, b.start.day);
  final today = DateTime(now.year, now.month, now.day);
  var spent = 0.0;
  for (final t in txs) {
    if (t.isIncome) continue;
    if (b.listId != kAllListsId && t.listId != b.listId) continue;
    if (inRange(t.date, start, b.endExclusive)) spent += t.amount;
  }
  final totalDays = b.days < 1 ? 1 : b.days;
  final sinceStart = today.difference(start).inDays;
  final elapsed = sinceStart < 0
      ? 0
      : (sinceStart + 1 > totalDays ? totalDays : sinceStart + 1);
  final remainingDays = elapsed == 0
      ? totalDays
      : sinceStart >= totalDays
          ? 0
          : (totalDays - elapsed + 1).clamp(0, totalDays);
  final remaining = b.amount - spent;
  final safeDaily = remainingDays > 0
      ? remaining / remainingDays
      : (elapsed > 0 ? remaining / elapsed : remaining / totalDays);
  return CustomBudgetResult(
    spent: spent,
    remaining: remaining,
    elapsedDays: elapsed,
    remainingDays: remainingDays,
    safeDaily: safeDaily,
    dailyAverage: elapsed > 0 ? spent / elapsed : 0,
  );
}

// ---------- Budget insights (pure, local, unit-tested) ----------
class BudgetInsights {
  BudgetInsights(
      {required this.tips,
      required this.dailyAverage,
      required this.projectedMonthEnd,
      required this.safeDailyLimit,
      required this.hasEnoughData});
  final List<String> tips;
  final double dailyAverage;
  final double projectedMonthEnd;
  final double? safeDailyLimit; // null when no budget set
  final bool hasEnoughData;
}

/// Expense per day of [now]'s month (index 0 = day 1).
List<double> dailyExpenses(List<Tx> txs, DateTime now) {
  final days = List<double>.filled(daysInMonth(now.year, now.month), 0);
  for (final t in txs) {
    if (!t.isIncome && t.date.year == now.year && t.date.month == now.month) {
      days[t.date.day - 1] += t.amount;
    }
  }
  return days;
}

BudgetInsights budgetInsights(
    {required List<Tx> txs,
    required List<Category> categories,
    required double? budget,
    required DateTime now}) {
  String catName(String id) {
    for (final c in categories) {
      if (c.id == id) return '${c.emoji} ${c.name}';
    }
    return '📦 أخرى';
  }

  final monthTxs = txs
      .where((t) =>
          !t.isIncome && t.date.year == now.year && t.date.month == now.month)
      .toList();
  final monthExpense = monthTxs.fold(0.0, (s, t) => s + t.amount);
  final totalDays = daysInMonth(now.year, now.month);
  final dailyAverage = monthExpense / now.day;
  final projected = dailyAverage * totalDays;
  final remainingDays = totalDays - now.day + 1;
  final safeDaily = (budget != null && budget > 0)
      ? (budget - monthExpense) / remainingDays
      : null;

  if (monthTxs.length < 3 || monthExpense <= 0) {
    return BudgetInsights(
      tips: const [
        'بيانات الشهر ده لسه قليلة، سجّل مصروفاتك كام يوم وهنطلعلك اقتراحات على أرقام حقيقية 📝'
      ],
      dailyAverage: dailyAverage,
      projectedMonthEnd: projected,
      safeDailyLimit: safeDaily,
      hasEnoughData: false,
    );
  }

  final tips = <String>[];
  final byCat = <String, double>{};
  for (final t in monthTxs) {
    byCat[t.categoryId] = (byCat[t.categoryId] ?? 0) + t.amount;
  }
  final sorted = byCat.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final top = sorted.first;
  final topPct = (top.value / monthExpense * 100).round();
  tips.add(
      'أكبر مصروفك في ${catName(top.key)}: ${fmtMoney(top.value)} جنيه ($topPct٪ من الشهر)${topPct >= 40 ? '، لو قللت منه شوية هتفرق معاك 💡' : ''}');
  tips.add(
      'متوسط مصروفك اليومي ${fmtMoney(dailyAverage.roundToDouble())} جنيه، وبالمعدل ده هتخلص الشهر على حوالي ${fmtMoney(projected.roundToDouble())} جنيه.');
  if (budget != null && budget > 0) {
    if (monthExpense >= budget) {
      tips.add(
          'عديت الميزانية بـ${fmtMoney(monthExpense - budget)} جنيه، حاول تهدي المصروف لحد آخر الشهر ⚠️');
    } else if (projected > budget) {
      tips.add(
          'خلي بالك: بالمعدل الحالي هتعدي ميزانيتك (${fmtMoney(budget)} جنيه) قبل آخر الشهر ⚠️');
      tips.add(
          'الحد الآمن لباقي الشهر: حوالي ${fmtMoney(safeDaily!.roundToDouble())} جنيه في اليوم.');
    } else {
      tips.add(
          'إنت ماشي كويس جوه الميزانية ✅ تقدر تصرف حوالي ${fmtMoney(safeDaily!.roundToDouble())} جنيه في اليوم لباقي الشهر وانت مطمن.');
    }
  } else {
    tips.add(
        'لو حددت ميزانية شهرية من الإعدادات، هنحسبلك حد يومي آمن وننبهك قبل ما تعديها 🎯');
  }
  // Category that grew vs last month (needs real previous data).
  final prev = DateTime(now.year, now.month - 1);
  final prevByCat = <String, double>{};
  for (final t in txs) {
    if (!t.isIncome && t.date.year == prev.year && t.date.month == prev.month) {
      prevByCat[t.categoryId] = (prevByCat[t.categoryId] ?? 0) + t.amount;
    }
  }
  if (prevByCat.isNotEmpty) {
    String? grewId;
    var grewBy = 0.0;
    byCat.forEach((id, value) {
      final before = prevByCat[id] ?? 0;
      if (before > 0 && value >= before * 1.3 && value - before >= 100) {
        if (value - before > grewBy) {
          grewBy = value - before;
          grewId = id;
        }
      }
    });
    if (grewId != null) {
      tips.add(
          'مصروف ${catName(grewId!)} زاد عن الشهر اللي فات بـ${fmtMoney(grewBy)} جنيه، راجعه لو مش مقصود 👀');
    }
  }
  return BudgetInsights(
    tips: tips,
    dailyAverage: dailyAverage,
    projectedMonthEnd: projected,
    safeDailyLimit: safeDaily,
    hasEnoughData: true,
  );
}

// ---------- Budget notifications ----------
class BudgetNotifications {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static Future<bool> _init() async {
    if (_ready) return true;
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
      );
      _ready = true;
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Asks for the notification permission (called only from an explicit
  /// user action in settings, after an Arabic explanation).
  static Future<bool> requestPermission() async {
    if (!await _init()) return false;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? false;
  }

  static Future<bool> enabled() async {
    if (!await _init()) return false;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return await android?.areNotificationsEnabled() ?? false;
  }

  /// Shows a notification only if permission is already granted; never
  /// prompts from here. Returns false when denied/unavailable.
  static Future<bool> show(
      {required int id, required String title, required String body}) async {
    if (!await enabled()) return false;
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'budget_alerts',
            'تنبيهات الميزانية',
            channelDescription:
                'تنبيه عند 80٪ وتجاوز 100٪ من الميزانية الشهرية',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}

// ---------- App ----------
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ExpenseApp());
}

class ExpenseApp extends StatefulWidget {
  const ExpenseApp({super.key, this.store});
  final ExpenseStore? store;
  @override
  State<ExpenseApp> createState() => _ExpenseAppState();
}

class _ExpenseAppState extends State<ExpenseApp> {
  late final ExpenseStore store = widget.store ?? ExpenseStore();

  @override
  void initState() {
    super.initState();
    if (widget.store == null) store.load();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) => MaterialApp(
        title: 'مصروفاتي',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          scaffoldBackgroundColor: kBg,
          colorScheme: ColorScheme.fromSeed(
              seedColor: kAccent,
              brightness: Brightness.dark,
              primary: kAccent),
          cardColor: kCard,
          dividerColor: const Color(0xFF262C34),
        ),
        builder: (context, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        home: HomeShell(store: store),
      ),
    );
  }
}

// ---------- Voice transcript accumulation ----------

/// يجمع النص عبر جلسات تعرف متتالية بدل استبداله: كل جلسة تنتهي
/// تلقائيًا (صمت/حد الخدمة) تُحفظ كجزء، والجلسة التالية تضيف فوقها.
class VoiceTranscriptAccumulator {
  final List<String> _committed = [];
  String _current = '';

  String get text {
    final parts = [
      ..._committed,
      if (_current.trim().isNotEmpty) _current.trim()
    ];
    var out = '';
    for (final part in parts) {
      out = mergeVoiceSegments(out, part);
    }
    return out;
  }

  bool get isEmpty => text.isEmpty;

  /// نتيجة جزئية/نهائية من الجلسة الحالية (تستبدل جزئي نفس الجلسة فقط).
  void updateCurrent(String words) => _current = words.trim();

  /// تثبيت نص الجلسة الحالية قبل بدء جلسة جديدة، من غير تكرار نفس الجزء.
  void commitCurrent() {
    final seg = _current.trim();
    _current = '';
    if (seg.isEmpty) return;
    if (_committed.isNotEmpty && _committed.last == seg) return;
    _committed.add(seg);
  }

  void clear() {
    _committed.clear();
    _current = '';
  }
}

/// دمج جزأين من جلسات متتالية من غير تكرار الكلمات المتداخلة في آخر
/// الجزء الأول وأول التاني (الخدمة ساعات تعيد آخر كلمات بعد إعادة التشغيل).
String mergeVoiceSegments(String a, String b) {
  final aw = a.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final bw = b.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (aw.isEmpty) return bw.join(' ');
  if (bw.isEmpty) return aw.join(' ');
  final maxOverlap = aw.length < bw.length ? aw.length : bw.length;
  for (var n = maxOverlap; n > 0; n--) {
    var same = true;
    for (var i = 0; i < n; i++) {
      if (aw[aw.length - n + i] != bw[i]) {
        same = false;
        break;
      }
    }
    if (same) return [...aw, ...bw.skip(n)].join(' ');
  }
  return [...aw, ...bw].join(' ');
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.store});
  final ExpenseStore store;
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  final _speech = SpeechToText();
  void Function(String errorMsg)? _voiceErrorHandler;
  void Function(String status)? _voiceStatusHandler;
  bool _voiceOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _consumeWidgetAction());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _consumeWidgetAction();
  }

  /// زر «تسجيل سريع» في الويدجت يفتح التسجيل الصوتي مباشرة.
  Future<void> _consumeWidgetAction() async {
    try {
      const channel = MethodChannel('com.ahmed.expense_tracker/widget');
      final action = await channel.invokeMethod<String>('consumeAction');
      if (action == 'voice' && mounted && !_voiceOpen) _voiceAdd();
    } catch (_) {}
  }

  Future<void> _voiceAdd() async {
    if (_voiceOpen) return;
    _voiceOpen = true;
    try {
      await _voiceAddInner();
    } finally {
      _voiceOpen = false;
    }
  }

  Future<void> _voiceAddInner() async {
    final store = widget.store;
    bool available;
    try {
      available = await _speech.initialize(
        onError: (e) => _voiceErrorHandler?.call(e.errorMsg),
        onStatus: (st) => _voiceStatusHandler?.call(st),
      );
    } catch (_) {
      available = false;
    }
    if (!mounted) return;
    if (!available) {
      _showMsg(
          'التعرف الصوتي مش متاح على الجهاز ده، أو إذن الميكروفون مرفوض. فعّل إذن الميكروفون لمصروفاتي من إعدادات الموبايل وجرّب تاني، أو ضيف المصروف بالكتابة.');
      return;
    }
    String? localeId;
    try {
      final locales = await _speech.locales();
      for (final l in locales) {
        if (l.localeId.toLowerCase().startsWith('ar_eg') ||
            l.localeId.toLowerCase() == 'ar-eg') {
          localeId = l.localeId;
          break;
        }
      }
      if (localeId == null) {
        for (final l in locales) {
          if (l.localeId.toLowerCase().startsWith('ar')) {
            localeId = l.localeId;
            break;
          }
        }
      }
    } catch (_) {}
    if (!mounted) return;

    final done = showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => VoiceListenDialog(
        speech: _speech,
        localeId: localeId,
        registerErrorHandler: (h) => _voiceErrorHandler = h,
        registerStatusHandler: (h) => _voiceStatusHandler = h,
      ),
    );
    final text = await done;
    if (!mounted || text == null || text.trim().isEmpty) return;
    final parsedList = parseVoiceMulti(text, store.categories);
    if (!store.reviewVoiceBeforeSave) {
      final direct = buildVoiceTxs(parsedList,
          listId: store.defaultNewListId, now: DateTime.now());
      if (direct != null) {
        store.addTxs(direct);
        if (mounted) {
          final ids = direct.map((t) => t.id).toSet();
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(voiceSavedSummary(direct, store.categories)),
            duration: const Duration(seconds: 6),
            action: SnackBarAction(
              label: 'تراجع',
              onPressed: () => store.deleteTxs(ids),
            ),
          ));
        }
        return;
      }
      // مبلغ ناقص/مش واضح: ما نحفظش غلط، نفتح المراجعة كاستثناء.
      if (mounted) {
        _showMsg('مسمعتش مبلغ واضح، راجع المعاملة واحفظها بنفسك');
      }
    }
    if (parsedList.length > 1) {
      final saved = await showModalBottomSheet<List<Tx>>(
        context: context,
        isScrollControlled: true,
        backgroundColor: kCard,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (_) =>
            VoiceMultiForm(store: store, heardText: text, items: parsedList),
      );
      if (saved != null && saved.isNotEmpty) {
        store.addTxs(saved);
        if (mounted) _showMsg('اتسجل ${saved.length} معاملات ✅');
      }
      return;
    }
    final parsed = parsedList.first;
    await _openTxForm(
      initial: Tx(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        amount: parsed.amount ?? 0,
        isIncome: parsed.isIncome,
        categoryId:
            parsed.categoryId ?? (parsed.isIncome ? 'income_other' : 'other'),
        date: DateTime.now(),
        note: parsed.note,
        listId: store.defaultNewListId,
      ),
      heardText: text,
      isNew: true,
    );
  }

  void _showMsg(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _openTxForm(
      {Tx? initial, String? heardText, bool isNew = true}) async {
    final saved = await showModalBottomSheet<Tx>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kCard,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => TxForm(
          store: widget.store,
          initial: initial,
          heardText: heardText,
          isNew: isNew),
    );
    if (saved != null) {
      if (isNew) {
        widget.store.addTx(saved);
      } else {
        widget.store.updateTx(saved);
      }
      if (mounted) _showMsg('اتسجل ✅');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomeScreen(
          store: widget.store,
          onEdit: (tx) => _openTxForm(initial: tx, isNew: false)),
      StatsScreen(store: widget.store),
      SettingsScreen(store: widget.store),
    ];
    return Scaffold(
      body: pages[_tab],
      // RTL: start = اليمين، زي ما أحمد علّم بالسهم.
      floatingActionButtonLocation: FloatingActionButtonLocation.startFloat,
      floatingActionButton: _tab == 0
          ? Row(mainAxisSize: MainAxisSize.min, children: [
              FloatingActionButton.extended(
                heroTag: 'mic',
                backgroundColor: kAccent,
                foregroundColor: Colors.black,
                onPressed: _voiceAdd,
                icon: const Icon(Icons.mic),
                label: const Text('سجّل بصوتك'),
              ),
              const SizedBox(width: 10),
              FloatingActionButton(
                heroTag: 'add',
                backgroundColor: kCard,
                foregroundColor: kAccent,
                onPressed: () => _openTxForm(),
                child: const Icon(Icons.add),
              ),
            ])
          : null,
      bottomNavigationBar: NavigationBar(
        backgroundColor: kCard,
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home), label: 'الرئيسية'),
          NavigationDestination(
              icon: Icon(Icons.pie_chart), label: 'الإحصاءات'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'الإعدادات'),
        ],
      ),
    );
  }
}

// ---------- Home ----------
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.store, required this.onEdit});
  final ExpenseStore store;
  final void Function(Tx) onEdit;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _query = '';
  final Set<String> _selected = {};
  bool get _selecting => _selected.isNotEmpty;

  void _toggleSelect(Tx tx) {
    setState(() {
      if (!_selected.remove(tx.id)) _selected.add(tx.id);
    });
  }

  Future<void> _confirmDeleteSelected() async {
    final count = _selected.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: kCard,
        title: Text('حذف $count ${count == 1 ? 'معاملة' : 'معاملات'}؟'),
        content: const Text('هيتم حذف اللي حددته نهائيًا، ومفيش تراجع.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kRed),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('حذف الكل'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    widget.store.deleteTxs({..._selected});
    setState(_selected.clear);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:
            Text('اتحذف $count ${count == 1 ? 'معاملة' : 'معاملات'} 🗑️')));
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final now = DateTime.now();
    bool inMonth(Tx t) => t.date.year == now.year && t.date.month == now.month;
    final income = store.sumWhere(inMonth, income: true);
    final expense = store.sumWhere(inMonth);
    final budget = store.currentBudget;

    var list = [...store.filteredTxs]..sort((a, b) => b.date.compareTo(a.date));
    if (_query.trim().isNotEmpty) {
      final q = normalizeArabic(_query);
      list = list.where((t) {
        final cat = store.categoryById(t.categoryId);
        return normalizeArabic('${cat.name} ${t.note} ${t.amount}').contains(q);
      }).toList();
    }
    final groups = <String, List<Tx>>{};
    for (final t in list) {
      groups.putIfAbsent(dayLabel(t.date), () => []).add(t);
    }

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
        children: [
          Row(children: [
            const Expanded(
              child: Text('مصروفاتي 💰',
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
            ),
            if (!_selecting && list.isNotEmpty)
              IconButton(
                tooltip: 'تحديد للحذف',
                onPressed: () => setState(() => _selected.add(list.first.id)),
                icon: const Icon(Icons.check_circle_outline, color: kSub),
              ),
          ]),
          Text('شهر ${_monthNames[now.month - 1]} ${now.year}',
              style: const TextStyle(color: kSub)),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              ChoiceChip(
                label: const Text('🌐 الكل'),
                selected: store.currentListId == kAllListsId,
                selectedColor: kAccent.withValues(alpha: 0.35),
                onSelected: (_) => setState(() {
                  _selected.clear();
                  store.setCurrentList(kAllListsId);
                }),
              ),
              for (final l in store.lists) ...[
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text('${l.emoji} ${l.name}'),
                  selected: store.currentListId == l.id,
                  selectedColor: kAccent.withValues(alpha: 0.35),
                  onSelected: (_) => setState(() {
                    _selected.clear();
                    store.setCurrentList(l.id);
                  }),
                ),
              ],
              const SizedBox(width: 8),
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: const Text('قائمة جديدة'),
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => ListsScreen(store: store))),
              ),
            ]),
          ),
          if (_selecting) ...[
            const SizedBox(height: 12),
            Card(
              color: kCard,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: const BorderSide(color: kAccent)),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(children: [
                  Text('تم تحديد ${_selected.length}',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, color: kAccent)),
                  const Spacer(),
                  TextButton(
                    onPressed: () =>
                        setState(() => _selected.addAll(list.map((t) => t.id))),
                    child: const Text('تحديد الكل'),
                  ),
                  IconButton(
                    tooltip: 'حذف المحدد',
                    onPressed: _confirmDeleteSelected,
                    icon: const Icon(Icons.delete_outline, color: kRed),
                  ),
                  IconButton(
                    tooltip: 'إلغاء التحديد',
                    onPressed: () => setState(_selected.clear),
                    icon: const Icon(Icons.close, color: kSub),
                  ),
                ]),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Card(
            color: kCard,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(children: [
                Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _summaryItem('الدخل', income, kAccent),
                      _summaryItem('المصروف', expense, kRed),
                      _summaryItem('الباقي', income - expense,
                          income - expense >= 0 ? Colors.white : kRed),
                    ]),
                if (budget != null && budget > 0) ...[
                  const SizedBox(height: 16),
                  Builder(builder: (context) {
                    final ratio = expense / budget;
                    final color = ratio >= 1
                        ? kRed
                        : ratio >= 0.8
                            ? kOrange
                            : kAccent;
                    return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              'الميزانية الشهرية: ${fmtMoney(expense)} من ${fmtMoney(budget)} جنيه (${(ratio * 100).round()}٪)',
                              style: TextStyle(color: color, fontSize: 13)),
                          const SizedBox(height: 6),
                          LinearProgressIndicator(
                            value: ratio.clamp(0, 1),
                            color: color,
                            backgroundColor: const Color(0xFF262C34),
                            minHeight: 8,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          if (ratio >= 1)
                            const Padding(
                              padding: EdgeInsets.only(top: 6),
                              child: Text('⚠️ عديت الميزانية الشهرية!',
                                  style: TextStyle(color: kRed)),
                            )
                          else if (ratio >= 0.8)
                            const Padding(
                              padding: EdgeInsets.only(top: 6),
                              child: Text('قربت تخلص الميزانية، خلي بالك',
                                  style: TextStyle(color: kOrange)),
                            ),
                        ]);
                  }),
                ],
              ]),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              hintText: 'ابحث في معاملاتك...',
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: kCard,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 8),
          if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 48),
              child: Text('لسه مفيش معاملات. دوس الميكروفون وقول أول مصروف 🎤',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: kSub, fontSize: 16)),
            ),
          for (final entry in groups.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
              child: Text(entry.key,
                  style: const TextStyle(color: kSub, fontSize: 14)),
            ),
            for (final tx in entry.value) _txTile(tx),
          ],
        ],
      ),
    );
  }

  Widget _summaryItem(String label, double value, Color color) => Column(
        children: [
          Text(label, style: const TextStyle(color: kSub, fontSize: 13)),
          const SizedBox(height: 4),
          Text('${fmtMoney(value)} ج',
              style: TextStyle(
                  color: color, fontSize: 19, fontWeight: FontWeight.bold)),
        ],
      );

  Widget _txTile(Tx tx) {
    final cat = widget.store.categoryById(tx.categoryId);
    final selected = _selected.contains(tx.id);
    return Card(
      color: selected ? kAccent.withValues(alpha: 0.14) : kCard,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: selected
              ? const BorderSide(color: kAccent, width: 1.5)
              : BorderSide.none),
      child: ListTile(
        onTap: () => _selecting ? _toggleSelect(tx) : widget.onEdit(tx),
        onLongPress: () => _toggleSelect(tx),
        leading: _selecting
            ? Checkbox(
                value: selected,
                activeColor: kAccent,
                checkColor: Colors.black,
                onChanged: (_) => _toggleSelect(tx),
              )
            : Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                    color: cat.color.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(14)),
                alignment: Alignment.center,
                child: Text(cat.emoji, style: const TextStyle(fontSize: 22)),
              ),
        title: Text(tx.note.isEmpty ? cat.name : tx.note),
        subtitle: Text(
            '${cat.name}${widget.store.currentListId == kAllListsId ? ' · ${widget.store.listById(tx.listId).emoji} ${widget.store.listById(tx.listId).name}' : ''} · ${tx.date.day}/${tx.date.month}/${tx.date.year}',
            style: const TextStyle(color: kSub, fontSize: 12)),
        trailing: Text(
          '${tx.isIncome ? '+' : '-'}${fmtMoney(tx.amount)} ج',
          style: TextStyle(
              color: tx.isIncome ? kAccent : kRed,
              fontWeight: FontWeight.bold,
              fontSize: 16),
        ),
      ),
    );
  }
}

// ---------- Add / edit / voice-confirm form ----------
// ---------- Voice listening dialog (long, accumulating) ----------

class VoiceListenDialog extends StatefulWidget {
  const VoiceListenDialog({
    super.key,
    required this.speech,
    this.localeId,
    this.registerErrorHandler,
    this.registerStatusHandler,
    this.previewText,
  });
  final SpeechToText speech;
  final String? localeId;
  final void Function(void Function(String errorMsg)? handler)?
      registerErrorHandler;
  final void Function(void Function(String status)? handler)?
      registerStatusHandler;

  /// للمعاينة فقط: يعرض نصًا متراكمًا من غير تشغيل الميكروفون.
  final String? previewText;

  @override
  State<VoiceListenDialog> createState() => _VoiceListenDialogState();
}

class _VoiceListenDialogState extends State<VoiceListenDialog> {
  final _acc = VoiceTranscriptAccumulator();
  bool _finished = false;
  bool _listening = false;
  bool _restarting = false;
  bool _restartScheduled = false;
  int _emptyRestarts = 0;
  String? _hint;
  double _level = 0;
  DateTime _lastActivity = DateTime.now();
  Timer? _watchdog;

  @override
  void initState() {
    super.initState();
    if (widget.previewText != null) {
      _acc.updateCurrent(widget.previewText!);
      _listening = true;
      _level = 0.6;
      return;
    }
    widget.registerErrorHandler?.call(_onError);
    widget.registerStatusHandler?.call(_onStatus);
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
    // مراقب تعليق: لو مفيش أي نشاط (نتيجة أو مستوى صوت) فترة طويلة
    // والجلسة لسه «شغالة» شكليًا، نعيد تشغيلها نضيف من غير فقدان النص.
    _watchdog = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_finished || !mounted) return;
      final idle = DateTime.now().difference(_lastActivity);
      if (_listening && idle > const Duration(seconds: 25)) {
        _forceRestart();
      }
    });
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    widget.registerErrorHandler?.call(null);
    widget.registerStatusHandler?.call(null);
    super.dispose();
  }

  void _touch() => _lastActivity = DateTime.now();

  void _onStatus(String status) {
    if (_finished || !mounted) return;
    // الخدمة أنهت الجلسة (صمت طويل/حد داخلي): نكمّل فوق النص بدل الوقوف.
    if (status == 'done' || status == 'notListening') {
      _acc.commitCurrent();
      if (mounted) setState(() => _listening = false);
      _scheduleRestart();
    } else if (status == 'listening') {
      _touch();
      if (mounted) setState(() => _listening = true);
    }
  }

  void _onError(String errorMsg) {
    if (_finished || !mounted) return;
    // خطأ خدمة/صمت لا يمسح النص المتراكم؛ نعيد الاستماع فوقه.
    _acc.commitCurrent();
    if (errorMsg.contains('permission') || errorMsg.contains('denied')) {
      setState(() {
        _listening = false;
        _hint =
            'إذن الميكروفون مرفوض. فعّله لمصروفاتي من إعدادات الموبايل، ونصك اللي اتسمع محفوظ هنا.';
      });
      return;
    }
    if (mounted) setState(() => _listening = false);
    _scheduleRestart();
  }

  Future<void> _forceRestart() async {
    if (_finished || _restarting) return;
    _acc.commitCurrent();
    _touch();
    try {
      await widget.speech
          .cancel()
          .timeout(const Duration(seconds: 2), onTimeout: () {});
    } catch (_) {}
    if (mounted && !_finished) setState(() => _listening = false);
    _scheduleRestart(immediate: true);
  }

  Future<void> _start() async {
    if (_finished || _restarting || widget.speech.isListening) return;
    _restarting = true;
    _touch();
    try {
      await widget.speech.listen(
        listenOptions: SpeechListenOptions(
          localeId: widget.localeId,
          partialResults: true,
          // وضع الإملاء: مصمم للكلام الطويل البطيء، بيستحمل وقفات
          // أطول من وضع الأوامر القصيرة اللي كان بيقفل بسرعة.
          listenMode: ListenMode.dictation,
          listenFor: const Duration(minutes: 5),
          // صمت 30 ثانية قبل ما الجلسة تعتبر خلصت، ولو خلصت
          // بنعيدها ونضيف فوق القديم من غير ما يضيع.
          pauseFor: const Duration(seconds: 30),
          cancelOnError: false,
        ),
        onResult: (r) {
          if (_finished || !mounted) return;
          _touch();
          _acc.updateCurrent(r.recognizedWords);
          if (r.recognizedWords.trim().isNotEmpty) _emptyRestarts = 0;
          if (r.finalResult) {
            _acc.commitCurrent();
            _scheduleRestart();
          }
          setState(() => _listening = true);
        },
        onSoundLevelChange: (level) {
          if (_finished || !mounted) return;
          _touch();
          // مستوى الصوت من الخدمة تقريبًا -2..10؛ نحوّله 0..1 للمؤشر.
          final v = ((level + 2) / 12).clamp(0.0, 1.0);
          if ((v - _level).abs() > 0.08) setState(() => _level = v);
        },
      );
      if (mounted && !_finished) setState(() => _listening = true);
    } catch (_) {
      _scheduleRestart();
    } finally {
      _restarting = false;
    }
  }

  void _scheduleRestart({bool immediate = false}) {
    if (_finished || _restartScheduled) return;
    _emptyRestarts++;
    if (_emptyRestarts > 12 && _acc.isEmpty) {
      if (mounted) {
        setState(() {
          _listening = false;
          _hint = 'مش سامع صوت. قرّب من الموبايل ودوس «كمّل تسجيل».';
        });
      }
      return;
    }
    _restartScheduled = true;
    Future.delayed(Duration(milliseconds: immediate ? 150 : 400), () {
      _restartScheduled = false;
      if (!_finished && mounted && !widget.speech.isListening) _start();
    });
  }

  void _finish({required bool keep}) {
    if (_finished) return;
    _finished = true;
    _watchdog?.cancel();
    _acc.commitCurrent();
    final result = keep ? _acc.text : null;
    // نقفل الحوار فورًا؛ إيقاف الخدمة في الخلفية بمهلة، عشان زر
    // «خلصت» ما يعلّقش أبدًا لو الخدمة اتأخرت في الرد.
    unawaited(() async {
      try {
        await widget.speech
            .stop()
            .timeout(const Duration(seconds: 2), onTimeout: () {});
      } catch (_) {}
    }());
    if (mounted) Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final text = _acc.text;
    return AlertDialog(
      backgroundColor: kCard,
      // أزرار الحوار على اليمين زي ما أحمد علّم بالسهم.
      actionsAlignment: MainAxisAlignment.start,
      actionsOverflowAlignment: OverflowBarAlignment.start,
      title: const Text('🎤 قول مصاريفك براحتك'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 180),
          child: SingleChildScrollView(
            reverse: true,
            child: Text(
              text.isEmpty
                  ? 'بسمعك... قول زي: «صرفت خمسين جنيه أكل وعشرين مواصلات» وخد وقتك، اتكلم براحة والتسجيل مش هيقفل لوحده.'
                  : text,
              style: TextStyle(
                  fontSize: 17, color: text.isEmpty ? kSub : Colors.white),
              textAlign: TextAlign.center,
            ),
          ),
        ),
        const SizedBox(height: 14),
        // مؤشر حالة دائم: نقطة خضرا نابضة بمستوى الصوت لو سامع،
        // وبرتقالية لو بيجهز الميكروفون من جديد.
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(
            width: 12 + _level * 10,
            height: 12 + _level * 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _listening ? kAccent : kOrange,
            ),
          ),
          const SizedBox(width: 10),
          Text(
              _listening
                  ? 'بسمعك... دوس «خلصت» لما تخلص'
                  : 'بجهّز الميكروفون... نصك محفوظ',
              style: const TextStyle(color: kSub)),
        ]),
        if (_hint != null) ...[
          const SizedBox(height: 8),
          Text(_hint!,
              style: const TextStyle(color: kOrange),
              textAlign: TextAlign.center),
        ],
      ]),
      actions: [
        TextButton(
          onPressed: text.isEmpty
              ? null
              : () => setState(() {
                    _acc.clear();
                    _hint = null;
                  }),
          child: const Text('مسح وابدأ من جديد'),
        ),
        TextButton(
          onPressed: () => _finish(keep: false),
          child: const Text('إلغاء'),
        ),
        if (!_listening)
          FilledButton.tonal(
            onPressed: () {
              _emptyRestarts = 0;
              setState(() => _hint = null);
              _forceRestart();
            },
            child: const Text('كمّل تسجيل'),
          ),
        FilledButton(
          onPressed: text.isEmpty ? null : () => _finish(keep: true),
          child: const Text('خلصت ✓'),
        ),
      ],
    );
  }
}

class TxForm extends StatefulWidget {
  const TxForm(
      {super.key,
      required this.store,
      this.initial,
      this.heardText,
      this.isNew = true});
  final ExpenseStore store;
  final Tx? initial;
  final String? heardText;
  final bool isNew;
  @override
  State<TxForm> createState() => _TxFormState();
}

class _TxFormState extends State<TxForm> {
  late bool _isIncome = widget.initial?.isIncome ?? false;
  late String _listId = widget.initial?.listId ?? widget.store.defaultNewListId;
  late String _catId = widget.initial?.categoryId ?? 'food';
  late DateTime _date = widget.initial?.date ?? DateTime.now();
  late final _amountCtrl = TextEditingController(
      text: (widget.initial?.amount ?? 0) > 0
          ? fmtMoney(widget.initial!.amount).replaceAll(',', '')
          : '');
  late final _noteCtrl =
      TextEditingController(text: widget.initial?.note ?? '');

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cats =
        widget.store.categories.where((c) => c.isIncome == _isIncome).toList();
    if (!cats.any((c) => c.id == _catId) && cats.isNotEmpty) {
      _catId = cats.first.id;
    }
    return Padding(
      padding: EdgeInsets.only(
          left: 18,
          right: 18,
          top: 18,
          bottom: MediaQuery.of(context).viewInsets.bottom + 18),
      child: SingleChildScrollView(
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  widget.heardText != null
                      ? 'تأكيد التسجيل الصوتي'
                      : widget.isNew
                          ? 'معاملة جديدة'
                          : 'تعديل معاملة',
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.bold)),
              if (widget.heardText != null) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: kBg, borderRadius: BorderRadius.circular(14)),
                  child: Text(
                      '🎤 سمعتك بتقول: «${widget.heardText}»\nراجع المبلغ والتصنيف قبل الحفظ.',
                      style: const TextStyle(color: kSub)),
                ),
              ],
              const SizedBox(height: 14),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('مصروف')),
                  ButtonSegment(value: true, label: Text('دخل')),
                ],
                selected: {_isIncome},
                onSelectionChanged: (s) => setState(() => _isIncome = s.first),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: widget.store.lists.any((l) => l.id == _listId)
                    ? _listId
                    : kGeneralListId,
                decoration: const InputDecoration(
                    labelText: 'القائمة', border: OutlineInputBorder()),
                items: [
                  for (final l in widget.store.lists)
                    DropdownMenuItem(
                        value: l.id, child: Text('${l.emoji} ${l.name}')),
                ],
                onChanged: (v) => setState(() => _listId = v ?? _listId),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _amountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(fontSize: 22),
                decoration: const InputDecoration(
                    labelText: 'المبلغ (جنيه)', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in cats)
                    ChoiceChip(
                      label: Text('${c.emoji} ${c.name}'),
                      selected: _catId == c.id,
                      selectedColor: c.color.withValues(alpha: 0.35),
                      onSelected: (_) => setState(() => _catId = c.id),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _noteCtrl,
                decoration: const InputDecoration(
                    labelText: 'ملاحظة (اختياري)',
                    border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              Row(children: [
                const Icon(Icons.calendar_today, size: 18, color: kSub),
                const SizedBox(width: 8),
                Text(dayLabel(_date)),
                const Spacer(),
                TextButton(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _date,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (picked != null) setState(() => _date = picked);
                  },
                  child: const Text('غيّر التاريخ'),
                ),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                if (!widget.isNew)
                  TextButton.icon(
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (_) => AlertDialog(
                          backgroundColor: kCard,
                          title: const Text('حذف المعاملة؟'),
                          content: const Text('مش هتقدر ترجعها بعد الحذف.'),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(context, false),
                                child: const Text('إلغاء')),
                            FilledButton(
                                onPressed: () => Navigator.pop(context, true),
                                child: const Text('احذف')),
                          ],
                        ),
                      );
                      if (ok == true && context.mounted) {
                        widget.store.deleteTx(widget.initial!.id);
                        Navigator.pop(context);
                      }
                    },
                    icon: const Icon(Icons.delete, color: kRed),
                    label: const Text('حذف', style: TextStyle(color: kRed)),
                  ),
                const Spacer(),
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('إلغاء')),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () {
                    final amount = double.tryParse(
                        normalizeArabic(_amountCtrl.text).replaceAll(',', ''));
                    if (amount == null || amount <= 0) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text('اكتب مبلغ صح أكبر من صفر')));
                      return;
                    }
                    Navigator.pop(
                        context,
                        Tx(
                          id: widget.initial?.id ??
                              DateTime.now().microsecondsSinceEpoch.toString(),
                          amount: amount,
                          isIncome: _isIncome,
                          categoryId: _catId,
                          date: _date,
                          note: _noteCtrl.text.trim(),
                          listId: _listId,
                        ));
                  },
                  child: const Text('حفظ'),
                ),
              ]),
            ]),
      ),
    );
  }
}

// ---------- Voice multi-transaction confirmation ----------
class _MultiRow {
  _MultiRow(this.parsed, List<Category> categories)
      : amountCtrl = TextEditingController(
            text: (parsed.amount ?? 0) > 0
                ? fmtMoney(parsed.amount!).replaceAll(',', '')
                : ''),
        noteCtrl = TextEditingController(text: parsed.note),
        isIncome = parsed.isIncome,
        catId =
            parsed.categoryId ?? (parsed.isIncome ? 'income_other' : 'other') {
    if (!categories.any((c) => c.id == catId && c.isIncome == isIncome)) {
      final fallback = categories.where((c) => c.isIncome == isIncome).toList();
      if (fallback.isNotEmpty) catId = fallback.first.id;
    }
  }
  final VoiceParse parsed;
  final TextEditingController amountCtrl;
  final TextEditingController noteCtrl;
  bool isIncome;
  String catId;
  void dispose() {
    amountCtrl.dispose();
    noteCtrl.dispose();
  }
}

class VoiceMultiForm extends StatefulWidget {
  const VoiceMultiForm(
      {super.key,
      required this.store,
      required this.heardText,
      required this.items});
  final ExpenseStore store;
  final String heardText;
  final List<VoiceParse> items;
  @override
  State<VoiceMultiForm> createState() => _VoiceMultiFormState();
}

class _VoiceMultiFormState extends State<VoiceMultiForm> {
  late String _listId = widget.store.defaultNewListId;
  late final List<_MultiRow> _rows =
      widget.items.map((p) => _MultiRow(p, widget.store.categories)).toList();

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  double get _total => _rows.fold(0.0, (s, r) {
        final v = double.tryParse(
            normalizeArabic(r.amountCtrl.text).replaceAll(',', ''));
        return s + (v ?? 0);
      });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
          left: 18,
          right: 18,
          top: 18,
          bottom: MediaQuery.of(context).viewInsets.bottom + 18),
      child: SingleChildScrollView(
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('تأكيد التسجيل الصوتي',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: kBg, borderRadius: BorderRadius.circular(14)),
                child: Text(
                    '🎤 سمعتك بتقول: «${widget.heardText}»\nراجع كل معاملة قبل الحفظ.',
                    style: const TextStyle(color: kSub)),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: widget.store.lists.any((l) => l.id == _listId)
                    ? _listId
                    : kGeneralListId,
                decoration: const InputDecoration(
                    labelText: 'القائمة اللي هتتسجل فيها كلها',
                    border: OutlineInputBorder()),
                items: [
                  for (final l in widget.store.lists)
                    DropdownMenuItem(
                        value: l.id, child: Text('${l.emoji} ${l.name}')),
                ],
                onChanged: (v) => setState(() => _listId = v ?? _listId),
              ),
              const SizedBox(height: 14),
              for (var idx = 0; idx < _rows.length; idx++) ...[
                _rowCard(idx),
                const SizedBox(height: 10),
              ],
              Row(children: [
                Text('الإجمالي: ${fmtMoney(_total)} جنيه',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold)),
                const Spacer(),
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('إلغاء')),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _rows.isEmpty ? null : _saveAll,
                  child: const Text('حفظ الكل'),
                ),
              ]),
            ]),
      ),
    );
  }

  Widget _rowCard(int idx) {
    final row = _rows[idx];
    final cats = widget.store.categories
        .where((c) => c.isIncome == row.isIncome)
        .toList();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration:
          BoxDecoration(color: kBg, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: TextField(
              controller: row.amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(fontSize: 20),
              decoration: const InputDecoration(
                  labelText: 'المبلغ (جنيه)', border: OutlineInputBorder()),
              onChanged: (_) => setState(() {}),
            ),
          ),
          IconButton(
            tooltip: 'حذف السطر',
            icon: const Icon(Icons.delete, color: kRed),
            onPressed: () => setState(() {
              _rows.removeAt(idx).dispose();
            }),
          ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: cats.any((c) => c.id == row.catId)
                  ? row.catId
                  : (cats.isEmpty ? null : cats.first.id),
              decoration: const InputDecoration(
                  labelText: 'التصنيف', border: OutlineInputBorder()),
              items: [
                for (final c in cats)
                  DropdownMenuItem(
                      value: c.id, child: Text('${c.emoji} ${c.name}')),
              ],
              onChanged: (v) => setState(() => row.catId = v ?? row.catId),
            ),
          ),
          const SizedBox(width: 10),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('مصروف')),
              ButtonSegment(value: true, label: Text('دخل')),
            ],
            selected: {row.isIncome},
            onSelectionChanged: (s) => setState(() {
              row.isIncome = s.first;
              final next = widget.store.categories
                  .where((c) => c.isIncome == row.isIncome)
                  .toList();
              if (!next.any((c) => c.id == row.catId) && next.isNotEmpty) {
                row.catId = next.first.id;
              }
            }),
          ),
        ]),
        const SizedBox(height: 10),
        TextField(
          controller: row.noteCtrl,
          decoration: const InputDecoration(
              labelText: 'ملاحظة', border: OutlineInputBorder()),
        ),
      ]),
    );
  }

  void _saveAll() {
    final now = DateTime.now();
    final out = <Tx>[];
    for (var idx = 0; idx < _rows.length; idx++) {
      final row = _rows[idx];
      final amount = double.tryParse(
          normalizeArabic(row.amountCtrl.text).replaceAll(',', ''));
      if (amount == null || amount <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('في مبلغ مش صح، راجع كل السطور قبل الحفظ')));
        return;
      }
      out.add(Tx(
        id: '${now.microsecondsSinceEpoch}_$idx',
        amount: amount,
        isIncome: row.isIncome,
        categoryId: row.catId,
        date: now,
        note: row.noteCtrl.text.trim(),
        listId: _listId,
      ));
    }
    Navigator.pop(context, out);
  }
}

// ---------- Stats ----------
class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key, required this.store});
  final ExpenseStore store;
  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  StatsPeriod _period = StatsPeriod.month;
  DateTime _anchor = DateTime.now();

  ExpenseStore get store => widget.store;

  String get _periodName => switch (_period) {
        StatsPeriod.day => 'اليوم',
        StatsPeriod.week => 'الأسبوع',
        StatsPeriod.month => 'الشهر',
      };

  String _rangeLabel() {
    final r = periodRange(_period, _anchor);
    String d(DateTime x) => '${x.day} ${_monthNames[x.month - 1]} ${x.year}';
    return switch (_period) {
      StatsPeriod.day => d(r.start),
      StatsPeriod.week =>
        '${d(r.start)} ← ${d(r.end.subtract(const Duration(days: 1)))}',
      StatsPeriod.month => '${_monthNames[r.start.month - 1]} ${r.start.year}',
    };
  }

  bool get _isCurrent {
    final now = DateTime.now();
    return periodRange(_period, _anchor).start ==
        periodRange(_period, now).start;
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _anchor,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 366)),
      helpText: 'اختار $_periodName اللي عايز إحصاءاته',
    );
    if (picked != null) setState(() => _anchor = picked);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final stats = periodStats(store.filteredTxs, _period, _anchor);
    final prevStats = periodStats(
        store.filteredTxs, _period, shiftPeriod(_period, _anchor, -1));
    final sorted = stats.byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final range = periodRange(_period, _anchor);
    final totalDays = range.end.difference(range.start).inDays;
    final elapsedDays = _isCurrent
        ? (DateTime(now.year, now.month, now.day)
                .difference(range.start)
                .inDays +
            1)
        : totalDays;
    final highlight = switch (_period) {
      StatsPeriod.day => _isCurrent ? now.hour : -1,
      StatsPeriod.week => _isCurrent
          ? DateTime(now.year, now.month, now.day)
              .difference(range.start)
              .inDays
          : -1,
      StatsPeriod.month => _isCurrent ? now.day - 1 : -1,
    };
    final barLabels = switch (_period) {
      StatsPeriod.day => [for (var h = 0; h < 24; h++) h % 6 == 0 ? '$h' : ''],
      StatsPeriod.week => const [
          'السبت',
          'الأحد',
          'الاثنين',
          'الثلاثاء',
          'الأربعاء',
          'الخميس',
          'الجمعة'
        ],
      StatsPeriod.month => [
          for (var d = 1; d <= stats.bars.length; d++)
            d % 5 == 0 || d == 1 ? '$d' : ''
        ],
    };
    final chartTitle = switch (_period) {
      StatsPeriod.day => 'مصروف كل ساعة في اليوم',
      StatsPeriod.week => 'مصروف كل يوم في الأسبوع (يبدأ السبت)',
      StatsPeriod.month => 'مصروف كل يوم في الشهر',
    };

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: [
          Text('الإحصاءات 📊 · ${store.currentListName}',
              style:
                  const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          SegmentedButton<StatsPeriod>(
            segments: const [
              ButtonSegment(value: StatsPeriod.day, label: Text('اليوم')),
              ButtonSegment(value: StatsPeriod.week, label: Text('الأسبوع')),
              ButtonSegment(value: StatsPeriod.month, label: Text('الشهر')),
            ],
            selected: {_period},
            onSelectionChanged: (s) => setState(() {
              _period = s.first;
              _anchor = DateTime.now();
            }),
            style: SegmentedButton.styleFrom(
              backgroundColor: kCard,
              selectedBackgroundColor: kAccent,
              selectedForegroundColor: Colors.black,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            color: kCard,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Row(children: [
              IconButton(
                tooltip: '$_periodName اللي فات',
                icon: const Icon(Icons.chevron_right),
                onPressed: () =>
                    setState(() => _anchor = shiftPeriod(_period, _anchor, -1)),
              ),
              Expanded(
                child: InkWell(
                  onTap: _pickDate,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(children: [
                      Text(_rangeLabel(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold)),
                      const Text('دوس عشان تختار تاريخ تاني 📅',
                          style: TextStyle(color: kSub, fontSize: 11)),
                    ]),
                  ),
                ),
              ),
              IconButton(
                tooltip: '$_periodName اللي جاي',
                icon: const Icon(Icons.chevron_left),
                onPressed: _isCurrent
                    ? null
                    : () => setState(
                        () => _anchor = shiftPeriod(_period, _anchor, 1)),
              ),
            ]),
          ),
          if (!_isCurrent)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _anchor = DateTime.now()),
                icon: const Icon(Icons.today, size: 18),
                label: Text('ارجع لـ$_periodName الحالي'),
              ),
            ),
          const SizedBox(height: 6),
          Row(children: [
            _statCard('مصروف $_periodName', stats.expense),
            const SizedBox(width: 10),
            _statCard('دخل $_periodName', stats.income, color: kAccent),
            const SizedBox(width: 10),
            _statCard('الباقي', stats.balance,
                color: stats.balance >= 0 ? kAccent : kRed),
          ]),
          const SizedBox(height: 22),
          Text(chartTitle,
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          Card(
            color: kCard,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
              child: PeriodBarsChart(
                  values: stats.bars,
                  labels: barLabels,
                  highlight: highlight,
                  emptyText: 'مفيش مصروفات في $_periodName ده'),
            ),
          ),
          const SizedBox(height: 22),
          Text('ملخص $_periodName 💡',
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          Card(
            color: kCard,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final tip
                      in _periodTips(stats, prevStats, sorted, elapsedDays))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            margin: const EdgeInsets.only(top: 8, left: 8),
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                                color: kAccent, shape: BoxShape.circle),
                          ),
                          Expanded(
                              child: Text(tip,
                                  style: const TextStyle(height: 1.5))),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_period == StatsPeriod.month && _isCurrent) ...[
            const SizedBox(height: 22),
            const Text('اقتراحات لميزانيتك 💡',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Card(
              color: kCard,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18)),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final tip in budgetInsights(
                            txs: store.filteredTxs,
                            categories: store.categories,
                            budget: store.currentBudget,
                            now: now)
                        .tips)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              margin: const EdgeInsets.only(top: 8, left: 8),
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                  color: kAccent, shape: BoxShape.circle),
                            ),
                            Expanded(
                                child: Text(tip,
                                    style: const TextStyle(height: 1.5))),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 22),
          const Text('ميزانية بعدد أيام 🎯',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          _customBudgetCard(now),
          const SizedBox(height: 22),
          Text('مصروف $_periodName حسب التصنيف',
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          if (sorted.isEmpty)
            Text('مفيش مصروفات في $_periodName ده',
                style: const TextStyle(color: kSub))
          else ...[
            Center(
              child: SizedBox(
                width: 210,
                height: 210,
                child: CustomPaint(
                  painter: PiePainter([
                    for (final e in sorted)
                      (store.categoryById(e.key).color, e.value)
                  ]),
                  child: Center(
                    child: Text('${fmtMoney(stats.expense)} ج',
                        style: const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.bold)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            for (final e in sorted)
              Builder(builder: (context) {
                final cat = store.categoryById(e.key);
                final pct =
                    stats.expense == 0 ? 0 : e.value / stats.expense * 100;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(children: [
                    Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                            color: cat.color,
                            borderRadius: BorderRadius.circular(4))),
                    const SizedBox(width: 10),
                    Text('${cat.emoji} ${cat.name}'),
                    const Spacer(),
                    Text('${fmtMoney(e.value)} ج · ${pct.round()}٪',
                        style: const TextStyle(color: kSub)),
                  ]),
                );
              }),
          ],
        ],
      ),
    );
  }

  List<String> _periodTips(PeriodStats stats, PeriodStats prev,
      List<MapEntry<String, double>> sorted, int elapsedDays) {
    if (stats.count == 0) {
      return ['مفيش معاملات في $_periodName ده لسه 📝'];
    }
    final tips = <String>['${stats.count} معاملة في $_periodName ده.'];
    if (sorted.isNotEmpty && stats.expense > 0) {
      final cat = store.categoryById(sorted.first.key);
      final pct = (sorted.first.value / stats.expense * 100).round();
      tips.add(
          'أكبر مصروف في ${cat.emoji} ${cat.name}: ${fmtMoney(sorted.first.value)} جنيه ($pct٪).');
    }
    if (_period != StatsPeriod.day && elapsedDays > 0 && stats.expense > 0) {
      tips.add(
          'متوسط المصروف اليومي ${fmtMoney((stats.expense / elapsedDays).roundToDouble())} جنيه.');
    }
    if (stats.biggest != null) {
      final b = stats.biggest!;
      final cat = store.categoryById(b.categoryId);
      tips.add(
          'أكبر معاملة: ${fmtMoney(b.amount)} جنيه في ${cat.emoji} ${cat.name}${b.note.isEmpty ? '' : ' (${b.note})'} يوم ${b.date.day} ${_monthNames[b.date.month - 1]}.');
    }
    if (prev.expense > 0 && stats.expense > 0) {
      final diff = (stats.expense - prev.expense) / prev.expense * 100;
      tips.add(diff >= 0
          ? 'مصروفك زاد ${diff.round()}٪ عن $_periodName اللي فات (${fmtMoney(prev.expense)} جنيه).'
          : 'مصروفك قل ${(-diff).round()}٪ عن $_periodName اللي فات (${fmtMoney(prev.expense)} جنيه) ✅');
    }
    return tips;
  }

  Widget _customBudgetCard(DateTime now) {
    final b = store.customBudget;
    if (b == null) {
      return Card(
        color: kCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ListTile(
          leading: const Icon(Icons.date_range, color: kAccent),
          title: const Text('حدد ميزانية لعدد أيام تختاره'),
          subtitle: const Text(
              'مثال: 2000 جنيه لـ10 أيام من شهر تختاره، ونحسبلك الفاضل والمعدل اليومي الآمن',
              style: TextStyle(color: kSub)),
          trailing: const Icon(Icons.add),
          onTap: _editCustomBudget,
        ),
      );
    }
    final r = customBudgetResult(b, store.txs, now);
    final listName = b.listId == kAllListsId
        ? 'الكل'
        : '${store.listById(b.listId).emoji} ${store.listById(b.listId).name}';
    String d(DateTime x) => '${x.day} ${_monthNames[x.month - 1]} ${x.year}';
    final ratio = b.amount <= 0 ? 0.0 : (r.spent / b.amount).clamp(0.0, 1.0);
    return Card(
      color: kCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(
                  '${fmtMoney(b.amount)} جنيه لـ${b.days} يوم · $listName',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold)),
            ),
            IconButton(
                tooltip: 'تعديل',
                icon: const Icon(Icons.edit, size: 18),
                onPressed: _editCustomBudget),
            IconButton(
                tooltip: 'حذف',
                icon: const Icon(Icons.delete_outline, size: 18),
                onPressed: () async {
                  store.customBudget = null;
                  await store.save();
                  if (mounted) setState(() {});
                }),
          ]),
          Text('من ${d(b.start)} لـ${d(b.endDay)}',
              style: const TextStyle(color: kSub)),
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: ratio,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
            backgroundColor: const Color(0xFF262C34),
            color: r.remaining < 0
                ? kRed
                : ratio >= 0.8
                    ? kOrange
                    : kAccent,
          ),
          const SizedBox(height: 10),
          Text('صرفت ${fmtMoney(r.spent)} جنيه في ${r.elapsedDays} يوم'),
          Text(
            r.remaining >= 0
                ? 'فاضل ${fmtMoney(r.remaining)} جنيه'
                : 'عديتها بـ${fmtMoney(-r.remaining)} جنيه ⚠️',
            style: TextStyle(
                color: r.remaining >= 0 ? kAccent : kRed,
                fontWeight: FontWeight.bold),
          ),
          if (r.remainingDays > 0)
            Text(
                'المعدل اليومي الآمن لباقي المدة (${r.remainingDays} يوم شامل النهاردة): حوالي ${fmtMoney(r.safeDaily.roundToDouble())} جنيه في اليوم 🎯'),
          if (r.elapsedDays > 0)
            Text(
                'متوسط مصروفك اليومي لحد دلوقتي: ${fmtMoney(r.dailyAverage.roundToDouble())} جنيه',
                style: const TextStyle(color: kSub)),
        ]),
      ),
    );
  }

  Future<void> _editCustomBudget() async {
    final existing = store.customBudget;
    final amountCtrl = TextEditingController(
        text: existing == null ? '' : fmtMoney(existing.amount));
    final daysCtrl = TextEditingController(text: '${existing?.days ?? 10}');
    var start = existing?.start ?? DateTime.now();
    final saved = await showDialog<CustomBudget>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          backgroundColor: kCard,
          title: const Text('ميزانية بعدد أيام 🎯'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'المبلغ (جنيه)', hintText: 'مثال: 2000'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: daysCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'عدد الأيام', hintText: 'مثال: 10'),
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_month, color: kAccent),
              title: Text(
                  'تبدأ: ${start.day} ${_monthNames[start.month - 1]} ${start.year}'),
              subtitle: const Text('دوس عشان تختار الشهر واليوم',
                  style: TextStyle(color: kSub)),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: start,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now().add(const Duration(days: 730)),
                  helpText: 'اختار أول يوم في المدة',
                );
                if (picked != null) setLocal(() => start = picked);
              },
            ),
            Text('هتتحسب على قائمة: ${store.currentListName}',
                style: const TextStyle(color: kSub, fontSize: 12)),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                final amount =
                    double.tryParse(amountCtrl.text.replaceAll(',', ''));
                final days = int.tryParse(daysCtrl.text);
                if (amount == null || amount <= 0 || days == null || days < 1) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('اكتب مبلغ وعدد أيام صح، زي 2000 و10')));
                  return;
                }
                Navigator.pop(
                    context,
                    CustomBudget(
                        amount: amount,
                        start: start,
                        days: days,
                        listId: store.currentListId));
              },
              child: const Text('احفظ'),
            ),
          ],
        ),
      ),
    );
    if (saved != null) {
      store.customBudget = saved;
      await store.save();
      if (mounted) setState(() {});
    }
  }

  Widget _statCard(String label, double value, {Color color = Colors.white}) =>
      Expanded(
        child: Card(
          color: kCard,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(children: [
              Text(label,
                  style: const TextStyle(color: kSub, fontSize: 12),
                  textAlign: TextAlign.center),
              const SizedBox(height: 6),
              Text('${fmtMoney(value)} ج',
                  style: TextStyle(
                      color: color, fontSize: 17, fontWeight: FontWeight.bold)),
            ]),
          ),
        ),
      );
}

class PeriodBarsChart extends StatelessWidget {
  const PeriodBarsChart(
      {super.key,
      required this.values,
      required this.labels,
      required this.highlight,
      required this.emptyText});
  final List<double> values;
  final List<String> labels;
  final int highlight; // index of today/now, -1 when viewing another period
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final maxValue = values.fold(0.0, (m, v) => v > m ? v : m);
    if (maxValue <= 0) {
      return Text(emptyText, style: const TextStyle(color: kSub));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('الأعلى: ${fmtMoney(maxValue)} جنيه',
            style: const TextStyle(color: kSub, fontSize: 12)),
        const SizedBox(height: 8),
        SizedBox(
          height: 130,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < values.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1),
                    child: Container(
                      height:
                          values[i] <= 0 ? 3 : 8 + (values[i] / maxValue) * 118,
                      decoration: BoxDecoration(
                        color: i == highlight
                            ? kOrange
                            : highlight >= 0 && i > highlight
                                ? const Color(0xFF262C34)
                                : kAccent,
                        borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(3)),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (var i = 0; i < values.length; i++)
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    i < labels.length ? labels[i] : '',
                    maxLines: 1,
                    softWrap: false,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: kSub, fontSize: 10),
                  ),
                ),
              ),
          ],
        ),
        if (highlight >= 0) ...[
          const SizedBox(height: 4),
          const Text('العمود البرتقالي هو دلوقتي',
              style: TextStyle(color: kSub, fontSize: 11)),
        ],
      ],
    );
  }
}

/// توافق مع الاختبارات والمعاينات القديمة: أعمدة أيام الشهر الحالي.
class DailyBarsChart extends StatelessWidget {
  const DailyBarsChart({super.key, required this.values, required this.today});
  final List<double> values;
  final int today;

  @override
  Widget build(BuildContext context) => PeriodBarsChart(
        values: values,
        labels: [
          for (var d = 1; d <= values.length; d++)
            d % 5 == 0 || d == 1 ? '$d' : ''
        ],
        highlight: today - 1,
        emptyText: 'مفيش مصروفات الشهر ده لسه',
      );
}

class PiePainter extends CustomPainter {
  PiePainter(this.slices);
  final List<(Color, double)> slices;
  @override
  void paint(Canvas canvas, Size size) {
    final total = slices.fold(0.0, (s, e) => s + e.$2);
    if (total <= 0) return;
    final rect = Offset.zero & size;
    var start = -math.pi / 2;
    final paint = Paint()..style = PaintingStyle.fill;
    for (final (color, value) in slices) {
      final sweep = value / total * 2 * math.pi;
      paint.color = color;
      canvas.drawArc(rect, start, sweep, true, paint);
      start += sweep;
    }
    // Donut hole
    paint.color = kBg;
    canvas.drawCircle(size.center(Offset.zero), size.width * 0.30, paint);
  }

  @override
  bool shouldRepaint(PiePainter old) => old.slices != slices;
}

// ---------- Settings ----------
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.store});
  final ExpenseStore store;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: [
          const Text('الإعدادات ⚙️',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          Card(
            color: kCard,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: Column(children: [
              ListTile(
                leading:
                    const Icon(Icons.account_balance_wallet, color: kAccent),
                title: Text('الميزانية الشهرية · ${store.currentListName}'),
                subtitle: Text(
                    store.currentBudget == null
                        ? 'مش محددة'
                        : '${fmtMoney(store.currentBudget!)} جنيه',
                    style: const TextStyle(color: kSub)),
                trailing: const Icon(Icons.edit, size: 18),
                onTap: () => _editBudget(context),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.list_alt, color: kAccent),
                title: const Text('قوائم المصروفات'),
                subtitle: Text(
                    store.lists.map((l) => '${l.emoji} ${l.name}').join(' · '),
                    style: const TextStyle(color: kSub)),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => ListsScreen(store: store))),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.category, color: kAccent),
                title: const Text('التصنيفات'),
                subtitle: const Text('إضافة وتعديل وحذف التصنيفات',
                    style: TextStyle(color: kSub)),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => CategoriesScreen(store: store))),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.repeat, color: kAccent),
                title: const Text('المصروفات المتكررة'),
                subtitle: Text(
                    store.recurring.isEmpty
                        ? 'إيجار وفواتير تتسجل لوحدها كل شهر'
                        : '${store.recurring.where((r) => r.enabled).length} شغالة من ${store.recurring.length}',
                    style: const TextStyle(color: kSub)),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => RecurringScreen(store: store))),
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary:
                    const Icon(Icons.notifications_active, color: kAccent),
                title: const Text('تنبيهات الميزانية'),
                subtitle: const Text(
                    'إشعار عند 80٪ وعند تجاوز الميزانية، مرة واحدة لكل حد في الشهر',
                    style: TextStyle(color: kSub)),
                value: store.budgetAlertsOn,
                onChanged: (v) async {
                  if (v) {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (_) => AlertDialog(
                        backgroundColor: kCard,
                        title: const Text('تنبيهات الميزانية 🔔'),
                        content: const Text(
                            'هنبعتلك إشعار لما مصروف الشهر يوصل 80٪ من ميزانيتك، وإشعار تاني لو عديتها. مرة واحدة لكل حد في الشهر، من غير إزعاج.'),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: const Text('لا، شكرًا')),
                          FilledButton(
                              onPressed: () => Navigator.pop(context, true),
                              child: const Text('تمام، فعّلها')),
                        ],
                      ),
                    );
                    if (ok != true) return;
                    await BudgetNotifications.requestPermission();
                  }
                  store.budgetAlertsOn = v;
                  await store.save();
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.upload, color: kAccent),
                title: const Text('تصدير البيانات'),
                subtitle: const Text('نسخ JSON يدويًا، بقرارك بس',
                    style: TextStyle(color: kSub)),
                onTap: () async {
                  final data = jsonEncode({
                    'categories':
                        store.categories.map((c) => c.toJson()).toList(),
                    'txs': store.txs.map((t) => t.toJson()).toList(),
                    'budget': store.monthlyBudget,
                    'lists': store.lists.map((l) => l.toJson()).toList(),
                    'currentList': store.currentListId,
                    'recurring':
                        store.recurring.map((r) => r.toJson()).toList(),
                    'customBudget': store.customBudget?.toJson(),
                  });
                  await Clipboard.setData(ClipboardData(text: data));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('اتنسخت البيانات، الصقها في مكان آمن')));
                  }
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.download, color: kAccent),
                title: const Text('استيراد البيانات'),
                subtitle: const Text('لصق JSON سبق تصديره',
                    style: TextStyle(color: kSub)),
                onTap: () => _import(context),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          Card(
            color: kCard,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: Column(children: [
              ListTile(
                leading: const Icon(Icons.mic, color: kAccent),
                title: const Text('التسجيل الصوتي'),
                subtitle: const Text(
                    'سجّل مصروفك بصوتك من زرار الميكروفون في الرئيسية. مشاركة ريكورد واتساب للتطبيق مرحلة تانية جاية.',
                    style: TextStyle(color: kSub)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary:
                    const Icon(Icons.fact_check_outlined, color: kAccent),
                title: const Text('مراجعة المعاملة قبل الحفظ'),
                subtitle: const Text(
                    'مفعّلة: تظهر صفحة التأكيد والتعديل بعد «خلصت». مقفولة: تتحفظ المعاملة على طول.',
                    style: TextStyle(color: kSub)),
                value: store.reviewVoiceBeforeSave,
                onChanged: (v) async {
                  store.reviewVoiceBeforeSave = v;
                  await store.save();
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.system_update, color: kAccent),
                title: const Text('فحص التحديث'),
                subtitle: Text('الإصدار الحالي $appVersion',
                    style: const TextStyle(color: kSub)),
                onTap: () => _checkUpdate(context),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  Future<void> _editBudget(BuildContext context) async {
    final ctrl = TextEditingController(
        text: store.currentBudget == null
            ? ''
            : fmtMoney(store.currentBudget!).replaceAll(',', ''));
    final result = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: kCard,
        title: Text('ميزانية ${store.currentListName} الشهرية'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
              labelText: 'المبلغ بالجنيه (سيبه فاضي للإلغاء)'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(context, ctrl.text),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (result == null) return;
    final v = double.tryParse(normalizeArabic(result).replaceAll(',', ''));
    store.setCurrentBudget((v != null && v > 0) ? v : null);
    await store.save();
    if (store.currentBudget != null &&
        store.budgetAlertsOn &&
        context.mounted &&
        !await BudgetNotifications.enabled() &&
        context.mounted) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          backgroundColor: kCard,
          title: const Text('تنبيهات الميزانية 🔔'),
          content: const Text(
              'تحب ننبهك بإشعار لما مصروف الشهر يوصل 80٪ من الميزانية، وإشعار تاني لو عديتها؟ مرة واحدة لكل حد في الشهر.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('لا، شكرًا')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('تمام، فعّلها')),
          ],
        ),
      );
      if (ok == true) {
        await BudgetNotifications.requestPermission();
      } else {
        // Respect the refusal: turn alerts off instead of asking again.
        store.budgetAlertsOn = false;
        await store.save();
      }
    }
  }

  Future<void> _import(BuildContext context) async {
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('استيراد البيانات'),
        content: TextField(
          controller: ctrl,
          maxLines: 5,
          decoration: const InputDecoration(
              hintText: 'الصق JSON هنا... هيستبدل البيانات الحالية'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(context, ctrl.text),
              child: const Text('استيراد')),
        ],
      ),
    );
    if (result == null || result.trim().isEmpty) return;
    try {
      final j = jsonDecode(result) as Map<String, dynamic>;
      store.categories = (j['categories'] as List)
          .map((e) => Category.fromJson(e as Map<String, dynamic>))
          .toList();
      store.txs = (j['txs'] as List)
          .map((e) => Tx.fromJson(e as Map<String, dynamic>))
          .toList();
      store.monthlyBudget = (j['budget'] as num?)?.toDouble();
      if (j['lists'] is List) {
        store.lists = (j['lists'] as List)
            .map((e) => ExpenseList.fromJson(e as Map<String, dynamic>))
            .toList();
        if (!store.lists.any((l) => l.id == kGeneralListId)) {
          store.lists.insert(
              0,
              ExpenseList(
                  id: kGeneralListId,
                  name: 'عام',
                  emoji: '📋',
                  budget: store.monthlyBudget));
        }
        store.currentListId = j['currentList'] as String? ?? kAllListsId;
        if (store.currentListId != kAllListsId &&
            !store.lists.any((l) => l.id == store.currentListId)) {
          store.currentListId = kAllListsId;
        }
      } else {
        store.lists = defaultExpenseLists(generalBudget: store.monthlyBudget);
        store.currentListId = kAllListsId;
      }
      if (j['recurring'] is List) {
        store.recurring = (j['recurring'] as List)
            .map((e) => RecurringTx.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      if (j['customBudget'] is Map) {
        store.customBudget = CustomBudget.fromJson(
            (j['customBudget'] as Map).cast<String, dynamic>());
      }
      store.applyRecurringNow();
      await store.save();
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('تم الاستيراد ✅')));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('البيانات دي مش سليمة، اتأكد إنك لصقت JSON كامل')));
      }
    }
  }

  Future<void> _checkUpdate(BuildContext context) async {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('بدوّر على تحديث...')));
    UpdateInfo? update;
    try {
      update = await checkForUpdate();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
      return;
    }
    if (!context.mounted) return;
    if (update == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('إنت على أحدث إصدار ✅')));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: kCard,
        title: Text('في تحديث جديد ${update!.version}'),
        content: const Text('تحب تنزّله وتثبّته دلوقتي؟'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('بعدين')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('حدّث')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;

    // Explain the install permission before downloading anything.
    if (!await canInstallUpdates()) {
      if (!context.mounted) return;
      final openSettings = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          backgroundColor: kCard,
          title: const Text('محتاج إذن تثبيت الأول'),
          content: const Text(
              'عشان التحديث يتثبّت من جوه التطبيق، أندرويد محتاج تسمح لمصروفاتي بتثبيت التطبيقات. دوس «افتح الإعدادات» وفعّل «السماح من هذا المصدر»، وبعدين ارجع ودوس فحص التحديث تاني.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('بعدين')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('افتح الإعدادات')),
          ],
        ),
      );
      if (openSettings == true) await openInstallSettings();
      return;
    }
    if (!context.mounted) return;

    final progress =
        ValueNotifier<UpdateProgress>(UpdateProgress(0, update.expectedSize));
    final cancelToken = UpdateCancelToken();
    var dialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => UpdateDownloadDialog(
        version: update!.version,
        progress: progress,
        onCancel: cancelToken.cancel,
      ),
    ).then((_) => dialogOpen = false);
    try {
      await downloadAndInstall(update,
          cancelToken: cancelToken, onProgress: (p) => progress.value = p);
      if (context.mounted && dialogOpen) Navigator.of(context).pop();
    } catch (e) {
      if (context.mounted && dialogOpen) Navigator.of(context).pop();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('$e'),
          duration: const Duration(seconds: 6),
        ));
      }
    } finally {
      progress.dispose();
    }
  }
}

/// Live update-download dialog. Progress updates in place through a
/// [ValueNotifier]; the old version queued a SnackBar per network chunk,
/// so the screen kept showing the first queued "1٪" message for ages.
class UpdateDownloadDialog extends StatelessWidget {
  const UpdateDownloadDialog({
    super.key,
    required this.version,
    required this.progress,
    required this.onCancel,
  });
  final String version;
  final ValueNotifier<UpdateProgress> progress;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: kCard,
      title: Text('بينزّل التحديث $version'),
      content: ValueListenableBuilder<UpdateProgress>(
        valueListenable: progress,
        builder: (context, p, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LinearProgressIndicator(
              value: p.fraction,
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
              backgroundColor: const Color(0xFF262C34),
              color: kAccent,
            ),
            const SizedBox(height: 14),
            Text(p.label, style: const TextStyle(fontSize: 16)),
            if (p.attempt > 1) ...[
              const SizedBox(height: 6),
              Text('النت قطع، بنعيد المحاولة (${p.attempt} من 3)...',
                  style: const TextStyle(color: kOrange)),
            ],
            const SizedBox(height: 6),
            const Text('سيب التطبيق مفتوح لحد ما يخلص، وبعدها هيفتح التثبيت.',
                style: TextStyle(color: kSub, fontSize: 13)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: onCancel, child: const Text('إلغاء التنزيل')),
      ],
    );
  }
}

// ---------- Recurring screen ----------
class RecurringScreen extends StatelessWidget {
  const RecurringScreen({super.key, required this.store});
  final ExpenseStore store;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) => Scaffold(
        backgroundColor: kBg,
        appBar: AppBar(
          backgroundColor: kBg,
          title: const Text('المصروفات المتكررة 🔁'),
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: kAccent,
          foregroundColor: Colors.black,
          onPressed: () => _openForm(context),
          icon: const Icon(Icons.add),
          label: const Text('متكرر جديد'),
        ),
        body: store.recurring.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'لسه مفيش مصروفات متكررة.\nضيف الإيجار أو الفواتير وهي تتسجل لوحدها كل شهر في يومها.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: kSub, fontSize: 16),
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: [
                  for (final r in store.recurring)
                    Card(
                      color: kCard,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18)),
                      child: ListTile(
                        leading: Text(store.categoryById(r.categoryId).emoji,
                            style: const TextStyle(fontSize: 26)),
                        title: Text(
                            '${r.note.isEmpty ? store.categoryById(r.categoryId).name : r.note} · ${fmtMoney(r.amount)} جنيه',
                            style: TextStyle(color: r.enabled ? null : kSub)),
                        subtitle: Text(
                            '${r.isIncome ? 'دخل' : 'مصروف'} · يوم ${r.dayOfMonth} من كل شهر${r.enabled ? '' : ' · متوقف'}',
                            style: const TextStyle(color: kSub)),
                        trailing:
                            Row(mainAxisSize: MainAxisSize.min, children: [
                          Switch(
                            value: r.enabled,
                            onChanged: (v) {
                              r.enabled = v;
                              store.updateRecurring(r);
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: kRed),
                            onPressed: () => _confirmDelete(context, r),
                          ),
                        ]),
                        onTap: () => _openForm(context, existing: r),
                      ),
                    ),
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text(
                      'التسجيل بيحصل تلقائيًا أول ما تفتح التطبيق في يوم الاستحقاق أو بعده، مرة واحدة بس كل شهر.',
                      style: TextStyle(color: kSub, fontSize: 13),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, RecurringTx r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('حذف المتكرر؟'),
        content: Text(
            'هيتمسح «${r.note.isEmpty ? store.categoryById(r.categoryId).name : r.note}» ومش هيتسجل تاني. اللي اتسجل قبل كده هيفضل زي ما هو.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('احذف')),
        ],
      ),
    );
    if (ok == true) store.deleteRecurring(r.id);
  }

  void _openForm(BuildContext context, {RecurringTx? existing}) {
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => RecurringForm(store: store, existing: existing)));
  }
}

class RecurringForm extends StatefulWidget {
  const RecurringForm({super.key, required this.store, this.existing});
  final ExpenseStore store;
  final RecurringTx? existing;
  @override
  State<RecurringForm> createState() => _RecurringFormState();
}

class _RecurringFormState extends State<RecurringForm> {
  late final _amount = TextEditingController(
      text: widget.existing == null
          ? ''
          : fmtMoney(widget.existing!.amount).replaceAll(',', ''));
  late final _note = TextEditingController(text: widget.existing?.note ?? '');
  late bool _isIncome = widget.existing?.isIncome ?? false;
  late String _categoryId = widget.existing?.categoryId ??
      widget.store.categories.firstWhere((c) => !c.isIncome).id;
  late int _day = widget.existing?.dayOfMonth ?? 1;
  late String _listId =
      widget.existing?.listId ?? widget.store.defaultNewListId;

  List<Category> get _cats =>
      widget.store.categories.where((c) => c.isIncome == _isIncome).toList();

  @override
  Widget build(BuildContext context) {
    if (!_cats.any((c) => c.id == _categoryId) && _cats.isNotEmpty) {
      _categoryId = _cats.first.id;
    }
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: kBg,
        title: Text(
            widget.existing == null ? 'متكرر جديد 🔁' : 'تعديل المتكرر 🔁'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('مصروف')),
              ButtonSegment(value: true, label: Text('دخل')),
            ],
            selected: {_isIncome},
            onSelectionChanged: (v) => setState(() => _isIncome = v.first),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
                labelText: 'المبلغ بالجنيه', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            key: ValueKey(_isIncome),
            initialValue: _categoryId,
            decoration: const InputDecoration(
                labelText: 'التصنيف', border: OutlineInputBorder()),
            items: [
              for (final c in _cats)
                DropdownMenuItem(
                    value: c.id, child: Text('${c.emoji} ${c.name}'))
            ],
            onChanged: (v) => setState(() => _categoryId = v!),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: widget.store.lists.any((l) => l.id == _listId)
                ? _listId
                : kGeneralListId,
            decoration: const InputDecoration(
                labelText: 'القائمة', border: OutlineInputBorder()),
            items: [
              for (final l in widget.store.lists)
                DropdownMenuItem(
                    value: l.id, child: Text('${l.emoji} ${l.name}'))
            ],
            onChanged: (v) => setState(() => _listId = v ?? _listId),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _note,
            decoration: const InputDecoration(
                labelText: 'ملاحظة (إيجار، فاتورة نت...)',
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 18),
          Text('يتسجل يوم $_day من كل شهر',
              style: const TextStyle(fontSize: 16)),
          Slider(
            value: _day.toDouble(),
            min: 1,
            max: 31,
            divisions: 30,
            label: '$_day',
            onChanged: (v) => setState(() => _day = v.round()),
          ),
          const Text(
            'لو الشهر أقصر من اليوم ده، هيتسجل في آخر يوم فيه.',
            style: TextStyle(color: kSub, fontSize: 13),
          ),
          const SizedBox(height: 22),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save),
            label: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  void _save() {
    final amount =
        double.tryParse(normalizeArabic(_amount.text).replaceAll(',', ''));
    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('اكتب مبلغ صح أكبر من صفر')));
      return;
    }
    final existing = widget.existing;
    if (existing == null) {
      widget.store.addRecurring(RecurringTx(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        amount: amount,
        categoryId: _categoryId,
        dayOfMonth: _day,
        isIncome: _isIncome,
        note: _note.text.trim(),
        listId: _listId,
        createdAt: DateTime.now(),
      ));
    } else {
      existing
        ..amount = amount
        ..categoryId = _categoryId
        ..dayOfMonth = _day
        ..isIncome = _isIncome
        ..note = _note.text.trim()
        ..listId = _listId;
      widget.store.updateRecurring(existing);
    }
    Navigator.pop(context);
  }
}

// ---------- Expense lists (wallets) ----------
class ListsScreen extends StatelessWidget {
  const ListsScreen({super.key, required this.store});
  final ExpenseStore store;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      appBar:
          AppBar(backgroundColor: kBg, title: const Text('قوائم المصروفات 📋')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: kAccent,
        foregroundColor: Colors.black,
        onPressed: () => _edit(context, null),
        icon: const Icon(Icons.add),
        label: const Text('قائمة جديدة'),
      ),
      body: AnimatedBuilder(
        animation: store,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
          children: [
            const Text(
                'قسّم مصاريفك زي البيت والشغل، وكل قائمة ليها معاملاتها وميزانيتها وإحصاءاتها.',
                style: TextStyle(color: kSub)),
            const SizedBox(height: 14),
            for (final l in store.lists)
              Card(
                color: kCard,
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18)),
                child: ListTile(
                  leading: Text(l.emoji, style: const TextStyle(fontSize: 26)),
                  title: Text(l.name,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(
                      '${store.txs.where((t) => t.listId == l.id).length} معاملة'
                      '${l.budget == null ? '' : ' · ميزانية ${fmtMoney(l.budget!)} جنيه'}',
                      style: const TextStyle(color: kSub)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      tooltip: 'تعديل',
                      icon: const Icon(Icons.edit, color: kSub),
                      onPressed: () => _edit(context, l),
                    ),
                    if (l.id != kGeneralListId)
                      IconButton(
                        tooltip: 'حذف القائمة',
                        icon: const Icon(Icons.delete_outline, color: kRed),
                        onPressed: () => _confirmDelete(context, l),
                      ),
                  ]),
                  onTap: () {
                    store.setCurrentList(l.id);
                    Navigator.pop(context);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, ExpenseList l) async {
    final count = store.txs.where((t) => t.listId == l.id).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: kCard,
        title: Text('حذف قائمة «${l.name}»؟'),
        content: Text(
            'المعاملات مش هتتحذف: $count معاملة والمتكررات بتاعتها هتتنقل لقائمة «عام».'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: kRed),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('احذف القائمة وانقل')),
        ],
      ),
    );
    if (ok == true) store.deleteList(l.id);
  }

  Future<void> _edit(BuildContext context, ExpenseList? existing) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final emojiCtrl = TextEditingController(text: existing?.emoji ?? '🏠');
    final budgetCtrl = TextEditingController(
        text: existing?.budget == null
            ? ''
            : fmtMoney(existing!.budget!).replaceAll(',', ''));
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: kCard,
        title: Text(existing == null ? 'قائمة جديدة' : 'تعديل القائمة'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: nameCtrl,
            decoration: const InputDecoration(
                labelText: 'اسم القائمة (البيت، الشغل...)',
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: emojiCtrl,
            decoration: const InputDecoration(
                labelText: 'رمز تعبيري', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: budgetCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
                labelText: 'ميزانية شهرية (اختياري)',
                border: OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final name = nameCtrl.text.trim();
    if (name.isEmpty) return;
    final budget =
        double.tryParse(normalizeArabic(budgetCtrl.text).replaceAll(',', ''));
    final emoji = emojiCtrl.text.trim().isEmpty ? '📋' : emojiCtrl.text.trim();
    if (existing == null) {
      store.addList(ExpenseList(
        id: 'list-${DateTime.now().microsecondsSinceEpoch}',
        name: name,
        emoji: emoji,
        budget: (budget != null && budget > 0) ? budget : null,
      ));
    } else {
      store.updateList(ExpenseList(
        id: existing.id,
        name: name,
        emoji: emoji,
        budget: (budget != null && budget > 0) ? budget : null,
      ));
    }
  }
}

class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key, required this.store});
  final ExpenseStore store;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          backgroundColor: kBg,
          title: const Text('التصنيفات'),
        ),
        floatingActionButton: FloatingActionButton(
          backgroundColor: kAccent,
          foregroundColor: Colors.black,
          onPressed: () => _editCategory(context, null),
          child: const Icon(Icons.add),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final c in store.categories)
              Card(
                color: kCard,
                margin: const EdgeInsets.only(bottom: 8),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                child: ListTile(
                  leading: Text(c.emoji, style: const TextStyle(fontSize: 24)),
                  title: Text(c.name),
                  subtitle: Text(c.isIncome ? 'دخل' : 'مصروف',
                      style: const TextStyle(color: kSub)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                        icon: const Icon(Icons.edit, size: 19),
                        onPressed: () => _editCategory(context, c)),
                    IconButton(
                        icon: const Icon(Icons.delete, size: 19, color: kRed),
                        onPressed: () => _deleteCategory(context, c)),
                  ]),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteCategory(BuildContext context, Category c) async {
    final used = store.txs.any((t) => t.categoryId == c.id);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: kCard,
        title: Text('حذف تصنيف «${c.name}»؟'),
        content: Text(used
            ? 'في معاملات مستخدمة التصنيف ده، هتظهر بعد الحذف باسم «أخرى».'
            : 'مش هتقدر ترجعه بعد الحذف.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('احذف')),
        ],
      ),
    );
    if (ok == true) {
      store.categories.removeWhere((x) => x.id == c.id);
      await store.save();
    }
  }

  Future<void> _editCategory(BuildContext context, Category? existing) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final emojiCtrl = TextEditingController(text: existing?.emoji ?? '📦');
    var isIncome = existing?.isIncome ?? false;
    var colorValue = existing?.colorValue ?? 0xFF9BD189;
    const palette = [
      0xFFF5B041,
      0xFF76C7C0,
      0xFFFFD54F,
      0xFFBB8FCE,
      0xFFE57373,
      0xFF64B5F6,
      0xFF81C784,
      0xFF9BD189,
      0xFF4DB6AC,
      0xFF9AA4AE,
    ];
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          backgroundColor: kCard,
          title: Text(existing == null ? 'تصنيف جديد' : 'تعديل تصنيف'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'الاسم')),
            TextField(
                controller: emojiCtrl,
                decoration:
                    const InputDecoration(labelText: 'الأيقونة (إيموجي واحد)')),
            const SizedBox(height: 10),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('مصروف')),
                ButtonSegment(value: true, label: Text('دخل')),
              ],
              selected: {isIncome},
              onSelectionChanged: (s) => setLocal(() => isIncome = s.first),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, children: [
              for (final v in palette)
                GestureDetector(
                  onTap: () => setLocal(() => colorValue = v),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: Color(v),
                      shape: BoxShape.circle,
                      border: colorValue == v
                          ? Border.all(color: Colors.white, width: 3)
                          : null,
                    ),
                  ),
                ),
            ]),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (ok != true || nameCtrl.text.trim().isEmpty) return;
    final emoji = emojiCtrl.text.trim().isEmpty
        ? '📦'
        : String.fromCharCode(emojiCtrl.text.trim().runes.first);
    if (existing == null) {
      store.categories.add(Category(
        id: 'cat_${DateTime.now().microsecondsSinceEpoch}',
        name: nameCtrl.text.trim(),
        emoji: emoji,
        colorValue: colorValue,
        isIncome: isIncome,
      ));
    } else {
      existing
        ..name = nameCtrl.text.trim()
        ..emoji = emoji
        ..colorValue = colorValue
        ..isIncome = isIncome;
    }
    await store.save();
  }
}
