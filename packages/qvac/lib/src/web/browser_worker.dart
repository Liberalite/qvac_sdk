import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../errors.dart';
import '../rpc/frames.dart';
import '../rpc/rpc_client.dart';
import '../transport.dart';

/// The QVAC worker inside this browser tab, from QVAC 0.27.0's browser
/// build: Tether's `worker.browser.mjs` runs as a Dedicated Worker, with the
/// llama.cpp engine as WebAssembly, on WebGPU when the browser has it and on
/// the CPU otherwise. The same `bare-rpc` client as on desktop and phones
/// drives it; its bytes travel over the worker's postMessage channel, one
/// `Uint8Array` per write, as `@qvac/sdk`'s own browser client sends them.
///
/// QVAC's browser build runs chat models only (`ModelType.llm`): load,
/// completion, cancel, batches, the fit check and fine-tuning. Other model
/// types fail with the worker's own error. Models download into the
/// origin's private file system.
///
/// Copy the worker and its engine into the app's `web/` folder once with
/// `dart run qvac:install_web_runtime web/qvac`; [scriptUrl] points there.
class QvacBrowserWorker implements QvacTransport {
  QvacBrowserWorker._(this._worker, RpcClient rpc) : _json = RpcJsonTransport(rpc);

  final web.Worker _worker;
  final RpcJsonTransport _json;

  /// Whether this browser exposes WebGPU (`navigator.gpu`). Without it the
  /// engine runs on the CPU.
  static bool get hasWebGpu => web.window.navigator.has('gpu');

  /// Starts the worker from [scriptUrl] and sends it `__init_config`, as
  /// `@qvac/sdk` does. A script that is missing or fails to load throws a
  /// [QvacWorkerException] (`WORKER_EXITED`).
  static Future<QvacBrowserWorker> start({
    String scriptUrl = 'qvac/worker.browser.mjs',
    Duration startTimeout = const Duration(seconds: 60),
  }) async {
    final worker = web.Worker(scriptUrl.toJS, web.WorkerOptions(type: 'module', name: 'qvac'));
    final rpc = RpcClient((Uint8List frame) => worker.postMessage(Uint8List.fromList(frame).toJS));
    final failed = Completer<Never>();
    worker.onmessage = ((web.MessageEvent event) {
      final data = event.data;
      if (data != null && data.isA<JSUint8Array>()) rpc.receive((data as JSUint8Array).toDart);
    }).toJS;
    worker.onerror = ((web.Event event) {
      event.preventDefault();
      final reason = event.isA<web.ErrorEvent>() && (event as web.ErrorEvent).message.isNotEmpty
          ? event.message
          : 'the QVAC worker script at $scriptUrl did not load';
      if (!failed.isCompleted) {
        failed.completeError(QvacWorkerException.plain('WORKER_EXITED', details: {'reason': reason}));
      }
      rpc.close(RpcException(reason, 'WORKER_EXITED'));
    }).toJS;
    final transport = QvacBrowserWorker._(worker, rpc);
    final Map<String, Object?> reply;
    try {
      reply = await Future.any([
        transport._json.call({
          'type': '__init_config',
          'config': null,
          'runtimeContext': {'runtime': 'browser'},
          'homeDir': '/',
        }),
        failed.future,
      ]).timeout(startTimeout);
    } on TimeoutException {
      worker.terminate();
      throw QvacWorkerException.plain('WORKER_TIMEOUT', details: {'reason': 'did not apply its config in time'});
    } catch (_) {
      worker.terminate();
      rethrow;
    }
    if (reply['success'] != true) {
      worker.terminate();
      throw QvacWorkerException.plain('SET_CONFIG_FAILED', details: reply);
    }
    return transport;
  }

  @override
  Future<Map<String, Object?>> call(Map<String, Object?> payload) => _json.call(payload);

  @override
  Stream<Map<String, Object?>> callStream(Map<String, Object?> payload) => _json.callStream(payload);

  @override
  Stream<Map<String, Object?>> callDuplex(Map<String, Object?> payload, Stream<List<int>> upstream) =>
      _json.callDuplex(payload, upstream);

  @override
  Future<void> close() async {
    await _json.close();
    _worker.terminate();
  }
}

extension on web.Navigator {
  bool has(String name) => (this as JSObject).has(name);
}
