import 'package:expense_tracker/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('mergeVoiceSegments (إعادة تشغيل الجلسة)', () {
    test('no overlap appends normally', () {
      expect(mergeVoiceSegments('صرفت خمسين أكل', 'وعشرين مواصلات'),
          'صرفت خمسين أكل وعشرين مواصلات');
    });
    test('repeated tail words after restart are not duplicated', () {
      expect(
          mergeVoiceSegments('صرفت خمسين جنيه أكل', 'أكل وعشرين مواصلات'),
          'صرفت خمسين جنيه أكل وعشرين مواصلات');
      expect(mergeVoiceSegments('خدت خمسمية', 'خمسمية جنيه مرتب'),
          'خدت خمسمية جنيه مرتب');
    });
    test('full duplicate segment collapses', () {
      expect(mergeVoiceSegments('خدت 500 جنيه', 'خدت 500 جنيه'),
          'خدت 500 جنيه');
    });
    test('slow speech across many restarts keeps everything', () {
      final acc = VoiceTranscriptAccumulator();
      for (final seg in ['صرفت', 'صرفت خمسين', 'خمسين جنيه', 'جنيه أكل', 'أكل وعشرين مواصلات']) {
        acc.updateCurrent(seg);
        acc.commitCurrent(); // كل جلسة انتهت واتعادت
      }
      expect(acc.text, 'صرفت خمسين جنيه أكل وعشرين مواصلات');
    });
  });
}
