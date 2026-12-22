import 'package:expense_tracker/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('VoiceTranscriptAccumulator', () {
    test('partial results replace only current session text', () {
      final acc = VoiceTranscriptAccumulator();
      acc.updateCurrent('صرفت خمسين');
      acc.updateCurrent('صرفت خمسين جنيه أكل');
      expect(acc.text, 'صرفت خمسين جنيه أكل');
    });

    test('new session appends instead of replacing old text', () {
      final acc = VoiceTranscriptAccumulator();
      acc.updateCurrent('صرفت 10 جنيه عيش');
      acc.commitCurrent(); // الجلسة انتهت تلقائيًا
      acc.updateCurrent('و15 فول');
      expect(acc.text, 'صرفت 10 جنيه عيش و15 فول');
      acc.commitCurrent();
      acc.updateCurrent('و20 جنيه مواصلات');
      acc.commitCurrent();
      expect(acc.text, 'صرفت 10 جنيه عيش و15 فول و20 جنيه مواصلات');
    });

    test('empty and duplicate segments are ignored', () {
      final acc = VoiceTranscriptAccumulator();
      acc.updateCurrent('   ');
      acc.commitCurrent();
      acc.updateCurrent('خدت 500 جنيه');
      acc.commitCurrent();
      acc.updateCurrent('خدت 500 جنيه');
      acc.commitCurrent();
      expect(acc.text, 'خدت 500 جنيه');
    });

    test('clear resets everything', () {
      final acc = VoiceTranscriptAccumulator();
      acc.updateCurrent('صرفت خمسين أكل');
      acc.commitCurrent();
      acc.updateCurrent('وعشرين مواصلات');
      acc.clear();
      expect(acc.isEmpty, isTrue);
      expect(acc.text, '');
    });

    test('accumulated multi-expense text still splits correctly', () {
      final acc = VoiceTranscriptAccumulator();
      acc.updateCurrent('صرفت ب 10 جنيه عيش');
      acc.commitCurrent();
      acc.updateCurrent('و 15 فول و 20 جنيه مواصلات');
      acc.commitCurrent();
      final parsed = parseVoiceMulti(acc.text, defaultCategories());
      expect(parsed.length, 3);
      expect(parsed.map((e) => e.amount), [10, 15, 20]);
    });
  });
}
// (اختبارات الدمج في ملف منفصل voice_merge_test.dart)
