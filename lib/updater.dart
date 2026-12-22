import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// Self-update from GitHub Releases. Owner/repo injected at build time.
const _owner = String.fromEnvironment('UPDATE_OWNER');
const _repo = String.fromEnvironment('UPDATE_REPO');
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '1.0.0');
const _currentVersion = appVersion;

const _channel = MethodChannel('com.ahmed.expense_tracker/updater');

const _connectTimeout = Duration(seconds: 15);
const _responseTimeout = Duration(seconds: 30);
const _stallTimeout = Duration(seconds: 30);
const _maxAttempts = 3;

class UpdateInfo {
  UpdateInfo(this.version, this.apkUrl, {this.expectedSize});
  final String version;
  final String apkUrl;
  final int? expectedSize;
}

/// Real download progress. [totalBytes] is null/0 when the server does not
/// declare a size; the UI then shows downloaded megabytes instead of a
/// made-up percentage.
class UpdateProgress {
  const UpdateProgress(this.receivedBytes, this.totalBytes, {this.attempt = 1});
  final int receivedBytes;
  final int? totalBytes;
  final int attempt;

  double? get fraction {
    final total = totalBytes;
    if (total == null || total <= 0) return null;
    return (receivedBytes / total).clamp(0.0, 1.0);
  }

  String get label {
    final mb = receivedBytes / (1024 * 1024);
    final f = fraction;
    if (f == null) return 'نزّل ${mb.toStringAsFixed(1)} ميجا لحد دلوقتي';
    final totalMb = totalBytes! / (1024 * 1024);
    return '${(f * 100).round()}٪ — ${mb.toStringAsFixed(1)} من ${totalMb.toStringAsFixed(1)} ميجا';
  }
}

