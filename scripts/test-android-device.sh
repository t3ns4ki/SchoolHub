#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
serial="${ANDROID_SERIAL:-emulator-${EMULATOR_PORT:-5554}}"
# Destructive diagnostics are limited to disposable remote CI emulators.
if [[ "${CI:-}" != true || "$serial" != emulator-* ]]; then
  echo 'Disposable CI emulator required'; exit 2
fi
app=io.github.t3ns4ki.schoolhub.debug
report=cache/self-test/report.json
mkdir -p dist/device
collect_failure() {
  local result=$?
  if [[ $result -ne 0 ]]; then
    # Only the synthetic self-test app runs in this fresh CI profile. Preserve
    # bounded diagnostics, without changing or suppressing the failed result.
    timeout 15 adb -s "$serial" logcat -d -v brief -t 800 'flutter:I' 'AndroidRuntime:E' '*:S' > dist/device/debug-startup-logcat.txt 2>/dev/null || true
    timeout 15 adb -s "$serial" exec-out screencap -p > dist/device/debug-failure.png 2>/dev/null || true
  fi
  exit "$result"
}
trap collect_failure EXIT
echo "Waiting for CI emulator: $serial"
adb devices -l
timeout 90 adb -s "$serial" wait-for-device
echo "Checking debug/test APK certificate agreement"
signer="$ANDROID_HOME/build-tools/36.0.0/apksigner"
app_cert=$("$signer" verify --print-certs build/app/outputs/apk/debug/app-debug.apk | sed -n 's/^Signer #1 certificate SHA-256 digest: //p')
test_cert=$("$signer" verify --print-certs build/app/outputs/apk/androidTest/debug/app-debug-androidTest.apk | sed -n 's/^Signer #1 certificate SHA-256 digest: //p')
test -n "$app_cert" && test "$app_cert" = "$test_cert"
timeout 120 adb -s "$serial" install --no-streaming -r build/app/outputs/apk/debug/app-debug.apk
timeout 120 adb -s "$serial" install --no-streaming -r build/app/outputs/apk/androidTest/debug/app-debug-androidTest.apk
echo "Running native SQLite and Keystore checks"
timeout 120 adb -s "$serial" shell am instrument -w "$app.test/io.github.t3ns4ki.schoolhub.PlatformChecks" | tee dist/device/native.txt
grep -q 'SchoolHub Android SQLite and Keystore checks passed' dist/device/native.txt
# Disposable debug package in the CI emulator, never a release/user profile.
adb -s "$serial" shell pm clear "$app"
adb -s "$serial" shell am start -W -n "$app/io.github.t3ns4ki.schoolhub.MainActivity" --ez schoolhubSelfTest true --ez schoolhubDefaultData true
for attempt in $(seq 1 90); do
  if adb -s "$serial" shell run-as "$app" cat "$report" > dist/device/startup.json 2>/dev/null; then break; fi
  sleep 2
done
python3 - <<'PY'
import json
from pathlib import Path
p=Path('dist/device/startup.json');data=json.loads(p.read_text())
assert data.get('passed') and data.get('defaultDataDirectory'),data
assert '/files/schoolhub/schoolhub.sqlite3' in data['databasePath'],data
print('Fresh profile: default private data directory, SQLite persistence, background and icon passed')
# Report keeps only package-local paths, no machine/user directory names.
data['databasePath']='$APP_PRIVATE/files/schoolhub/schoolhub.sqlite3'
p.write_text(json.dumps(data,indent=2)+'\n')
PY
# A regular restart must load the just-written diary without running diagnostics.
adb -s "$serial" shell am start -W -n "$app/io.github.t3ns4ki.schoolhub.MainActivity"
sleep 5
adb -s "$serial" exec-out screencap -p > dist/device/restart.png
adb -s "$serial" shell pidof "$app" > dist/device/pid.txt
test -s dist/device/pid.txt
adb -s "$serial" shell uiautomator dump /sdcard/schoolhub-test-window.xml >/dev/null
adb -s "$serial" pull /sdcard/schoolhub-test-window.xml dist/device/window.xml
if grep -q 'could not open local data' dist/device/window.xml; then echo 'Startup error visible'; exit 1; fi

# Test the actual AOT release on the same fresh remote device. Its temporary CI
# signature is separate from the unsigned artifact later signed by the maintainer.
python3 scripts/test-android-release.py "$serial" "$SCHOOLHUB_RELEASE_SMOKE_APK"
