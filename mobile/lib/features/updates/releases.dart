import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

const assetName = 'Spendwise-Release-universal.apk';
final _version = RegExp(r'^v?(\d{1,8})\.(\d{1,8})\.(\d{1,8})$');

int compareVersions(String left, String right) {
  final a = _version.firstMatch(left)!;
  final b = _version.firstMatch(right)!;
  for (var i = 1; i <= 3; i++) {
    final diff = int.parse(a[i]!).compareTo(int.parse(b[i]!));
    if (diff != 0) return diff;
  }
  return 0;
}

class Release {
  const Release(this.tag, this.notes, this.preview, [this.digest = '']);
  final String tag, notes, digest;
  final bool preview;

  static Release? newest(List<dynamic> data) {
    Release? latest;
    for (final item in data) {
      if (item is! Map || item['draft'] != false) continue;
      final tag = item['tag_name'], assets = item['assets'];
      if (tag is! String || !_version.hasMatch(tag) || assets is! List) {
        continue;
      }
      if (!assets.any(
        (a) =>
            a is Map &&
            a['name'] == assetName &&
            a['state'] == 'uploaded' &&
            (a['size'] as int) > 0,
      )) {
        continue;
      }
      if (latest == null || compareVersions(tag, latest.tag) > 0) {
        latest = Release(
          tag,
          (item['body'] as String? ?? '').trim(),
          item['prerelease'] == true,
          assets.firstWhere((a) => a is Map && a['name'] == assetName)['digest']
                  as String? ??
              '',
        );
      }
    }
    return latest;
  }
}

class UpdateService {
  static const channel = MethodChannel('spendwise/updates');
  Future<Map<String, dynamic>> read() async =>
      (await channel.invokeMapMethod<String, dynamic>('read'))!;
  Future<void> save(Map<String, String> values) =>
      channel.invokeMethod<void>('save', values);
  Future<void> open(Release release) async {
    if (!_version.hasMatch(release.tag) ||
        !RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(release.digest)) {
      throw const FormatException('Missing digest');
    }
    final file = File(
      '${(await getTemporaryDirectory()).path}/spendwise-update.apk',
    );
    final client = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 30),
      ),
    );
    try {
      final token = CancelToken();
      await client.download(
        'https://github.com/AdvenAkash/Spendwise/releases/download/${release.tag}/$assetName',
        file.path,
        cancelToken: token,
        onReceiveProgress: (n, total) {
          if (n > 150000000 || total > 150000000) token.cancel();
        },
      );
      final sink = Sha256().newHashSink();
      await for (final chunk in file.openRead()) {
        sink.add(chunk);
      }
      sink.close();
      final hash = await sink.hash();
      final digest = hash.bytes
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      if ('sha256:$digest' != release.digest ||
          await channel.invokeMethod<bool>(
                'verify',
                release.tag.replaceFirst('v', ''),
              ) !=
              true) {
        throw const FormatException('Verification failed');
      }
      await FilePicker.saveFile(
        fileName: assetName,
        mimeType: 'application/vnd.android.package-archive',
        bytes: await file.readAsBytes(),
      );
    } finally {
      client.close(force: true);
      if (await file.exists()) await file.delete();
    }
  }

  Future<Release> fetch() async {
    const limit = Duration(seconds: 6);
    final client = Dio(
      BaseOptions(
        connectTimeout: limit,
        receiveTimeout: limit,
        headers: {
          'User-Agent': 'Spendwise-Android',
          'Accept': 'application/vnd.github+json',
        },
      ),
    );
    try {
      final response = await client
          .get<List<dynamic>>(
            'https://api.github.com/repos/AdvenAkash/Spendwise/releases?per_page=100',
          )
          .timeout(const Duration(seconds: 12));
      return Release.newest(response.data!) ??
          (throw const FormatException('No APK available'));
    } finally {
      client.close(force: true);
    }
  }

  Future<({String installed, Release? update})?> check({
    required bool manual,
    required DateTime now,
  }) async {
    final prefs = await read();
    final installed = prefs['version'] as String;
    final last = DateTime.tryParse(prefs['last'] ?? '');
    if (!manual &&
        last != null &&
        !now.isBefore(last) &&
        now.difference(last) < const Duration(days: 1)) {
      return null;
    }
    final release = await fetch();
    await save({'last': now.toUtc().toIso8601String()});
    final until = DateTime.tryParse(prefs['until'] ?? '');
    if (!manual &&
        (prefs['skip'] == release.tag ||
            (prefs['later'] == release.tag &&
                until != null &&
                now.isBefore(until)))) {
      return null;
    }
    return (
      installed: installed,
      update: compareVersions(release.tag, installed) > 0 ? release : null,
    );
  }
}