class UpdateException implements Exception {
  UpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

class UpdateCancelled extends UpdateException {
  UpdateCancelled() : super('اتلغى تنزيل التحديث.');
}

/// Lets the UI abort an in-flight download.
class UpdateCancelToken {
  bool _cancelled = false;
  void Function()? _onCancel;
  bool get isCancelled => _cancelled;
  void cancel() {
    _cancelled = true;
    _onCancel?.call();
  }
}

bool _isNewer(String latest, String current) {
  List<int> parse(String v) =>
      v.replaceAll('v', '').split('.').map((e) => int.tryParse(e) ?? 0).toList();
  final a = parse(latest), b = parse(current);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

HttpClient _client() => HttpClient()
  ..connectionTimeout = _connectTimeout
  ..idleTimeout = _stallTimeout
  ..userAgent = 'expense-tracker-updater';

/// Returns update info if a newer release exists, null if already current.
/// Throws [UpdateException] with a clear Arabic message when the check itself
/// fails, so "no update" is never confused with "could not check".
Future<UpdateInfo?> checkForUpdate() async {
  if (_owner.isEmpty || _repo.isEmpty) return null;
  final client = _client();
  try {
    final req = await client
        .getUrl(Uri.parse(
            'https://api.github.com/repos/$_owner/$_repo/releases/latest'))
        .timeout(_responseTimeout);
    req.followRedirects = true;
    req.maxRedirects = 5;
    req.headers.set('Accept', 'application/vnd.github+json');
    final res = await req.close().timeout(_responseTimeout);
    if (res.statusCode != 200) {
      await res.drain<void>().catchError((_) {});
      throw UpdateException(
          'مقدرتش أفحص التحديث دلوقتي (الخادم رد ${res.statusCode}). جرّب تاني بعد شوية.');
    }
    final body =
        await res.transform(utf8.decoder).join().timeout(_responseTimeout);
    final json = jsonDecode(body) as Map<String, dynamic>;
    final tag = (json['tag_name'] as String? ?? '').replaceAll('v', '');
    if (!_isNewer(tag, _currentVersion)) return null;
    for (final asset in (json['assets'] as List? ?? [])) {
      final name = asset['name'] as String? ?? '';
      if (name.endsWith('.apk')) {
        return UpdateInfo(tag, asset['browser_download_url'] as String,
            expectedSize: (asset['size'] as num?)?.toInt());
      }
    }
    throw UpdateException('في تحديث جديد بس ملف التثبيت مش موجود لسه، جرّب بعد شوية.');
  } on UpdateException {
    rethrow;
  } on TimeoutException {
    throw UpdateException('فحص التحديث أخد وقت طويل، اتأكد من النت وجرّب تاني.');
  } catch (_) {
    throw UpdateException('مقدرتش أفحص التحديث، اتأكد من النت وجرّب تاني.');
  } finally {
    client.close(force: true);
  }
}

Future<bool> canInstallUpdates() async =>
    await _channel.invokeMethod<bool>('canInstall') ?? false;

Future<void> openInstallSettings() =>
    _channel.invokeMethod('openInstallSettings');

/// Pure validation used before handing the file to Android's installer.
bool isCompleteApk({
  required int receivedBytes,
  int? declaredTotal,
  int? expectedSize,
  required List<int> headerBytes,
}) {
  if (receivedBytes < 1024 * 1024) return false;
  if (declaredTotal != null && declaredTotal > 0 && receivedBytes != declaredTotal) {
    return false;
  }
  if (expectedSize != null && expectedSize > 0 && receivedBytes != expectedSize) {
    return false;
  }
  // APK is a ZIP archive: must start with PK\x03\x04.
  return headerBytes.length >= 4 &&
      headerBytes[0] == 0x50 &&
      headerBytes[1] == 0x4B &&
      headerBytes[2] == 0x03 &&
      headerBytes[3] == 0x04;
}

/// Downloads the APK (with retries, stall detection and completeness checks)
/// and opens the Android installer. The caller must confirm install
/// permission first; this throws a clear message if it is still missing.
Future<void> downloadAndInstall(
  UpdateInfo update, {
  void Function(UpdateProgress progress)? onProgress,
  UpdateCancelToken? cancelToken,
}) async {
  if (!await canInstallUpdates()) {
    throw UpdateException(
        'لسه إذن تثبيت التطبيقات مش مفعّل لمصروفاتي. فعّله من الإعدادات وبعدين دوس حدّث تاني.');
  }
  final dir = await _channel.invokeMethod<String>('cacheDir');
  final partFile = File('$dir/update-${update.version}.apk.part');
  final file = File('$dir/update-${update.version}.apk');

  Object? lastError;
  for (var attempt = 1; attempt <= _maxAttempts; attempt++) {
    if (cancelToken?.isCancelled ?? false) throw UpdateCancelled();
    try {
      await _downloadOnce(update, partFile,
          attempt: attempt, onProgress: onProgress, cancelToken: cancelToken);
      if (await file.exists()) await file.delete();
      await partFile.rename(file.path);
      await _channel.invokeMethod('installApk', {'path': file.path});
      return;
    } on UpdateCancelled {
      await _deleteQuietly(partFile);
      rethrow;
    } catch (e) {
      lastError = e;
      await _deleteQuietly(partFile);
      if (attempt < _maxAttempts) {
        onProgress?.call(
            UpdateProgress(0, update.expectedSize, attempt: attempt + 1));
        await Future<void>.delayed(Duration(seconds: attempt * 2));
      }
    }
  }
  throw lastError is UpdateException
      ? lastError
      : UpdateException('تنزيل التحديث فشل بعد كذا محاولة، اتأكد من النت وجرّب تاني.');
}

Future<void> _downloadOnce(
  UpdateInfo update,
  File partFile, {
  required int attempt,
  void Function(UpdateProgress progress)? onProgress,
  UpdateCancelToken? cancelToken,
}) async {
  final client = _client();
  cancelToken?._onCancel = () => client.close(force: true);
  IOSink? sink;
  try {
    final req = await client
        .getUrl(Uri.parse(update.apkUrl))
        .timeout(_responseTimeout);
    // GitHub release downloads redirect to signed storage; follow explicitly.
    req.followRedirects = true;
    req.maxRedirects = 5;
    req.headers.set('Accept', 'application/octet-stream');
    final res = await req.close().timeout(_responseTimeout);
    if (res.statusCode != 200) {
      await res.drain<void>().catchError((_) {});
      throw UpdateException(
          'تنزيل التحديث فشل (الخادم رد ${res.statusCode}). جرّب تاني بعد شوية.');
    }
    final declaredTotal = res.contentLength > 0 ? res.contentLength : null;
    final total = declaredTotal ?? update.expectedSize;
    var received = 0;
    var lastReport = DateTime.fromMillisecondsSinceEpoch(0);
    sink = partFile.openWrite();
    onProgress?.call(UpdateProgress(0, total, attempt: attempt));
    // Stream timeout fires if no chunk arrives for _stallTimeout, so a
    // stalled connection errors out (and retries) instead of hanging.
    await for (final chunk in res.timeout(_stallTimeout)) {
      if (cancelToken?.isCancelled ?? false) throw UpdateCancelled();
      sink.add(chunk);
      received += chunk.length;
      final now = DateTime.now();
      if (now.difference(lastReport).inMilliseconds >= 150) {
        lastReport = now;
        onProgress?.call(UpdateProgress(received, total, attempt: attempt));
      }
    }
    await sink.flush();
    await sink.close();
    sink = null;
    onProgress?.call(UpdateProgress(received, total, attempt: attempt));

    final raf = await partFile.open();
    final header = await raf.read(4);
    await raf.close();
    if (!isCompleteApk(
      receivedBytes: received,
      declaredTotal: declaredTotal,
      expectedSize: update.expectedSize,
      headerBytes: header,
    )) {
      throw UpdateException('الملف اللي نزل ناقص أو مش سليم، هنعيد المحاولة.');
    }
  } on TimeoutException {
    throw UpdateException('التنزيل وقف ومفيش بيانات وصلت، اتأكد من النت وجرّب تاني.');
  } on SocketException {
    throw UpdateException('الاتصال انقطع أثناء التنزيل، اتأكد من النت وجرّب تاني.');
  } finally {
    cancelToken?._onCancel = null;
    await sink?.close().catchError((_) {});
    client.close(force: true);
  }
}

Future<void> _deleteQuietly(File f) async {
  try {
    if (await f.exists()) await f.delete();
  } catch (_) {}
}
