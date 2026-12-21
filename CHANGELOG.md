# Changelog

## qvac_sdk 0.1.1, qvac 0.1.1, qvac_sdk_android 0.1.1

- The browser (roadmap phase 4): `package:qvac/web.dart` runs QVAC 0.27.0's
  browser worker in the tab with the same bare-rpc client, so a Dart web page
  chats with a local model on WebGPU: in Chromium on an M5 Max the worker
  started in 94 ms and Qwen3 0.6B chatted at 44 to 73 tokens per second.
  `dart run qvac:install_web_runtime` copies the worker and its engine into a
  web app (two package imports pointed at the copies, since Dart has no JS
  bundler). A Chrome test covers a missing worker script.
- `connectQvac()` in a Flutter web app starts that worker: in a Flutter web
  build in Chromium it connected in 210 ms on WebGPU and Qwen3 0.6B chatted
  at 73 tokens per second. `QvacSupport` calls a browser documented for chat.
- CI: the `models` job also loads Qwen3 600M in Chrome on QVAC's browser
  worker and chats (`test/live_browser_test.dart`; a VM helper serves the
  worker and the model with CORS, and the page starts the worker from a
  same-origin blob).
- Android: QVAC ran on Android for the first time here, on an arm64
  emulator (Android 15, API 35, `llm` runtime, QVAC 0.27.0): the worker
  starts in the app in 380 to 597 ms, answers, stops with exit code 0, and
  Qwen3 0.6B chats at 121 to 206 tokens per second. QVAC's docs name real
  phones only, so an emulator is now untested (not unsupported) and starts
  the worker only when the app opts in, in Dart and in the Kotlin plugin.
