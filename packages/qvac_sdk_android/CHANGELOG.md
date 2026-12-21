# Changelog

## 0.1.1

- On an emulator the plugin starts the worker when the app opts in (`connectQvac(allowUntested: true)` sends it), and refuses otherwise, as before. Measured on an arm64 emulator (Android 15, API 35) with QVAC 0.27.0: the worker starts in 380 to 597 ms and Qwen3 0.6B chats at 121 to 206 tokens per second.

## 0.1.0

First release, split out of `qvac_sdk` 0.1.0; the Kotlin plugin is unchanged.

- Runs the QVAC worker in the app on Bare Kit from Tether's Android archive and pipes its bytes to Dart. Pinned to the 0.27.0 archives (SHA-256 checked); last run on a phone with 0.26.0.
- Refuses phones QVAC cannot run on (below Android 10, not 64-bit ARM, emulators) before anything loads; suspends the worker while the app is hidden.
