/// Browser support: the QVAC worker inside this tab, from QVAC 0.27.0's
/// browser build (chat models, WebGPU or the CPU), driven by the same
/// client as everywhere else. Set up an app once with
/// `dart run qvac:install_web_runtime web/qvac`.
library;

export 'qvac.dart';
export 'src/web/browser_worker.dart';
