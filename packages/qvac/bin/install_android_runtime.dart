// Installs QVAC's Android runtime for qvac_sdk's Android build: Tether's
// Maven archive for one capability profile (the io.tether:qvac-sdk-android*
// AAR with the worker, its native add-ons and the Kotlin modules they need),
// downloaded from QVAC's GitHub release, checked against the release's
// SHA-256, and unpacked into ~/.qvac_sdk/android/<version> (or [folder]):
//
//   dart run qvac:install_android_runtime [profile] [folder]
//
// profile: llm (the default: chat and embeddings), aio (every capability),
// assistant, speech, vision, media or robotics. Profiles share one folder.
// No model is downloaded. Needs `unzip` (macOS, Linux) or `tar` (Windows).
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:qvac/io.dart';

/// SHA-256 of each archive, from the release's
/// `qvac-sdk-kotlin-0.27.0-SHA256SUMS`, matching the digests GitHub's
/// release API reports (both read 2026-12-17).
const archiveSha256 = {
  'llm': 'ff27e96e72665f23b270cb4522a2d9da4dcd1c000ceb600d2b1f5fea10e165b5',
  'aio': 'ac1f0cc45f58ff393f65d2048cb36063ab66739c853363b9428d829fb0834806',
  'assistant': '304a384ce5f6ae74be739647a5eff3aa288115b0819f735df27c80404e8b98ff',
  'speech': '53daa90b652311eac91a200afcd86372152b1fe53ca695da6ac3e02af0d5dca1',
  'vision': '75df94f4179b3952b06d19e576a09a7d0357340eedd79621b58a73806ac3f0f4',
  'media': 'af6aa129de765272e672ff39e5321bc1993188a464661841f7932584ed78baa2',
  'robotics': '5274fdce39e3ed54e763676959c8731099d84ed05374d95d98fb58a86b356dd1',
};

Future<void> main(List<String> args) async {
  final profile = args.isNotEmpty ? args[0] : 'llm';
  final expected = archiveSha256[profile];
  if (expected == null) {
    stderr.writeln('Unknown profile "$profile". Use one of: ${archiveSha256.keys.join(', ')}.');
    exitCode = 64;
    return;
  }
  final sep = Platform.pathSeparator;
  final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
  final target = Directory(args.length > 1 ? args[1] : '$home$sep.qvac_sdk${sep}android$sep$supportedSdkVersion')
    ..createSync(recursive: true);
  final artifact = profile == 'aio' ? 'qvac-sdk-android' : 'qvac-sdk-android-$profile';
  final aar = File(
    [target.path, 'io', 'tether', artifact, supportedSdkVersion, '$artifact-$supportedSdkVersion.aar'].join(sep),
  );
  if (aar.existsSync()) {
    stdout.writeln('Already installed: ${aar.path}');
    _next(profile, args.length > 1 ? target.path : null);
    return;
  }

  final name = '$artifact-$supportedSdkVersion-maven.zip';
  final url = Uri.parse('https://github.com/tetherto/qvac/releases/download/sdk-v$supportedSdkVersion/$name');
  final tmp = await Directory.systemTemp.createTemp('qvac_android_');
  try {
    final zip = File('${tmp.path}$sep$name');
    stdout.writeln('Downloading $url');
    final client = HttpClient();
    try {
      final response = await (await client.getUrl(url)).close();
      if (response.statusCode != HttpStatus.ok) {
        stderr.writeln('HTTP ${response.statusCode} for $url. Nothing was installed.');
        exitCode = 1;
        return;
      }
      await response.pipe(zip.openWrite());
    } finally {
      client.close();
    }
    final digest = '${await sha256.bind(zip.openRead()).first}';
    if (digest != expected) {
      stderr.writeln('Checksum mismatch for $name: got $digest, expected $expected. Nothing was installed.');
      exitCode = 1;
      return;
    }
    final size = zip.lengthSync();
    final unpack = Platform.isWindows
        ? await Process.run('tar', ['-xf', zip.path, '-C', target.path])
        : await Process.run('unzip', ['-q', '-o', zip.path, '-d', target.path]);
    if (unpack.exitCode != 0 || !aar.existsSync()) {
      stderr.writeln('Unpacking $name failed: ${unpack.stderr}');
      exitCode = 1;
      return;
    }
    stdout.writeln('Ready: $artifact $supportedSdkVersion (${(size / 1e6).toStringAsFixed(1)} MB, SHA-256 checked).');
    _next(profile, args.length > 1 ? target.path : null);
  } finally {
    await tmp.delete(recursive: true);
  }
}

void _next(String profile, String? folder) {
  final lines = [if (profile != 'llm') 'qvacAndroidProfile=$profile', if (folder != null) 'qvacAndroidMaven=$folder'];
  if (lines.isEmpty) return;
  stdout.writeln('Add to your app\'s android/gradle.properties:\n  ${lines.join('\n  ')}');
}
