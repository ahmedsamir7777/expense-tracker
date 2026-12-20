import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

class Tx {
  Tx(
      {required this.id,
      required this.amount,
      required this.isIncome,
      required this.categoryId,
      required this.date,
      this.note = ''});
  String id;
  double amount;
  bool isIncome;
  String categoryId;
  DateTime date;
  String note;
  Map<String, dynamic> toJson() => {
        'id': id,
        'amount': amount,
        'income': isIncome,
        'cat': categoryId,
        'date': date.toIso8601String(),
        'note': note,
      };
  factory Tx.fromJson(Map<String, dynamic> j) => Tx(
        id: j['id'] as String,
        amount: (j['amount'] as num).toDouble(),
        isIncome: j['income'] as bool? ?? false,
        categoryId: j['cat'] as String,
        date: DateTime.parse(j['date'] as String),
        note: j['note'] as String? ?? '',
      );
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

/// Extract an amount from spoken Arabic: digits (٥٠ / 50 / 1,500) or number
/// words (خمسين، مية وخمسين، ألف وخمسمية، خمسة آلاف، ألفين).
double? extractAmount(String raw) {
  final t = normalizeArabic(raw);
  final digitMatch = RegExp(r'\d[\d,]*(?:\.\d+)?').firstMatch(t);
  if (digitMatch != null) {
    final v = double.tryParse(digitMatch.group(0)!.replaceAll(',', ''));
    if (v != null && v > 0) return v;
  }
  final words = t
      .replaceAll(RegExp(r'[^0-9a-zA-Z\u0600-\u06FF\s]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  var total = 0.0;
  var group = 0.0;
  var found = false;
  for (var idx = 0; idx < words.length; idx++) {
    var w = words[idx];
    if ((w.startsWith('و') || w.startsWith('ب')) && w.length > 1) {
      final stripped = w.substring(1);
      if (_units.containsKey(stripped) ||
          _tens.containsKey(stripped) ||
          _hundreds.containsKey(stripped) ||
          stripped == 'الف' ||
          stripped == 'الاف' ||
          stripped == 'الفين') {
        w = stripped;
      }
    }
    // «ميه» after فاتورة or before معدنية is water, not 100.
    if ((w == 'ميه' || w == 'مايه') &&
        ((idx > 0 && words[idx - 1] == 'فاتوره') ||
            (idx + 1 < words.length && words[idx + 1] == 'معدنيه'))) {
      continue;
    }
    if (_units.containsKey(w)) {
      group += _units[w]!;
      found = true;
    } else if (_tens.containsKey(w)) {
      group += _tens[w]!;
      found = true;
    } else if (_hundreds.containsKey(w)) {
      group += _hundreds[w]!;
      found = true;
    } else if (w == 'الف' || w == 'الاف' || w == 'ألف') {
      total += (group == 0 ? 1 : group) * 1000;
      group = 0;
      found = true;
    } else if (w == 'الفين') {
      total += 2000;
      found = true;
    } else if (w == 'مليون') {
      total += (group == 0 ? 1 : group) * 1000000;
      group = 0;
      found = true;
    }
  }
  final result = total + group;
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
    'ميه معدنيه'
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
    'ميه',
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
  'على',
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
  final int end; // token index, exclusive
  final double value;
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
      if (n == 'و' || (n.startsWith('و') && n.length > 1 && t > 0)) {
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
    if (n.startsWith('و') && n.length > 1 && !_isNumberWord(n)) {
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
class ExpenseStore extends ChangeNotifier {
  List<Category> categories = defaultCategories();
  List<Tx> txs = [];
  double? monthlyBudget;
  bool loaded = false;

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
    loaded = true;
    notifyListeners();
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
    notifyListeners();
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

  double sumWhere(bool Function(Tx) test, {bool income = false}) => txs
      .where((t) => t.isIncome == income && test(t))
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

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.store});
  final ExpenseStore store;
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  final _speech = SpeechToText();

  Future<void> _voiceAdd() async {
    final store = widget.store;
    bool available;
    try {
      available = await _speech.initialize(
        onError: (_) {},
        onStatus: (_) {},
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

    var heard = '';
    var listening = true;
    final done = showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocal) {
          Future<void> start() async {
            await _speech.listen(
              listenOptions: SpeechListenOptions(
                localeId: localeId,
                partialResults: true,
                listenFor: const Duration(seconds: 30),
                pauseFor: const Duration(seconds: 4),
              ),
              onResult: (r) {
                heard = r.recognizedWords;
                if (r.finalResult) listening = false;
                setLocal(() {});
              },
            );
          }

          if (listening && !_speech.isListening) {
            WidgetsBinding.instance.addPostFrameCallback((_) => start());
          }
          return AlertDialog(
            backgroundColor: kCard,
            title: const Text('🎤 قول المصروف'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(
                heard.isEmpty
                    ? 'بسمعك... قول زي: «صرفت خمسين جنيه أكل»'
                    : heard,
                style: TextStyle(
                    fontSize: 17, color: heard.isEmpty ? kSub : Colors.white),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              if (listening) const CircularProgressIndicator(color: kAccent),
            ]),
            actions: [
              TextButton(
                onPressed: () async {
                  await _speech.stop();
                  if (dialogContext.mounted) {
                    Navigator.pop(dialogContext);
                  }
                },
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: heard.isEmpty
                    ? null
                    : () async {
                        await _speech.stop();
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, heard);
                        }
                      },
                child: const Text('تمام'),
              ),
            ],
          );
        },
      ),
    );
    final text = await done;
    if (!mounted || text == null || text.trim().isEmpty) return;
    final parsedList = parseVoiceMulti(text, store.categories);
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
    final budget = store.monthlyBudget;

    var list = [...store.txs]..sort((a, b) => b.date.compareTo(a.date));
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
            '${cat.name} · ${tx.date.day}/${tx.date.month}/${tx.date.year}',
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
      ));
    }
    Navigator.pop(context, out);
  }
}

