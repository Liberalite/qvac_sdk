# Changelog

## 0.1.0

First release, split out of `qvac_sdk` 0.1.0; the Kotlin plugin is unchanged.

- Runs the QVAC worker in the app on Bare Kit from Tether's Android archive and pipes its bytes to Dart. Pinned to the 0.27.0 archives (SHA-256 checked); last run on a phone with 0.26.0.
- Refuses phones QVAC cannot run on (below Android 10, not 64-bit ARM, emulators) before anything loads; suspends the worker while the app is hidden.
