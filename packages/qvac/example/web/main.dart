// Chat with a local model inside the browser tab, through QVAC 0.27.0's
// browser worker (WebGPU, or the CPU), from Dart.
//
//   cd packages/qvac
//   dart run qvac:install_web_runtime example/web/qvac
//   dart compile js example/web/main.dart -o example/web/main.dart.js
//   cp ~/.qvac/models/<hash>_Qwen3-0.6B-Q4_0.gguf example/web/model.gguf
//   python3 -m http.server 8790 --bind 127.0.0.1 --directory example/web
//
// Then open http://127.0.0.1:8790, type model.gguf, press Load, then Ask.
import 'dart:js_interop';

import 'package:qvac/web.dart';
import 'package:web/web.dart' as web;

final _out = web.document.querySelector('#out')!;
void _say(String line) => _out.textContent = '${_out.textContent}$line\n';

Future<void> main() async {
  _say('WebGPU: ${QvacBrowserWorker.hasWebGpu ? 'yes' : 'no, the engine runs on the CPU'}');
  final clock = Stopwatch()..start();
  final worker = await QvacBrowserWorker.start(scriptUrl: 'qvac/worker.browser.mjs');
  final client = QvacClient(worker);
  _say('QVAC worker started in ${clock.elapsedMilliseconds} ms');
  String? modelId;

  web.document.querySelector('#load')!.onClick.listen((_) async {
    final input = web.document.querySelector('#model')! as web.HTMLInputElement;
    final url = Uri.base.resolve(input.value).toString();
    final watch = Stopwatch()..start();
    try {
      modelId = await client.loadModel(modelSrc: url, modelType: ModelType.llm, modelConfig: {'ctxSize': 2048});
      _say('loaded ${input.value} in ${watch.elapsedMilliseconds} ms');
    } on QvacException catch (e) {
      _say(e.message);
    }
  });

  web.document.querySelector('#ask')!.onClick.listen((_) async {
    final id = modelId;
    if (id == null) return _say('Load a model first.');
    final prompt = (web.document.querySelector('#prompt')! as web.HTMLInputElement).value;
    final reply = StringBuffer();
    await for (final event in client.completion(modelId: id, history: [ChatMessage.user(prompt)])) {
      switch (event.type) {
        case CompletionEventType.contentDelta:
          reply.write(event.text);
        case CompletionEventType.completionStats:
          final s = event.stats ?? const {};
          _say(reply.toString().trim());
          _say('${s['generatedTokens']} tokens, ${(s['tokensPerSecond'] as num?)?.toStringAsFixed(1)} tok/s');
        default:
          break;
      }
    }
  });
  web.window.addEventListener(
    'pagehide',
    ((web.Event _) {
      worker.close();
    }).toJS,
  );
}
