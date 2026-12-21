// QVAC's browser worker in a real browser, with a real chat model, on the CPU
// when the browser has no WebGPU (as on CI runners):
//
//   dart run qvac:install_web_runtime "$TMPDIR/qvac-web"
//   QVAC_WEB_RUNTIME="$TMPDIR/qvac-web" QVAC_LIVE_MODEL=/path/to/chat.gguf \
//     dart test -p chrome -t live test/live_browser_test.dart
//
// A VM helper (browser_files_hybrid.dart) serves the worker and the model from
// another port with CORS; the page starts the worker from a same-origin blob
// that imports it, since a worker script itself must be same-origin.
@TestOn('browser')
@Tags(['live'])
library;

import 'dart:js_interop';

import 'package:qvac/web.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

void main() {
  test('the browser worker loads a chat model and answers, then stops', () async {
    final files = spawnHybridUri('browser_files_hybrid.dart');
    final setup = await files.stream.first as Map;
    if (setup['skip'] != null) {
      markTestSkipped('${setup['skip']}');
      return;
    }
    final base = setup['base'] as String;
    final blob = web.Blob(
      ['import "$base/worker.browser.mjs";'.toJS].toJS,
      web.BlobPropertyBag(type: 'text/javascript'),
    );
    final script = web.URL.createObjectURL(blob);
    print('WebGPU: ${QvacBrowserWorker.hasWebGpu}');

    var clock = Stopwatch()..start();
    final worker = await QvacBrowserWorker.start(scriptUrl: script, startTimeout: const Duration(minutes: 2));
    print('worker started in ${clock.elapsedMilliseconds} ms');
    final client = QvacClient(worker);
    clock = Stopwatch()..start();
    final id = await client.loadModel(
      modelSrc: '$base/model.gguf',
      modelType: ModelType.llm,
      modelConfig: {'ctxSize': 1024},
    );
    print('model loaded in ${clock.elapsedMilliseconds} ms');

    final reply = StringBuffer();
    Map<String, Object?>? stats;
    await for (final event in client.completion(
      modelId: id,
      history: [const ChatMessage.user('Say hello in five words. /no_think')],
      generationParams: {'predict': 24},
    )) {
      if (event.type == CompletionEventType.contentDelta) reply.write(event.text);
      if (event.type == CompletionEventType.completionStats) stats = event.stats;
    }
    print('reply: ${reply.toString().replaceAll(RegExp(r'<think>\s*</think>'), '').trim()}');
    print('${stats?['generatedTokens']} tokens, ${stats?['tokensPerSecond']} tok/s');
    expect(reply.toString().trim(), isNotEmpty);
    expect(stats?['generatedTokens'], isNotNull);
    await client.unloadModel(id);
    await worker.close();
    web.URL.revokeObjectURL(script);
  }, timeout: const Timeout(Duration(minutes: 15)));
}
