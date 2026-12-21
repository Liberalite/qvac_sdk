# Changelog

## 0.1.1

- `QvacSupport`: a web browser is documented for chat models (QVAC 0.27.0's browser build), no longer unsupported.
- The browser: `package:qvac/web.dart` with `QvacBrowserWorker`, which starts QVAC 0.27.0's browser worker in the tab and speaks the same `bare-rpc` to it, so `QvacClient` chats with a model on WebGPU (or the CPU) from Dart. `dart run qvac:install_web_runtime [folder]` copies the worker and its WebAssembly engine into a web app; `example/web` is a page that uses them. Measured in Chromium on an M5 Max: worker 94 ms, Qwen3 0.6B loaded in 4.0 s and chatted at 73 tokens per second. QVAC's browser build has chat models only.
- `QvacSupport`: an arm64 Android emulator is untested, no longer unsupported, so an app can opt in with `allowUntested: true`, as on the iOS Simulator. QVAC's docs name real phones only; measured on 2026-12-21, the 0.27.0 worker starts and chats on an arm64 emulator (API 35). x86_64 emulators stay unsupported.

## 0.1.0

First release on pub.dev. Speaks QVAC SDK 0.27.0.

- The `bare-rpc` wire format and `compact-encoding` in pure Dart, byte-checked against Holepunch's JavaScript libraries; the `bare-stow` host side is Tether's own `bare_stow_host` 0.1.0, whose framing names (`StowTag`, `encodeStowFrame`, ...) `package:qvac/io.dart` exports.
- `QvacClient`: a typed function for every one of the worker's 58 methods, with the JS SDK's names and typed results: chat, batches, token counts, the worker's tool loop (`completionOrchestrate`), decisions, reranking, embeddings, transcription (whole files and live), text to speech, translation, OCR, image generation, classification, stereo depth, upscaling, video, walkable worlds, music (generate, edit, describe), brain-signal transcription, fine-tuning, the vector index (with incremental `sync`), the model registry, sessions (`openSession` with request limits, and their usage), readiness (`getReadiness`, `watchReadiness`), the pause cycle, storage and caches, the worker's log, compute sharing (RPC servers) and plugin handlers. `docs/COVERAGE.md` maps each method to its function and tests; a test fails when the contract gains a method without one. Long calls return a run: a stream plus a `result`, cancellable at once.
- One worker for several programs: `mintSessionToken` hands out a one-time pass and `connectSession` (`package:qvac/io.dart`, macOS and Linux) redeems it from another process.
- Chat history carries tool calls and tool results (`ChatMessage.assistant(toolCalls:)`, `ChatMessage.tool`).
- `QvacWorker` (desktop): starts the QVAC worker in Bare from Dart, over a loopback socket with a one-time token; `bare_stow_host`'s `Ipc` runs the worker's start, errors, exit and shutdown.
- `QvacSupport`: whether this device runs QVAC on device, how sure that is, and why, in plain words; `assessModelFit` before any download.
- `QvacServerClient`: an OpenAI-compatible `qvac serve` server, web included, only when the app chooses one.
- Tools: `install_runtime`, `bundle_runtime` (a self-contained runtime folder for macOS, Windows and Linux apps), `install_android_runtime`, `install_ios_runtime`.
- Every error carries a plain-sentence `message` and a stable `code`.
- `QvacLoad`: the fit check asks about a load as `loadModel` takes it (a model with its config, or a model made of several files); a load QVAC cannot check is untested, not refused. `audioGenSourceFromWav` turns a WAV file's bytes into the samples an AudioGen model takes. Measured on the real models (2026-12-10): every feature ran live except stereo depth and reranking (no registry model) and compute sharing; video ran only with a substitute text encoder, since the documented one did not fit on the disk.
- Dependencies are version ranges (`^`), as pub.dev expects of a library.
