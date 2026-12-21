import 'package:qvac/web.dart';

import 'backend.dart';
import 'connection.dart';

/// This browser tab.
QvacDevice get currentDevice => const QvacDevice.web();

QvacSupport get onDeviceSupport => QvacSupport.check(currentDevice);

String get onDeviceStatus => onDeviceSupport.reason;

bool get onDeviceSupported => onDeviceSupport.onDevice;

/// Where the browser worker is served from, relative to the page: the folder
/// `dart run qvac:install_web_runtime web/qvac` fills in a Flutter web app.
const qvacWebWorkerScript = 'qvac/worker.browser.mjs';

/// Runs QVAC inside this browser tab: QVAC 0.27.0's browser worker, chat
/// models only (llama.cpp as WebAssembly, on WebGPU when the browser has it,
/// else the CPU), started from [qvacWebWorkerScript]. Features other than chat
/// fail with the worker's own plain error. A worker script that is missing
/// throws [QvacWorkerException] (`WORKER_EXITED`): copy it into the app's
/// `web/qvac` folder once with `dart run qvac:install_web_runtime web/qvac`.
///
/// It never switches to a QVAC server: that route is only ever the app's
/// explicit choice ([connectQvacServer]).
Future<OnDeviceConnection> connectQvac({
  bool allowUntested = false,
  void Function(String line)? onOutput,
  QvacDevice? device,
}) async {
  final support = QvacSupport.check(device ?? currentDevice);
  if (!support.allows(allowUntested: allowUntested)) throw QvacNotSupportedException(support);
  final worker = await QvacBrowserWorker.start(scriptUrl: qvacWebWorkerScript);
  return OnDeviceConnection(
    QvacClient(worker),
    support: support,
    description:
        'In this browser tab: QVAC worker, chat models'
        '${QvacBrowserWorker.hasWebGpu ? ', on WebGPU' : ', on the CPU'}',
  );
}

Future<QvacChatBackend> startOnDevice({void Function(String line)? onOutput, bool allowUntested = false}) async =>
    (await connectQvac(allowUntested: allowUntested, onOutput: onOutput)).chatBackend(ownsConnection: true);
