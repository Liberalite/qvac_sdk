// Runs on the Dart VM beside test/live_browser_test.dart (spawnHybridUri):
// serves the browser worker folder QVAC_WEB_RUNTIME (from
// `dart run qvac:install_web_runtime`) and the chat model QVAC_LIVE_MODEL at
// /model.gguf, with CORS, on 127.0.0.1. Sends back the base URL, or the
// reason it cannot.
import 'dart:io';

import 'package:stream_channel/stream_channel.dart';

const _types = {'.mjs': 'text/javascript', '.js': 'text/javascript', '.wasm': 'application/wasm'};

Future<void> hybridMain(StreamChannel<Object?> channel, Object? message) async {
  final folder = Platform.environment['QVAC_WEB_RUNTIME'];
  final model = Platform.environment['QVAC_LIVE_MODEL'];
  if (folder == null ||
      model == null ||
      !File('$folder/worker.browser.mjs').existsSync() ||
      !File(model).existsSync()) {
    channel.sink.add({
      'skip': 'set QVAC_WEB_RUNTIME (dart run qvac:install_web_runtime) and QVAC_LIVE_MODEL (a chat .gguf)',
    });
    return;
  }
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final response = request.response
      ..headers.set('Access-Control-Allow-Origin', '*')
      ..headers.set('Cross-Origin-Resource-Policy', 'cross-origin');
    final path = request.uri.path;
    final file = path == '/model.gguf' ? File(model) : File('$folder${path.replaceAll('..', '')}');
    if (!file.existsSync()) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    final dot = path.lastIndexOf('.');
    response.headers
      ..set(HttpHeaders.contentTypeHeader, _types[dot < 0 ? '' : path.substring(dot)] ?? 'application/octet-stream')
      ..contentLength = file.lengthSync();
    await response.addStream(file.openRead());
    await response.close();
  });
  channel.sink.add({'base': 'http://127.0.0.1:${server.port}'});
}
