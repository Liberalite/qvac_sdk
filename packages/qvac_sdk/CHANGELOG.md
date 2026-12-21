# Changelog

## 0.1.1

- The web: in a Flutter web app `connectQvac()` starts QVAC 0.27.0's browser worker in the tab (chat models, WebGPU or the CPU) from `web/qvac`, which `dart run qvac:install_web_runtime web/qvac` fills once. Measured in Chromium on an M5 Max: connected in 210 ms on WebGPU, Qwen3 0.6B at 73 tokens per second. Other features fail there with the worker's own plain error.
- The screens are built on Flutter's `material_ui` package instead of `package:flutter/material.dart`, which Flutter 3.50 deprecates and whose new apps already use `material_ui`. In such an app 0.1.0's screens showed Material's default purple instead of the app's colours; now they follow the app's theme. Apps still on `package:flutter/material.dart` move with Flutter's own fix: `dart fix --apply --code=migrate_design_widgets`.
- Needs Flutter 3.47 or newer and Dart 3.13 or newer (`material_ui` 1.14 needs them).
- Tested on Flutter 3.47.9 and 3.50.0: analysis clean, every test passes.
- `connectQvac(allowUntested: true)` also starts the worker on an arm64 Android emulator (with `qvac` 0.1.1 and `qvac_sdk_android` 0.1.1); without it an emulator is told it is untested.

## 0.1.0

First release on pub.dev. Speaks QVAC SDK 0.27.0 through package `qvac` 0.1.0.

- `connectQvac()` runs QVAC on this device and only here: macOS, Windows and Linux in a Bare process; Android 10+ arm64 phones and iOS 17+ iPhones and iPads inside the app on Bare Kit. Anywhere else it throws `QvacNotSupportedException` with the plain reason; it never switches to a server by itself.
- `connectQvacServer(url)`: a `qvac serve --openai` server, only as the app's explicit choice, and the web's only route.
- Controllers for your widgets on either route: `QvacChatController`, `QvacVoiceInController` (speech to text), `QvacVoiceOutController` (text to speech) and `QvacSearchController` (search by meaning).
- Controllers on this device for every other feature `package:qvac` covers, each with a ready-made Material 3 screen: `QvacImageController` and `QvacImageView` (images from text), `QvacUpscaleController` and `QvacUpscaleView`, `QvacOcrController` and `QvacOcrView`, `QvacClassifyController` and `QvacClassifyView`, `QvacTranslateController` and `QvacTranslateView`, `QvacMusicController` and `QvacMusicView` (make, edit, describe), `QvacVideoController` and `QvacVideoView`, `QvacWorldController` and `QvacWorldView`, `QvacRuntimeController` and `QvacRuntimeView` (the device as the worker sees it, its capabilities, each loaded model, pause and resume, and pausing while the app is hidden), and `QvacModelsController` and `QvacModelCatalogView` (the registry with the fit check, downloads and loads with progress). `QvacModelLoader` is the model line for any screen.
- A model made of several files (music, video, worlds) is checked for fit as a whole before anything downloads. On a QVAC server, a device-only feature says so in a plain sentence. A controller unloads the model it loaded when it is disposed; `QvacConnection.loadedModels` lists what the controllers loaded.
- `QvacFilePicker`: the system's picker on macOS (Open panel, security-scoped bookmarks) and iOS (Files picker), so a sandboxed app loads a model from anywhere the user picks and reopens it on the next launch.
- Federated: the platform code is in `qvac_sdk_android`, `qvac_sdk_ios` and `qvac_sdk_desktop`, on `qvac_sdk_platform_interface`, all endorsed here, so apps depend on `qvac_sdk` alone.
- Every error is a plain sentence with a stable `code`.
- Measured on the real models (2026-12-10): the upscale, music, video and world screens check the load they make for fit; ACE-Step loads on the GPU; the music screen describes a picked WAV file (`QvacMusicController.describeWav`).
