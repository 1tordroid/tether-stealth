# Contributing

- Problems and ideas: open an issue with the form. Say your phone, Android version, root manager and module version.
- Look through a log bundle before you attach it. It can hold app names and network addresses.
- Code: one change per pull request. Scripts must run in `mksh` and in BusyBox `ash`. Run `tests/run.sh` as root on Linux and `./gradlew testDebugUnitTest lintRelease` in `app/`.
- Changes are taken under the licence of this project (PolyForm Noncommercial 1.0.0), with Tordroid free to license them otherwise as well.

## Build

1. `cd app && ./gradlew assembleRelease` (JDK 21 and the Android SDK are needed; sign the app with your own key)
2. Copy the signed app to `module/app.apk`
3. Zip the contents of `module/`, not the folder itself

An app with another signature says "not an official build" and cannot install official updates by itself.
