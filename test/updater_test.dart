import 'package:expense_tracker/updater.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('UpdateProgress', () {
    test('fraction and label with known total', () {
      const p = UpdateProgress(9 * 1024 * 1024, 18 * 1024 * 1024);
      expect(p.fraction, 0.5);
      expect(p.label, contains('50٪'));
      expect(p.label, contains('9.0 من 18.0 ميجا'));
    });

    test('unknown total shows megabytes, no fake percent', () {
      const p = UpdateProgress(3 * 1024 * 1024, null);
      expect(p.fraction, isNull);
      expect(p.label, contains('3.0 ميجا'));
      expect(p.label, isNot(contains('٪')));
    });

    test('fraction clamps at 1', () {
      const p = UpdateProgress(20, 10);
      expect(p.fraction, 1.0);
    });
  });

  group('isCompleteApk', () {
    const zipHeader = [0x50, 0x4B, 0x03, 0x04];
    const size = 18 * 1024 * 1024;

    test('accepts complete APK matching declared and expected size', () {
      expect(
          isCompleteApk(
              receivedBytes: size,
              declaredTotal: size,
              expectedSize: size,
              headerBytes: zipHeader),
          isTrue);
    });

    test('rejects truncated download', () {
      expect(
          isCompleteApk(
              receivedBytes: size - 1,
              declaredTotal: size,
              expectedSize: size,
              headerBytes: zipHeader),
          isFalse);
    });

    test('rejects HTML error page saved as apk', () {
      expect(
          isCompleteApk(
              receivedBytes: size,
              declaredTotal: size,
              expectedSize: null,
              headerBytes: '<htm'.codeUnits),
          isFalse);
    });

    test('rejects tiny file even without declared size', () {
      expect(
          isCompleteApk(
              receivedBytes: 500,
              declaredTotal: null,
              expectedSize: null,
              headerBytes: zipHeader),
          isFalse);
    });
  });
}
