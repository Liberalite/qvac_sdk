// Copies QVAC's browser worker and its WebAssembly engine into a web app's
// folder, so `QvacBrowserWorker` (package:qvac/web.dart) can start it:
//
//   dart run qvac:install_web_runtime [folder]
//
// folder: web/qvac by default, served next to the app's index.html. The files
// come from the installed runtime (`dart run qvac:install_runtime` first):
// `@qvac/sdk`'s dist/worker.browser.mjs and `@qvac/llm-llamacpp`'s
// prebuilds/web (llama.cpp as WebAssembly, with and without 64-bit memory).
// The worker imports the engine by package name, which only a JavaScript
// bundler resolves; a Dart web app has none, so its two imports are rewritten
// to the copies beside it. Nothing is downloaded.
import 'dart:convert';
import 'dart:io';

import 'package:qvac/io.dart';

const _engines = ['llm-llamacpp-64.mjs', 'llm-llamacpp-64.wasm', 'llm-llamacpp.mjs', 'llm-llamacpp.wasm'];

void main(List<String> args) {
  final target = Directory(args.isNotEmpty ? args.first : 'web/qvac');
  final QvacRuntime runtime;
  try {
    runtime = QvacRuntime.locate();
  } on QvacException catch (e) {
    _fail(e.message);
  }
  final modules = runtime.nodeModulesDir;
  if (modules == null) {
    _fail(
      'The browser files come from the installed runtime, not a bundled folder. '
      'Run dart run qvac:install_runtime first, or set QVAC_SDK_DIR.',
    );
  }
  if (runtime.sdkVersion != supportedSdkVersion) {
    _fail(
      'The installed runtime is QVAC ${runtime.sdkVersion}; this package needs $supportedSdkVersion. '
      'Run dart run qvac:install_runtime.',
    );
  }
  final sep = Platform.pathSeparator;
  final worker = File([modules, '@qvac', 'sdk', 'dist', 'worker.browser.mjs'].join(sep));
  final prebuilds = [modules, '@qvac', 'llm-llamacpp', 'prebuilds', 'web'].join(sep);
  if (!worker.existsSync()) _fail('${worker.path} is missing: QVAC $supportedSdkVersion has no browser worker there.');
  for (final name in _engines) {
    if (!File('$prebuilds$sep$name').existsSync()) _fail('$prebuilds$sep$name is missing.');
  }

  // The two package imports, rewritten to the copies beside the worker.
  var source = worker.readAsStringSync();
  var rewritten = 0;
  for (final name in ['llm-llamacpp-64.mjs', 'llm-llamacpp.mjs']) {
    final from = 'import("@qvac/llm-llamacpp/prebuilds/web/$name")';
    final count = from.allMatches(source).length;
    if (count != 1) _fail('Expected one import of $name in worker.browser.mjs, found $count; this QVAC build differs.');
    source = source.replaceFirst(from, 'import("./$name")');
    rewritten++;
  }
  final leftover = RegExp(r'''import\(\s*["']@''').allMatches(source).length;
  if (leftover != 0) _fail('worker.browser.mjs still imports $leftover package(s) by name; this QVAC build differs.');

  target.createSync(recursive: true);
  File('${target.path}${sep}worker.browser.mjs').writeAsStringSync(source);
  var bytes = utf8.encode(source).length;
  for (final name in _engines) {
    final copy = File('$prebuilds$sep$name').copySync('${target.path}$sep$name');
    bytes += copy.lengthSync();
  }
  stdout.writeln(
    'Ready: QVAC $supportedSdkVersion browser worker in ${target.path} '
    '(${(bytes / 1e6).toStringAsFixed(1)} MB, $rewritten imports pointed at the engine copies).',
  );
  stdout.writeln(
    "Start it with QvacBrowserWorker.start(scriptUrl: 'qvac/worker.browser.mjs') from package:qvac/web.dart.",
  );
}

Never _fail(String message) {
  stderr.writeln(message);
  exit(1);
}
