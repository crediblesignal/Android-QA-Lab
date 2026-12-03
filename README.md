# Android-QA-Lab

Open-source Android emulator and native ABI compatibility testing laboratory.

## Scope

A disposable Google APIs Android 15 (API 35) x86_64 AVD executes a first-party test app containing only an AArch64 JNI library. The app displays a success token only after loading the library and calling the native function. The CI verifies the ABI list, native bridge, APK signature and alignment, install, foreground UI hierarchy, screenshot integrity, and uninstall.

This is a synthetic compatibility probe, not evidence that any other application is compatible. No proprietary apps, credentials, real user data, or third-party account operations belong in this repository or its artifacts.

## Baseline selection

The API 33 Google APIs image booted successfully but reported x86_64 only and native bridge 0 in [run 3](../../actions/runs/47057137718). The original API 33 probe is retained as a historical reference. API 35 is the next candidate based on [upstream issue #458](https://github.com/ReactiveCircus/android-emulator-runner/issues/458); support is not established until the execution gate passes.

## Verified baseline — 2026-12-03

[Run 5](https://github.com/crediblesignal/Android-QA-Lab/actions/runs/47059609948) passed all nine job steps at commit `8bc33255296944cf90d8f6feab9b2348483b4470`. Observed versions: API 35 Google APIs x86_64 system image revision 9 (extension 13), emulator 37.3.10 build 16970787, ABI list `x86_64,arm64-v8a`, native bridge `libndk_translation.so`. The ARM64-only APK passed installation, foreground JNI token `ARM64_JNI_PASS_314159`, screenshot validation and uninstall. The downloaded [artifact](https://github.com/crediblesignal/Android-QA-Lab/actions/runs/47059609948/artifacts/15696059660) was independently checked for matching SHA-256, ZIP CRC, exact UI token, and decodable 320x640 PNG.

Artifact SHA-256: `58f4812cc7b8cc1167148fa096815850ed88f772da50d2a30cc3e0be590b41d9`.

Scope: first-party synthetic ARM64 JNI only; other applications, physical devices and production release are not verified. The SDK versions above are observed, not a guarantee that a future SDK download will use identical package revisions.

## Run

Use the [Actions tab](../../actions) and select **Android QA Lab — ARM64 JNI translation**, then Run workflow on main. Changes to the workflow or probe script on main also trigger a run. The standard Ubuntu 24.04 hosted runner requires KVM. The workflow pins the emulator runner action, Android API, NDK and build-tools versions; the installed image revision and emulator version are recorded in the evidence.

A successful run requires the actual JNI success token in a live UI hierarchy, an intact screenshot and successful uninstall. Merely reporting the ARM64 ABI is insufficient. Inspect the run's artifact for the scope and result. The public artifacts contain only synthetic test evidence and expire after seven days.

## License

MIT. Upstream Android SDK and Google APIs system images are obtained via the official SDK tooling and remain subject to their respective terms.
