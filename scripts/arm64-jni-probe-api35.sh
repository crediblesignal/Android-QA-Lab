#!/usr/bin/env bash
# First-party ARM-only JNI probe for a disposable Google APIs AVD. No proprietary apps.
set -euo pipefail
umask 077
out="$RUNNER_TEMP/android-qa-evidence"
mkdir -p "$out"
printf 'scope=FIRST_PARTY_ARM64_JNI_ONLY\nstatus=NOT_RUN\n' > "$out/result.txt"
work=$(mktemp -d "$RUNNER_TEMP/armbridge.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
test -n "$sdk"
tools="$sdk/build-tools/35.0.0"
jar="$sdk/platforms/android-35/android.jar"
cc="$sdk/ndk/27.2.12479018/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android23-clang"
test -f "$jar"; test -x "$cc"
for t in aapt2 d8 zipalign apksigner; do test -x "$tools/$t"; done
pkg=org.androidqalab.armbridge
adb_cmd() { timeout 45 "$sdk/platform-tools/adb" -s emulator-5554 "$@"; }
test "$(adb_cmd get-state)" = device
test "$(adb_cmd shell getprop ro.kernel.qemu | tr -d '\r')" = 1
test "$(adb_cmd shell getprop sys.boot_completed | tr -d '\r')" = 1
adb_cmd shell getprop ro.build.version.sdk | tr -d '\r' | tee "$out/sdk.txt"
grep -qx 35 "$out/sdk.txt"
adb_cmd shell getprop ro.product.cpu.abilist | tr -d '\r' | tee "$out/abilist.txt"
adb_cmd shell getprop ro.dalvik.vm.native.bridge | tr -d '\r' | tee "$out/native-bridge.txt"
adb_cmd shell getprop ro.build.fingerprint | tr -d '\r' > "$out/fingerprint.txt"
if ! grep -Eq '(^|,)arm64-v8a(,|$)' "$out/abilist.txt" || ! grep -Eq '^lib[^/[:space:]]+\.so
mkdir -p "$work/classes" "$work/dex" "$work/lib/arm64-v8a"
cat > "$work/AndroidManifest.xml" <<'XML'
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="org.androidqalab.armbridge" android:versionCode="1" android:versionName="1.0">
  <uses-sdk android:minSdkVersion="23" android:targetSdkVersion="33"/>
  <application android:label="Android QA ARM JNI Probe" android:allowBackup="false" android:extractNativeLibs="true" android:theme="@android:style/Theme.Material.Light.NoActionBar">
    <activity android:name=".MainActivity" android:exported="true">
      <intent-filter><action android:name="android.intent.action.MAIN"/><category android:name="android.intent.category.LAUNCHER"/></intent-filter>
    </activity>
  </application>
</manifest>
XML
cat > "$work/MainActivity.java" <<'JAVA'
package org.androidqalab.armbridge;
import android.app.Activity;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.TextView;
public final class MainActivity extends Activity {
    private static native int nativeCheck();
    @Override public void onCreate(Bundle b) {
        super.onCreate(b);
        String message = "ARM64_JNI_FAILED";
        try {
            System.loadLibrary("armprobe");
            int value = nativeCheck();
            if (value == 314159) message = "ARM64_JNI_PASS_314159";
        } catch (LinkageError e) { android.util.Log.e("ArmProbe", "JNI failed", e); }
        TextView text = new TextView(this);
        text.setText(message);
        text.setTextSize(24);
        text.setGravity(Gravity.CENTER);
        setContentView(text);
    }
}
JAVA
cat > "$work/armprobe.c" <<'C'
#include <jni.h>
#if !defined(__aarch64__)
#error This probe must be compiled only for ARM64
#endif
JNIEXPORT jint JNICALL Java_org_androidqalab_armbridge_MainActivity_nativeCheck(JNIEnv *env, jclass cls) {
    (void)env; (void)cls;
    return 314159;
}
C
"$cc" -Wall -Wextra -Werror -shared -fPIC "$work/armprobe.c" -o "$work/lib/arm64-v8a/libarmprobe.so"
javac -source 8 -target 8 -classpath "$jar" -d "$work/classes" "$work/MainActivity.java"
"$tools/d8" --min-api 23 --lib "$jar" --output "$work/dex" "$work/classes/org/androidqalab/armbridge/MainActivity.class"
"$tools/aapt2" link -I "$jar" --manifest "$work/AndroidManifest.xml" -o "$work/unsigned.apk"
zip -j "$work/unsigned.apk" "$work/dex/classes.dex"
(cd "$work" && zip unsigned.apk lib/arm64-v8a/libarmprobe.so)
"$tools/zipalign" -f 4 "$work/unsigned.apk" "$work/aligned.apk"
export PROBE_PASSWORD="$(openssl rand -hex 24)"
keytool -genkeypair -keystore "$work/probe.p12" -storetype PKCS12 -alias probe -keyalg RSA -keysize 2048 -validity 30 -dname 'CN=Disposable ARM JNI Probe' -storepass:env PROBE_PASSWORD -keypass:env PROBE_PASSWORD
"$tools/apksigner" sign --ks "$work/probe.p12" --ks-key-alias probe --ks-pass env:PROBE_PASSWORD --key-pass env:PROBE_PASSWORD --out "$work/probe.apk" "$work/aligned.apk"
unset PROBE_PASSWORD
rm -f "$work/probe.p12"
"$tools/apksigner" verify --verbose --print-certs "$work/probe.apk" > "$out/signature.txt"
"$tools/zipalign" -c -v 4 "$work/probe.apk" > "$out/alignment.txt"
python3 - "$work/probe.apk" <<'PY'
import sys, zipfile, struct
with zipfile.ZipFile(sys.argv[1]) as z:
    assert z.testzip() is None
    libs = [n for n in z.namelist() if n.startswith("lib/") and n.endswith(".so")]
    assert libs == ["lib/arm64-v8a/libarmprobe.so"], libs
    elf = z.read(libs[0])
    assert elf[:6] == b"\x7fELF\x02\x01" and struct.unpack_from("<H",elf,18)[0] == 183
PY
sha256sum "$work/probe.apk" > "$out/apk-sha256.txt"
existing="$(adb_cmd shell pm list packages -u "$pkg" | tr -d '\r')"
if grep -qx "package:$pkg" <<<"$existing"; then echo 'Refusing existing package'; exit 1; fi
adb_cmd install -R "$work/probe.apk" | tr -d '\r' | tee "$out/install.txt"
grep -qx Success "$out/install.txt"
adb_cmd shell am start -W -n "$pkg/.MainActivity" > "$out/launch.txt" || true
remote=/data/local/tmp/androidqa-armbridge.xml
ready=0
for i in {1..8}; do
  adb_cmd shell dumpsys window > "$out/window.txt" || true
  if grep -Eq 'mCurrentFocus.*org\.androidqalab\.armbridge/' "$out/window.txt" &&
     adb_cmd shell rm -f "$remote" &&
     adb_cmd shell uiautomator dump "$remote" >> "$out/dump.log" 2>&1 &&
     adb_cmd exec-out cat "$remote" > "$out/hierarchy.xml" &&
     python3 -c 'import sys,xml.etree.ElementTree as E; r=E.parse(sys.argv[1]).getroot(); assert r.tag=="hierarchy"; assert any(n.get("package")=="org.androidqalab.armbridge" and n.get("text")=="ARM64_JNI_PASS_314159" for n in r.iter("node"))' "$out/hierarchy.xml"; then
    ready=1; break
  fi
  sleep 3
done
test "$ready" = 1
adb_cmd exec-out screencap -p > "$out/probe.png"
python3 - "$out/probe.png" <<'PY'
import sys,struct,zlib
from pathlib import Path
b=Path(sys.argv[1]).read_bytes(); assert b[:8]==b"\x89PNG\r\n\x1a\n"
p=8; w=h=0; end=False; data=[]
while p+12<=len(b):
    n=struct.unpack_from(">I",b,p)[0]; assert p+12+n<=len(b)
    t=b[p+4:p+8]; v=b[p+8:p+8+n]
    assert zlib.crc32(t+v)&0xffffffff==struct.unpack_from(">I",b,p+8+n)[0]
    p+=12+n
    if t==b"IHDR": w,h=struct.unpack_from(">II",v)
    if t==b"IDAT": data.append(v)
    if t==b"IEND": end=True; break
assert w>0 and h>0 and end and p==len(b) and data and zlib.decompress(b"".join(data))
PY
adb_cmd shell rm -f "$remote"
adb_cmd uninstall "$pkg" | tr -d '\r' | tee "$out/uninstall.txt"
grep -qx Success "$out/uninstall.txt"
remaining="$(adb_cmd shell pm list packages -u "$pkg" | tr -d '\r')"
if grep -qx "package:$pkg" <<<"$remaining"; then exit 1; fi
printf 'scope=FIRST_PARTY_ARM64_JNI_ONLY\nstatus=PASS\nphysical_device=NOT_RUN\n' > "$out/result.txt"
 "$out/native-bridge.txt"; then
  printf 'scope=FIRST_PARTY_ARM64_JNI_ONLY\nstatus=BLOCKED_NATIVE_BRIDGE\n' > "$out/result.txt"
  exit 2
fi
printf 'scope=FIRST_PARTY_ARM64_JNI_ONLY\nstatus=ABI_ADMITTED_ONLY\n' > "$out/result.txt"
mkdir -p "$work/classes" "$work/dex" "$work/lib/arm64-v8a"
cat > "$work/AndroidManifest.xml" <<'XML'
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    package="org.androidqalab.armbridge" android:versionCode="1" android:versionName="1.0">
  <uses-sdk android:minSdkVersion="23" android:targetSdkVersion="33"/>
  <application android:label="Android QA ARM JNI Probe" android:allowBackup="false" android:extractNativeLibs="true" android:theme="@android:style/Theme.Material.Light.NoActionBar">
    <activity android:name=".MainActivity" android:exported="true">
      <intent-filter><action android:name="android.intent.action.MAIN"/><category android:name="android.intent.category.LAUNCHER"/></intent-filter>
    </activity>
  </application>
</manifest>
XML
cat > "$work/MainActivity.java" <<'JAVA'
package org.androidqalab.armbridge;
import android.app.Activity;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.TextView;
public final class MainActivity extends Activity {
    private static native int nativeCheck();
    @Override public void onCreate(Bundle b) {
        super.onCreate(b);
        String message = "ARM64_JNI_FAILED";
        try {
            System.loadLibrary("armprobe");
            int value = nativeCheck();
            if (value == 314159) message = "ARM64_JNI_PASS_314159";
        } catch (LinkageError e) { android.util.Log.e("ArmProbe", "JNI failed", e); }
        TextView text = new TextView(this);
        text.setText(message);
        text.setTextSize(24);
        text.setGravity(Gravity.CENTER);
        setContentView(text);
    }
}
JAVA
cat > "$work/armprobe.c" <<'C'
#include <jni.h>
#if !defined(__aarch64__)
#error This probe must be compiled only for ARM64
#endif
JNIEXPORT jint JNICALL Java_org_androidqalab_armbridge_MainActivity_nativeCheck(JNIEnv *env, jclass cls) {
    (void)env; (void)cls;
    return 314159;
}
C
"$cc" -Wall -Wextra -Werror -shared -fPIC "$work/armprobe.c" -o "$work/lib/arm64-v8a/libarmprobe.so"
javac -source 8 -target 8 -classpath "$jar" -d "$work/classes" "$work/MainActivity.java"
"$tools/d8" --min-api 23 --lib "$jar" --output "$work/dex" "$work/classes/org/androidqalab/armbridge/MainActivity.class"
"$tools/aapt2" link -I "$jar" --manifest "$work/AndroidManifest.xml" -o "$work/unsigned.apk"
zip -j "$work/unsigned.apk" "$work/dex/classes.dex"
(cd "$work" && zip unsigned.apk lib/arm64-v8a/libarmprobe.so)
"$tools/zipalign" -f 4 "$work/unsigned.apk" "$work/aligned.apk"
export PROBE_PASSWORD="$(openssl rand -hex 24)"
keytool -genkeypair -keystore "$work/probe.p12" -storetype PKCS12 -alias probe -keyalg RSA -keysize 2048 -validity 30 -dname 'CN=Disposable ARM JNI Probe' -storepass:env PROBE_PASSWORD -keypass:env PROBE_PASSWORD
"$tools/apksigner" sign --ks "$work/probe.p12" --ks-key-alias probe --ks-pass env:PROBE_PASSWORD --key-pass env:PROBE_PASSWORD --out "$work/probe.apk" "$work/aligned.apk"
unset PROBE_PASSWORD
rm -f "$work/probe.p12"
"$tools/apksigner" verify --verbose --print-certs "$work/probe.apk" > "$out/signature.txt"
"$tools/zipalign" -c -v 4 "$work/probe.apk" > "$out/alignment.txt"
python3 - "$work/probe.apk" <<'PY'
import sys, zipfile, struct
with zipfile.ZipFile(sys.argv[1]) as z:
    assert z.testzip() is None
    libs = [n for n in z.namelist() if n.startswith("lib/") and n.endswith(".so")]
    assert libs == ["lib/arm64-v8a/libarmprobe.so"], libs
    elf = z.read(libs[0])
    assert elf[:6] == b"\x7fELF\x02\x01" and struct.unpack_from("<H",elf,18)[0] == 183
PY
sha256sum "$work/probe.apk" > "$out/apk-sha256.txt"
existing="$(adb_cmd shell pm list packages -u "$pkg" | tr -d '\r')"
if grep -qx "package:$pkg" <<<"$existing"; then echo 'Refusing existing package'; exit 1; fi
adb_cmd install -R "$work/probe.apk" | tr -d '\r' | tee "$out/install.txt"
grep -qx Success "$out/install.txt"
adb_cmd shell am start -W -n "$pkg/.MainActivity" > "$out/launch.txt" || true
remote=/data/local/tmp/androidqa-armbridge.xml
ready=0
for i in {1..8}; do
  adb_cmd shell dumpsys window > "$out/window.txt" || true
  if grep -Eq 'mCurrentFocus.*org\.androidqalab\.armbridge/' "$out/window.txt" &&
     adb_cmd shell rm -f "$remote" &&
     adb_cmd shell uiautomator dump "$remote" >> "$out/dump.log" 2>&1 &&
     adb_cmd exec-out cat "$remote" > "$out/hierarchy.xml" &&
     python3 -c 'import sys,xml.etree.ElementTree as E; r=E.parse(sys.argv[1]).getroot(); assert r.tag=="hierarchy"; assert any(n.get("package")=="org.androidqalab.armbridge" and n.get("text")=="ARM64_JNI_PASS_314159" for n in r.iter("node"))' "$out/hierarchy.xml"; then
    ready=1; break
  fi
  sleep 3
done
test "$ready" = 1
adb_cmd exec-out screencap -p > "$out/probe.png"
python3 - "$out/probe.png" <<'PY'
import sys,struct,zlib
from pathlib import Path
b=Path(sys.argv[1]).read_bytes(); assert b[:8]==b"\x89PNG\r\n\x1a\n"
p=8; w=h=0; end=False; data=[]
while p+12<=len(b):
    n=struct.unpack_from(">I",b,p)[0]; assert p+12+n<=len(b)
    t=b[p+4:p+8]; v=b[p+8:p+8+n]
    assert zlib.crc32(t+v)&0xffffffff==struct.unpack_from(">I",b,p+8+n)[0]
    p+=12+n
    if t==b"IHDR": w,h=struct.unpack_from(">II",v)
    if t==b"IDAT": data.append(v)
    if t==b"IEND": end=True; break
assert w>0 and h>0 and end and p==len(b) and data and zlib.decompress(b"".join(data))
PY
adb_cmd shell rm -f "$remote"
adb_cmd uninstall "$pkg" | tr -d '\r' | tee "$out/uninstall.txt"
grep -qx Success "$out/uninstall.txt"
remaining="$(adb_cmd shell pm list packages -u "$pkg" | tr -d '\r')"
if grep -qx "package:$pkg" <<<"$remaining"; then exit 1; fi
printf 'scope=FIRST_PARTY_ARM64_JNI_ONLY\nstatus=PASS\nphysical_device=NOT_RUN\n' > "$out/result.txt"
