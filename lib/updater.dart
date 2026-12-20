import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// Self-update from GitHub Releases. Owner/repo injected at build time:
/// flutter build apk --dart-define=UPDATE_OWNER=ahmed --dart-define=UPDATE_REPO=samsung-tv-remote
const _owner = String.fromEnvironment('UPDATE_OWNER');
const _repo = String.fromEnvironment('UPDATE_REPO');
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '1.0.0');
const _currentVersion = appVersion;

const _channel = MethodChannel('com.ahmed.expense_tracker/updater');

class UpdateInfo {
  UpdateInfo(this.version, this.apkUrl);
  final String version;
  final String apkUrl;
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

/// Returns update info if a newer GitHub release with an APK asset exists.
Future<UpdateInfo?> checkForUpdate() async {
  if (_owner.isEmpty || _repo.isEmpty) return null;
  final client = HttpClient();
  try {
    final req = await client.getUrl(
        Uri.parse('https://api.github.com/repos/$_owner/$_repo/releases/latest'));
    req.headers.set('Accept', 'application/vnd.github+json');
    req.headers.set('User-Agent', 'samsung-tv-remote');
    final res = await req.close();
    if (res.statusCode != 200) return null;
    final body = await res.transform(utf8.decoder).join();
    final json = jsonDecode(body) as Map<String, dynamic>;
    final tag = (json['tag_name'] as String? ?? '').replaceAll('v', '');
    if (!_isNewer(tag, _currentVersion)) return null;
    for (final asset in (json['assets'] as List? ?? [])) {
      final name = asset['name'] as String? ?? '';
      if (name.endsWith('.apk')) {
        return UpdateInfo(tag, asset['browser_download_url'] as String);
      }
    }
    return null;
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

/// Downloads the APK and opens the Android installer (user confirms once;
/// first time Android asks to allow installs from this app).
Future<void> downloadAndInstall(UpdateInfo update,
    {void Function(double progress)? onProgress}) async {
  final canInstall = await _channel.invokeMethod<bool>('canInstall') ?? false;
  if (!canInstall) {
    await _channel.invokeMethod('openInstallSettings');
    throw Exception('فعّل إذن تثبيت التطبيقات للتطبيق ده من الشاشة اللي فتحت، وبعدين ارجع دوس حدّث تاني.');
  }
  final dir = await _channel.invokeMethod<String>('cacheDir');
  final file = File('$dir/update-${update.version}.apk');
  final client = HttpClient();
  try {
    final req = await client.getUrl(Uri.parse(update.apkUrl));
    final res = await req.close();
    final total = res.contentLength;
    var received = 0;
    final sink = file.openWrite();
    await for (final chunk in res) {
      sink.add(chunk);
      received += chunk.length;
      if (total > 0) onProgress?.call(received / total);
    }
    await sink.close();
  } finally {
    client.close();
  }
  await _channel.invokeMethod('installApk', {'path': file.path});
}
