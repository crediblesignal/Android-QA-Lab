# Android-QA-Lab

Open-source Android emulator and native ABI compatibility testing laboratory.

## Scope

A disposable Google APIs Android 15 (API 35) x86_64 AVD executes a first-party test app containing only an AArch64 JNI library. The app displays a success token only after loading the library and calling the native function. The CI verifies the ABI list, native bridge, APK signature and alignment, install, foreground UI hierarchy, screenshot integrity, and uninstall.

This is a synthetic compatibility probe, not evidence that any other application is compatible. No proprietary apps, credentials, real user data, or third-party account operations belong in this repository or its artifacts.

## Baseline selection

The API 33 Google APIs image booted successfully but reported x86_64 only and native bridge 0 in [run 3](../../actions/runs/47057137718). The original API 33 probe is retained as a historical reference. API 35 is the next candidate based on [upstream issue #458](https://github.com/ReactiveCircus/android-emulator-runner/issues/458); support is not established until the execution gate passes.

## Run

Use the [Actions tab](../../actions) and select **Android QA Lab — ARM64 JNI translation**, then Run workflow on main. Changes to the workflow or probe script on main also trigger a run. The standard Ubuntu 24.04 hosted runner requires KVM. The workflow pins the emulator runner action, Android API, NDK and build-tools versions; the installed image revision and emulator version are recorded in the evidence.

A successful run requires the actual JNI success token in a live UI hierarchy, an intact screenshot and successful uninstall. Merely reporting the ARM64 ABI is insufficient. Inspect the run's artifact for the scope and result. The public artifacts contain only synthetic test evidence and expire after seven days.

## License

MIT. Upstream Android SDK and Google APIs system images are obtained via the official SDK tooling and remain subject to their respective terms.