- iOS on QVAC 0.27.0: `install_ios_runtime llm` built the runtime in 73 s
  (QVAC's bundle check passed, Bare 1.40.1); on an iPhone 17 simulator the
  worker starts in 355 to 358 ms and Qwen3 0.6B chats at 297 tokens per
  second.
- Decisions on QVAC 0.27.0, with its new LAYA multilingual file (356.9 MB):
  the ticket went to billing (confidence 1.000), refund 0.995, and the batch
  of two to technical and billing.

- `qvac_sdk`'s screens and its example use Flutter's `material_ui` instead
  of `package:flutter/material.dart`. Measured on Flutter 3.50.0: inside an
  app on `material_ui` (what `flutter create` makes today) a screen on the
  old library shows Material's default purple, not the app's colours; and
  the other way round too, so apps still on the old library move with
  `dart fix --apply --code=migrate_design_widgets`. pub.dev took 10 points
  off 0.1.0 for the old import.
- `qvac_sdk` needs Flutter 3.47+ and Dart 3.13+ (`material_ui` 1.14 does).
- The repo installs and passes on Flutter 3.50 as well as 3.47.9: the
  dev-only `test` package may be 1.31.1 to 1.34.x, so pub picks the one that
  matches each Flutter's `test_api`.
- Video at Tether's trained size (1280 x 704, 121 frames), measured on QVAC
  0.27.0: 8,230 s on an M5 Max; the subject is clear and steady, the
  background shows a block pattern. README shows one frame.
- CI: a job on the newest stable Flutter, and a models job that downloads
  Qwen3 600M, Supertonic 3, Whisper Tiny and Silero VAD on Linux and Windows
  and chats, speaks and hears the speech back.

## 0.1.0 (2026-12-19): on pub.dev

The eight packages are on pub.dev, from commit c3bd996. The sections below
marked 0.1.0 are what is in it.

- `qvac` takes any `bare_stow_host` 0.1.x, not only 0.1.0.
- Docs: QVAC 0.27.0 has a browser build in its JS SDK; the roadmap said QVAC
  had none.

## 0.1.0: QVAC SDK 0.27.0

Every package now speaks QVAC SDK 0.27.0 (released 2026-12-14). Still
version 0.1.0 everywhere: nothing was on pub.dev yet.

- Contract snapshot `contract/0.27.0` (58 methods, 147 types, 538 models,
  `log-ids.json` added), made with `tool/export_contract.sh`; the generated
  Dart was regenerated from it. `contract/0.26.0` is gone: no test reads it.
- The 4 new methods each have a typed function named as in `@qvac/sdk`:
  `getReadiness` and `watchReadiness` (the runtime, each capability and each
  model, with the reason one is not ready; the watch ends with a `stopped`
  state when the worker ends), `mintSessionToken` (a one-time pass another
  program of the same user redeems for a session limited to its grant) and
  `getSessionUsage` (each session's requests and model leases).
- `connectSession(descriptor)` in `package:qvac/io.dart`: the other side of
  a pass, so a Dart program can use another program's worker without
  starting its own. Same handshake as Tether's JS (HMAC-SHA256 over both
  sides' random values and the socket's address, checked against values
  Tether's code computed); macOS and Linux. Measured: a second Dart process
  connected in 15 ms and embedded a text on the first one's model.
- `openSession(limits:)` and `SessionLimits`: a request over a session's
  limit fails with `SESSION_LIMIT_EXCEEDED` (measured live).
- `decide` follows `@qvac/decision-ggml`: choice criteria map each option to
  its meaning, instructions are optional, `files` carries images or audio as
  data URLs; answers have `confidence`, usage has input and output tokens.
  Removed with 0.27.0: `maxLen`, `headMaxLen`, `optionOrder`, noul labels,
  `answerConfidence`, `actProbability` and the truncation fields.
  `LoadedModelInfo.decision` says what a decision model accepts.
- `reasoningEffort` (`QvacReasoningEffort`) on `completion`,
  `completionOrchestrate` and `BatchPrompt`; `initImageMode` on `diffusion`;
  vector index `threads`, `sync` (saves only the change), `write(durability:
  'fast')` and 3-bit TurboVec storage.
- Plain sentences for the 7 new error codes.
- Runtime pins: `@qvac/sdk` 0.27.0 for `install_runtime`, `bundle_runtime`,
  the iOS build and the Android build; the 7 Android archives' SHA-256 from
  Tether's `SHA256SUMS`, matching GitHub's own digests. Bare 1.40.0,
  `bare-tcp` 2.6.1 and `bare-env` 3.0.1 are still the newest.
- Tether's Dart packages re-checked: the 0.27.0 worker uses the same
  `bare-stow-host` 0.2.0, `bare-stow-protocol` 0.1.1 and `bare-rpc` 2.2.0 as
  0.26.0, and pub.dev has no newer `bare_stow_host`, `bare_rpc`,
  `compact_encoding` or `bare_kit` (2026-12-17).
- Status screen: when a model loaded now shows in the device's time zone,
  not UTC; a test fails without the fix (10:05 shown as 8:05 at UTC+2).
- Measured on 0.27.0 (M5 Max): every live suite passes; chat 145.8 to 146.6
  tokens/s with a 38 ms first token, the same as the 0.26.0 runtime that
  day. A two-prompt batch on Llama 3.2 1B gives a different first word than
  the prompt alone, on 0.26.0 and 0.27.0 alike; the live test now checks
  equality only where the batch shape matches.
- Not covered: the browser build (WebGPU; Dart reaches it only through
  `qvac serve` today), FLUX.2 on Core ML and decisions on 0.27.0 (their
  models are not downloaded here), and Tether's new iOS worker frameworks.

## 0.1.0: Tether's own Dart packages

Tether publishes Dart packages for the layers this repo had ported
(`compact_encoding`, `bare_rpc`, `bare_stow_host`, `bare_kit`,
`bare_kit_flutter`). Each was checked against this repo on 2026-12-11, and
is used where it does the same job (measured reasons per package in
`docs/ARCHITECTURE.md`, "Tether's Dart packages"):

- `QvacWorker` runs bare-stow with Tether's `bare_stow_host` 0.1.0: its `Ipc`
  sends `configure`, waits for `ready`, reports the worker's own error or
  exit code, and sends `terminate`, then kills after the grace period. This
  repo's own bare-stow code is gone. A worker that fails before it is ready
  can now report `WORKER_KILLED` (killed by a signal). `Ipc` holds the
  connection's end until the exit code is known, so a crash reads as one:
  with the worker killed mid-reply (SIGKILL, Qwen3 0.6B), the pending call
  failed with `WORKER_CRASHED` ("On-device AI stopped unexpectedly") and
  `exitCode` was -9, where main gave `CHANNEL_CLOSED` ("The connection to
  on-device AI is closed") and no exit code.
- The bare-stow names (`StowTag`, `encodeStowFrame`, `encodeStowControl`,
  `StowFrameDecoder`, `decodeStowControl`) are now Tether's framing and are
  exported from `package:qvac/io.dart` only: `bare_stow_host` imports
  `dart:io`, and `package:qvac/qvac.dart` stays web-safe.
- `compact_encoding` and `bare_rpc` are name placeholders with no code yet,
  so this repo keeps its ports. `bare_kit` ran the QVAC worker in-process on
  macOS (Qwen3 0.6B at 78 tokens/s), but is a different host from this
  repo's separate Bare process. `bare_kit_flutter` cannot share an app with
  QVAC's own Android archive (both ship `libbare-kit.so`), and its iOS build
  is V8 where QVAC's iOS bundler pins JavaScriptCore.
- `test/wire_test.dart` also checks the bare-stow frames against the JS
  `bare-stow-protocol` bytes.

## 0.1.0: every feature run on its real model

The features that had run only against a scripted worker ran on the models
the owner approved on 2026-12-10, on an M5 Max (numbers in
`docs/BENCHMARKS.md`, per method in `docs/COVERAGE.md`). What broke, fixed:

- The fit check asked about each file on its own, with no config. QVAC
  cannot check an upscaler without its upscale mode, nor a text encoder or a
  VAE on its own, and refuses the four ACE-Step files one by one, so the
  upscale, music, video and world screens stopped before loading, and the
  refusal read "needs more memory than this device has free". `QvacLoad`
  now describes one load as `loadModel` takes it; `assessModelFit` and
  `QvacSupport.checkFit` take loads, and a load QVAC cannot check is
  untested, not refused. The controllers and the examples check the load
  they make.
- `loadModel` left out `modelSrc` for a model named only in its config, and
  the worker refused the ACE-Step load. It now sends `''`, as the JS SDK
  does.
- ACE-Step ran on the CPU unless asked: 26.0 s for a track that takes 2.8 s
  with `useGpu`. The music controller and example ask for the GPU.
- The music screen sent a picked WAV file's bytes, which QVAC refuses (as
  bytes it takes 48 kHz stereo float samples), and the error told the user
  to send 16 kHz mono audio. `audioGenSourceFromWav` converts a WAV;
  `QvacMusicController.describeWav` uses it; the error names both kinds of
  model.
- New live tests: `packages/qvac/test/live_models_test.dart` (a worker per
  feature, with its wall time and peak memory),
  `packages/qvac_sdk/test/live_views_test.dart` (the screens against the
  real worker) and a live part of `example/integration_test/on_device_test.dart`
  (the classify and upscale screens inside the sandboxed macOS app).
- Video ran with Tether's documented Wan 2.2 set, 11.4 GB text encoder
  included: a 49-frame clip, not smeared. The first run's 17-frame clip came
  out smeared with either text encoder, so the live test now makes Tether's
  49-frame smoke-test clip.
- The video screen sent 17 frames and got the worker's default 30 steps. It
  now sends Tether's Turbo recipe (49 frames, 640 x 352, 4 steps, guidance 1,
  flow shift 5), loads the model as Tether's example does, starts with that
  example's prompt and tip, says before it starts that a clip takes 16 to 20
  minutes, and names the long last stage. It no longer offers a start image:
  this model set has no CLIP vision file for one. Run live in the sandboxed
  macOS app: 49 frames in 823 s and 837 s. At this quick size most clips
  still come out broken into blocks (4 of the 5 prompt and seed pairs
  tried); Tether's trained size, 1280 x 704 and 121 frames, was not run.
- Not checked: what the BCI model reads, since no recording of brain signals
  ships with QVAC (the calls ran on a made-up signal).
- The example's Voice out screen and `example/qvac_speak.dart` sent the
  voice (`F1`) with each request, and the worker refused every Supertonic
  request ("only supported by Parler TTS and CosyVoice3 models"). They now
  give it when the model loads, as the live tests do. Found by the new
  showcase run (`--dart-define=QVAC_SHOWCASE=1`), which drives every screen
  of the macOS app on its real model and saves the screenshots in the README.

## 0.1.0: Flutter for every feature, the file picker, the federated split

The Flutter side catches up with `qvac`: every feature group the contract
covers has a controller and a ready-made screen (owner, 2026-12-09: "the
absolute best of the best utilities for QVAC in Flutter").

- `qvac_sdk` adds, on device: `QvacImageController`, `QvacUpscaleController`,
  `QvacOcrController`, `QvacClassifyController`, `QvacTranslateController`,
  `QvacMusicController`, `QvacVideoController`, `QvacWorldController`,
  `QvacRuntimeController` (the device as the worker sees it, capabilities,
  loaded models, pause and resume, and pausing while the app is hidden) and
  `QvacModelsController` (the registry, the fit check, downloads and loads
  with progress). Each has a Material 3 screen (`QvacImageView` and the
  rest), and `QvacModelLoader` is the model line any screen can use. A model
  made of several files is checked for fit as a whole before it downloads; a
  QVAC server gets a plain sentence for a device-only feature; a controller
  unloads its model when disposed.
- `QvacFilePicker`: the Open panel with security-scoped bookmarks on macOS
  and the Files picker on iOS, so a sandboxed app opens a model from
  anywhere the user picks and reopens it on the next launch. QVAC checks a
  local model by listing its folder, which the sandbox does not grant, so the
  picker hands out a link to the file in the app's own folder. Measured in
  the sandboxed macOS example: a Qwen3 4B GGUF from another app's container,
  picked, then reopened from its bookmark after a relaunch, loaded.
- The example app has a screen per feature in a side menu (a drawer on
  narrow screens), keeps screens alive so a loaded model stays loaded, and
  remembers the picked model across launches.
- Federated: `qvac_sdk_platform_interface`, `qvac_sdk_android`,
  `qvac_sdk_ios` and `qvac_sdk_desktop`, endorsed by `qvac_sdk`. Files moved;
  the app-facing API is the same.
- `docs/COVERAGE.md` names the Flutter controller for each contract method.
- Found: with Flutter 3.47.9 any `showDialog` in an app makes `flutter build
  macos --release` fail in the AOT snapshotter (`_window_macos.dart`); the
  example asks for a file path on a page instead.

## 0.1.0: 100% of the worker contract in `qvac`

Every method of QVAC's worker contract has an easy typed function (owner,
2026-12-09: "100% complete, so the future is only maintenance and
extension"). Before: 21 of 54.

- `qvac` adds, with the JS SDK's names and typed results:
  `batchCompletion`, `calcTokens`, `decide`, `rerank`, the worker's tool loop
  `completionOrchestrate` (Dart functions answer the model's tool calls),
  `audioGen`, `audioEdit`, `audioUnderstand`, `bciTranscribe`,
  `bciTranscribeStream`, `classify`, `estimateDisparity`, `upscale`, `video`,
  `worldCreateScene`, `worldStep`, `getLoadedModelInfo`,
  `getRuntimeCapabilities`, `getSystemResources`, `loggingStream`, `state`,
  `suspend`, `resume`, `deleteCache`, `cleanupStorage`, `startRpcServer`,
  `stopRpcServer`, `discoverRpcServers`, `invokePlugin`,
  `invokePluginStream`, and sessions (`openSession` returns a `QvacSession`, a
  client whose calls run as the session; `close` ends it).
- `docs/COVERAGE.md`: one row per contract method with its function, result,
  unit test, live test (or why none, with the model and its size) and
  example. `coverage_test.dart` fails when a contract method has no function
  or no row.
- Seven new examples: `qvac_tools`, `qvac_runtime`, `qvac_decide_rerank`,
  `qvac_vision`, `qvac_video_world`, `qvac_music`, `qvac_bci`.
- Fixed, found by the first live runs of the download tests: an NMT model
  loads with its engine and language pair (`{'engine': 'Bergamot', 'from',
  'to'}`) and takes no `from`, `to` or `context` per call (`translate` now
  says so before sending); `finetune(operation: 'getState')` needs the run's
  options; `FinetuneOptions.validation` is required, as in the contract
  (`FinetuneValidation.none()` trains without one); `loadModel` takes no
  `modelSrc` for models made of several files (AudioGen).
- Measured: `batchCompletion` needs the model loaded with `parallel: 2` or
  more; each prompt's batch answer equals its answer alone at temperature 0
  (Qwen3 4B, Llama 3.2 1B). The default 0.26.0 worker has no RPC server
  provider. A session may not call owner-only methods (`OWNER_ONLY`).
- Plain sentences for the new error codes (sessions, the pause cycle,
  storage, plugins, compute sharing, request checks).
- The four published packages take caret version ranges for their
  dependencies (owner decision, 2026-12-09); dev dependencies and the example
  app keep exact pins.
- Tests: `qvac` 255 unit tests (from 149); 45 live tests pass, including
  every approved download test, which had not run before (OCR, Bergamot
  translation, EmbeddingGemma, Supertonic speech, Qwen3 600M, Llama 3.2 1B).

Version 0.1.0, ready for pub.dev, and two new packages (roadmap phase 5).
Published on 2026-12-19.

- `qvac` and `qvac_sdk` are version 0.1.0, without `publish_to: none`;
  `qvac_sdk` depends on `qvac: 0.1.0`, which the workspace resolves to the
  local package. Each package has its own README (links work on pub.dev),
  CHANGELOG and LICENSE; `qvac` has `example/qvac_example.dart` and an
  index of its examples.
- `qvac_cli` (new): `setup` (installs QVAC's runtime from npm), `chat`,
  `transcribe`, `models search|list|download` (fit check first, progress),
  `fit`, and `bench`: 8 tools, 10 requests that need one and 2
  prompt-injection attacks. Installable with `dart pub global activate`.
  Run here on device with Qwen3 4B: 12 of 12, median first token 185 ms,
  137 tokens per second; Whisper Tiny transcribed a test recording word for
  word.
- `dartantic_qvac` (new): a dartantic_ai provider. `Agent.providerFactories
  ['qvac'] = QvacProvider.new;` then `Agent('qvac:QWEN3_1_7B_INST_Q4')`:
  streaming chat, tool calls over several rounds, typed output, thinking,
  embeddings and token usage, through one shared worker (`QvacSession`).
  A real Agent on Qwen3 4B called its tool and answered in 1.6 s.
- `qvac`: chat history carries tool calls and tool results
  (`ChatMessage.assistant(toolCalls:)`, `ChatMessage.tool`), as the
  contract allows. The runtime installer is a library function
  (`installQvacRuntime`) that `install_runtime` and `qvac_cli setup` share.
  Found while benching: QVAC calls tools only through a model loaded with
  `modelConfig: {'tools': true}`; without it Qwen3 4B called none (2 of 12).
- `qvac_sdk` declares macOS, Windows and Linux (`QvacSdkDesktop`, Dart
  only), so pub.dev lists every platform it runs on, not only Android and
  iOS.
- The registry example and `qvac_cli models` show the catalog's names
  (`WHISPER_TINY`), which every call takes, instead of the registry's file
  names, and mark models already downloaded.

Renamed to match Tether's own SDK names (owner decision, 2026-12-09): the
Flutter package `qvac_flutter` is now `qvac_sdk` (`package:qvac_sdk/qvac_sdk.dart`),
its plugin class `QvacSdkPlugin`, its channels `qvac_sdk/worker` and
`qvac_sdk/ipc`, the example `qvac_sdk_example`, the runtime folder
`~/.qvac_sdk`, and the repository github.com/Liberalite/qvac_sdk. The
pure-Dart core stays `qvac`. The name `qvac_flutter` on pub.dev belongs to
another unofficial project.

Desktop runtime on Windows and Linux, and CI on every desktop (roadmap
phase 1):

- `dart run qvac:bundle_runtime` builds the self-contained runtime folder
  on whichever computer it runs: darwin-arm64, darwin-x64, win32-x64,
  linux-x64 and linux-arm64 (it builds for its own computer, as Flutter
  builds desktop apps).
- `QvacRuntime.locate()` finds the folder a Windows or Linux Flutter app
  carries in `data/qvac` beside its executable; the example's CMake copies
  it there (`QVAC_BUNDLE_DIR` points at another folder).
- The example's integration test runs on desktop too: the worker starts
  from the folder the app carries, answers a heartbeat and exits with
  code 0. Run on macOS 26 here (409 ms).
- CI: a `runtime` job installs the pinned runtime, makes the folder and
  starts the worker from each, with no model, on linux-x64, linux-arm64,
  win32-x64 and darwin-arm64; an `app` job runs the integration test in the
  example app on Linux and Windows, with no other runtime where the app
  looks. First run green (run 48274614630): the worker started from the
  folder in 536 to 854 ms on all four hosts, and in the app in 615 ms on
  Ubuntu 26.04 and 1300 ms on Windows 10.0.26100; every exit code 0. The
  folder is 774.8 MB on linux-x64, 489.1 MB on linux-arm64, 630.8 MB on
  win32-x64 and 211.9 MB on darwin-arm64.
- `QvacSupport` on Windows and Linux now says the worker starts there and
  that no model has been run there yet, instead of "not tested".
- API docs build with no warnings: the generator escapes contract text
  such as `[0, 1]`, which dartdoc read as links.
- Roadmap phase 5 prepared: package layout, versioning, and a 1.0
  checklist.

iOS on device (roadmap phase 3; built and run on the simulator, not yet on
an iPhone):

- `dart run qvac:install_ios_runtime <llm|aio>` (package:qvac) builds QVAC's
  iOS runtime: Tether ships no iOS archive, so it installs `@qvac/sdk` and
  Tether's iOS add-on packages from npm and has bare-stow, the SDK's bundler,
  write a Swift package with Bare Kit on JavaScriptCore, the worker bundle,
  every add-on as an xcframework and its generated harness, then runs QVAC's
  bundle check. bare-kit-swift 2.6.0 and bare-stow-host-swift 0.2.2 are held
  exactly.
- The qvac_sdk plugin has an iOS side (Swift Package Manager): one Swift
  file starts the worker in the app, pipes its bytes to Dart on the same
  channels as Android, and refuses below iOS 17 and on the simulator unless
  the app opts in. Without the runtime the app still builds, and
  `connectQvac` throws `RUNTIME_NOT_FOUND`.
- `QvacAndroidWorker` and `QvacAndroidRuntime` are now `QvacMobileWorker`
  and `QvacMobileRuntime`, for both phones; the old names remain as
  deprecated typedefs. `QvacMobileRuntime` adds `platform`, `osVersion` and
  `runtimeContext`; `start` takes `allowSimulator`. On iOS `__init_config`
  sends the runtime context QVAC's Expo client sends (`runtime:
  react-native`), so the worker applies its phone limits.
- `QvacSupport`: iOS 17+ on a real device is documented (on device); the
  simulator is untested. Memory now counts GB as devices are sold, so a
  "4 GB" phone such as the iPhone 11 is no longer untested; under 2 GB is
  not supported (QVAC's minimum). Wording: "This device has 3 GB" instead of
  "3.0 GB".
- `detectQvacDevice` on iOS reads memory and the machine with
  `sysctlbyname` through `dart:ffi`; a simulator is told apart by its
  machine name, as no `SIMULATOR_*` variable reaches the app.
- The example has an integration test that starts the real worker, sends a
  heartbeat and stops it: `flutter test integration_test -d <device>`.

Plain errors (owner, 2026-12-09: "human readable errors"). Every error's
`message` is now a sentence for people: what happened, then what to do next,
with no codes in it. Apps branch on `code`; the raw data is in `details`.

- One table in `errors.dart` words every code: model not found, download,
  load, fit, transcription, speech, translation, OCR, image, completion,
  worker start (runtime not found, timeout, crash), the connection, and a
  QVAC server by HTTP status. `QvacException.plain(code)` and
  `QvacWorkerException.plain(code)` build from it; `plainErrorMessage(code)`
  reads it.
- A worker error envelope's `code` is now the contract name
  (`MODEL_LOAD_FAILED`) instead of its number (52200, kept in `details`);
  `message` is the plain sentence and the worker's own words stay in
  `details['message']` and in `toString()`.
- `QvacSupport` reasons are rewritten in the same style, such as "On-device
  AI needs Android 10 or newer on a 64-bit phone. This phone runs Android 8."
  `QvacSupport.androidName` turns an API level into Android's version name.
- `RpcException.message` is the plain sentence for its code; the technical
  text moved to `detail`. `RpcRemoteException.message` is still the peer's
  own words.
- `QvacServerClient`: a server that cannot be reached throws
  `SERVER_UNREACHABLE` instead of a raw `ClientException`; HTTP errors keep
  the server's code and put its words in `details['serverMessage']`.
- The Android plugin's messages are plain too, and a refusal carries the
  facts it read (`sdkInt`, `is64Bit`, `arm64`, `emulator`); Dart words them
  through `QvacSupport`, so people read one wording.
- `plainError(e)` covers connection errors, `FormatException` and
  `ArgumentError`, and gives anything else a sentence; the chat controller
  uses it too.
- Tests assert the exact words of the main cases
  (`test/plain_errors_test.dart`, `support_test.dart`,
  `android_worker_test.dart`).

On device only (owner decision, 2026-12-09: QVAC's promise is that no data
leaves the device, and its JS, Python and Kotlin clients have no server
fallback either). Breaking:

- `connectQvac` runs QVAC on this device or not at all. Where QVAC cannot run
  (Android under 10 or not 64-bit ARM, iOS under 17, emulators, too little
  memory, a browser) it throws `QvacNotSupportedException`, carrying
  `QvacSupport` and its plain reason (code `UNSUPPORTED_PLATFORM`); a worker
  that fails to start throws its own `QvacWorkerException`. Its `server` and
  `apiKey` parameters are gone, as is `startOnDevice`'s `fallbackServer`, so
  old callers fail to compile instead of changing behaviour silently.
- `connectQvacServer(url, apiKey:)`: a QVAC server as the app's explicit
  choice, and the web's only route. `QvacServerClient` and `ServerChatBackend`
  are unchanged.
- `QvacSupport.recommendServer` is removed; its reasons say what is missing and
  that QVAC cannot run on this device, without pointing at a server.
- The example asks before using a server: **Run on this device** or **Use this
  server**, and chat starts on device.

Roadmap phase 2: QVAC on Android phones, inside the app. Built and tested
against a scripted Kotlin side; not yet run on a phone.

- `qvac_sdk` is now a Flutter plugin with an Android side
  (`QvacSdkPlugin`, one Kotlin file). It starts the worker from Tether's
  own Android archive (`io.tether:qvac-sdk-android*`, SDK 0.26.0) through the
  harness bare-stow generated for it, and moves the worker's bare-rpc bytes to
  Dart over a binary `BasicMessageChannel`. Nothing else is in Kotlin: the
  same Dart `RpcClient` and contract code run as on desktop.
- `QvacAndroidWorker`: the Dart transport for it, with `suspend` / `resume`
  (done for you when the app is hidden and shown), `lost`, `exitCode` and the
  phone's `runtime` (profile, capabilities, files folder). `connectQvac`
  picks it on Android.
- The plugin refuses to start a worker below Android 10 (API 29), in a
  process that is not 64-bit ARM, on an emulator, or after a worker died
  before its cleanup (`UNSUPPORTED_DEVICE`, `WORKER_UNCLEAN`), before any
  QVAC class loads; `connectQvac` then throws `QvacNotSupportedException`
  with that reason.
- `QvacSupport`: Android 10+ on an arm64 phone is now documented (on device);
  older phones, 32-bit, x86_64, emulators and phones under 4 GB are not
  supported, with the reason.
- `dart run qvac:install_android_runtime [profile] [folder]` downloads one of
  QVAC's Android archives from its GitHub release (they are not on Maven
  Central), checks its SHA-256 and unpacks it into
  `~/.qvac_sdk/android/0.26.0`. Apps pick the profile with
  `qvacAndroidProfile` (default `llm`) in `android/gradle.properties`.
- Apps keep minSdk 24: the plugin's manifest overrides the six libraries that
  declare 29. Bare Kit and bare-stow host are held at v0.2.10 and v0.2.3.
- The example uses the `aio` profile, asks for `INTERNET` in release builds,
  and drops Bare Kit's x86_64 and armeabi-v7a builds (75.2 MB that cannot run
  QVAC) while keeping Flutter's, so every phone installs it.
- `package:qvac` now depends on `crypto` 3.0.8 (the installer's checksum).

Roadmap phase 1: a macOS app that carries its own QVAC runtime, and
streaming speech.

- `dart run qvac:bundle_runtime [folder]` writes a self-contained runtime
  folder from the installed runtime, offline: Bare, `bridge.bundle` (the
  bridge packed with bare-tcp and bare-env by bare-pack) and
  `worker/index.bundle` with its add-ons, made by the SDK's own bundler (what
  `qvac bundle sdk` runs). The bridge loads its three add-ons from the
  worker's folder, so no file is shipped twice.
- `QvacRuntime.bundled(dir)` runs such a folder; nothing is written to disk
  to start a worker. `QvacRuntime.locate()` now checks `QVAC_RUNTIME_DIR` and
  a macOS app's `Contents/Resources/qvac` first, and fails, instead of falling
  back, when `QVAC_RUNTIME_DIR` is incomplete. `sdkDir` and `nodeModulesDir`
  are null for a bundled runtime.
- The macOS example embeds that folder with a build phase
  (`macos/embed_qvac_runtime.sh`), signs every add-on with the app's identity,
  and runs with the App Sandbox on; Bare inherits it
  (`macos/Runner/Bare.entitlements`).
- The on-device chat backend says whether it runs a bundled or an installed
  runtime.
- `QvacClient.textToSpeechStream`: streaming speech, the other direction of
  `transcribeStream`. Text goes in as pieces (a chat model's deltas, with
  `accumulateSentences`), audio comes back as `SpeechChunk`s: 16-bit mono
  samples with their sample rate, and `bytes` as `s16le`. Cancelling stops
  both directions at once, even while the worker waits for more text. Its
  live test downloads `TTS_MULTILINGUAL_SUPERTONIC3_Q4_0` (85 MB) and only
  runs with `QVAC_LIVE_DOWNLOAD=1`.

- The SDK layer: `QvacClient` methods carry the JS SDK's names (`@qvac/sdk`
  0.26.0) and return typed results: `completion` (a `CompletionRun`: the
  event stream plus `result`, the JS `final`, a `CompletionFinal`),
  `embed`/`embedBatch`, `transcribe`, `textToSpeech`, `translate`, `ocr`,
  `diffusion`, `finetune`, `createVectorIndex`/`loadVectorIndex` (a
  `VectorIndex` in the worker), `downloadAsset`, `getModelInfo`,
  `modelRegistryList`/`modelRegistrySearch`/`modelRegistryGetModel` (as
  `QvacModel`) and `cancel`. Long calls return a `QvacRun`: a stream that
  starts the call when listened to, a `result`, and the `requestId`;
  cancelling returns at once. There is no `rag` call in 0.26.0; retrieval is
  embeddings plus the vector index, as in the SDK's own RAG examples.
- Breaking: `embed` now takes one `text` and returns an `EmbedResult`, as in
  the JS SDK; several texts go through `embedBatch`. `completion` still
  streams events, so existing `await for` loops work unchanged.
- `transcribeStream` is cancel-safe: stopping it while the worker waits for
  audio returns at once (it hung before, an `async*` waiting for a frame).
- `QvacSupport`: whether QVAC runs on this device (OS, version, CPU, memory),
  how sure that is (measured, QVAC docs, untested, unsupported) and why, in
  plain words; `checkFit` asks the worker whether models fit before a load.
  `detectQvacDevice()` reads the device. The matrix is `docs/SUPPORT.md`.
- `QvacServerClient.transcriptions` and `speech`, for `qvac serve`'s
  `/v1/audio/transcriptions` and `/v1/audio/speech`.
- Measured: QVAC's Intel macOS build runs under Rosetta 2 on Apple silicon,
  on the GPU, at 125 tok/s with Qwen3 4B.
- `qvac_sdk`: `connectQvac` runs QVAC on the device when `QvacSupport`
  allows it (since made on device only, above).
  `onDeviceStatus`/`onDeviceSupported` now come from `QvacSupport`.
- `qvac_sdk` controllers for voice in (`QvacVoiceInController`), voice
  out (`QvacVoiceOutController`) and search (`QvacSearchController`), each on
  either route; a registry model that does not fit is refused before it
  downloads. The example app has a tab per feature and a device page.
- Examples, one per feature: `qvac_support`, `qvac_transcribe`, `qvac_speak`,
  `qvac_translate`, `qvac_ocr`, `qvac_search`, `qvac_diffusion`,
  `qvac_finetune`, `qvac_registry`.

## 0.1.0-dev.2 (2026-12-08)

Roadmap phase 1, first slice.

- Generated from `contract/0.26.0` by `packages/qvac/tool/generate.dart`:
  `QvacApi` with typed calls for all 54 methods (plus `WithProgress`
  variants), `QvacMethod`, 26 constant vocabularies, error codes, and
  `QvacModels` with all 531 registry models. A test fails when the
  checked-in files drift from the contract.
- `QvacClient.loadRegistryModel` and `loadModel(onProgress:)` with download
  progress; `assessModelFit` before downloading.
- Duplex streams in `RpcClient` (request stream opens after the peer, honours
  pause and resume) and `QvacTransport.callDuplex`; `transcribeStream` for
  live speech-to-text, verified live with Whisper Tiny.
- `QvacRuntime.workerBundle`: run a worker made by `qvac bundle sdk` instead
  of an installed SDK, the shape a shipped app carries.
- Fix: the newline-JSON splitter no longer uses `async*`, which could not be
  cancelled while the worker was quiet.

## 0.1.0-dev.1 (2026-12-08)

First public preview.

- `package:qvac`: pure-Dart client for the QVAC worker contract (SDK 0.26.0):
  compact-encoding, bare-rpc and bare-stow framing, byte-checked against
  Holepunch's JS libraries; typed `loadModel`, `completion`, `embed`,
  `unloadModel`, `heartbeat`, and raw `call` / `callStream` for the other
  51 methods.
- Desktop worker host (`QvacWorker`): starts the QVAC worker in Bare and talks
  to it directly from Dart, with no Node.js and no HTTP server.
- `QvacServerClient`: streaming client for `qvac serve --openai`, web-safe.
- `package:qvac_flutter`: chat backends, a `QvacChatController`, and an example
  app for macOS, Windows, Linux, web, Android and iOS (server mode on mobile
  and web for now).
- Contract snapshot `contract/0.26.0` with SHA-256 sums, and tools to
  regenerate it and the wire test vectors.