// ---------- Stats ----------
class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key, required this.store});
  final ExpenseStore store;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final weekStart = today.subtract(Duration(days: now.weekday % 7));
    bool isToday(Tx t) => !t.date.isBefore(today);
    bool isWeek(Tx t) => !t.date.isBefore(weekStart);
    bool isMonth(Tx t) => t.date.year == now.year && t.date.month == now.month;

    final byCat = <String, double>{};
    for (final t in store.txs.where((t) => !t.isIncome && isMonth(t))) {
      byCat[t.categoryId] = (byCat[t.categoryId] ?? 0) + t.amount;
    }
    final totalMonth = byCat.values.fold(0.0, (s, v) => s + v);
    final sorted = byCat.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: [
          const Text('الإحصاءات 📊',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          Row(children: [
            _statCard('مصروف النهاردة', store.sumWhere(isToday)),
            const SizedBox(width: 10),
            _statCard('مصروف الأسبوع', store.sumWhere(isWeek)),
            const SizedBox(width: 10),
            _statCard('مصروف الشهر', store.sumWhere(isMonth)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            _statCard('دخل الشهر', store.sumWhere(isMonth, income: true),
                color: kAccent),
            const SizedBox(width: 10),
            _statCard(
                'الباقي الشهر',
                store.sumWhere(isMonth, income: true) -
                    store.sumWhere(isMonth)),
          ]),
          const SizedBox(height: 22),
          const Text('مصروف الشهر حسب التصنيف',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          if (sorted.isEmpty)
            const Text('مفيش مصروفات الشهر ده لسه',
                style: TextStyle(color: kSub))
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
                    child: Text('${fmtMoney(totalMonth)} ج',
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
                final pct = totalMonth == 0 ? 0 : e.value / totalMonth * 100;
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
                title: const Text('الميزانية الشهرية'),
                subtitle: Text(
                    store.monthlyBudget == null
                        ? 'مش محددة'
                        : '${fmtMoney(store.monthlyBudget!)} جنيه',
                    style: const TextStyle(color: kSub)),
                trailing: const Icon(Icons.edit, size: 18),
                onTap: () => _editBudget(context),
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
        text: store.monthlyBudget == null
            ? ''
            : fmtMoney(store.monthlyBudget!).replaceAll(',', ''));
    final result = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: kCard,
        title: const Text('الميزانية الشهرية'),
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
    store.monthlyBudget = (v != null && v > 0) ? v : null;
    await store.save();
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
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('إنت على أحدث إصدار ✅')));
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

    final progress = ValueNotifier<UpdateProgress>(
        UpdateProgress(0, update.expectedSize));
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
          cancelToken: cancelToken,
          onProgress: (p) => progress.value = p);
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
