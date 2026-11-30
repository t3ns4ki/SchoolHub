#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ANDROID_HOME:?Set ANDROID_HOME to an Android SDK with platform 36 and build-tools 36.0.0}"
: "${JAVA_HOME:?Set JAVA_HOME to JDK 17 or newer supported by Gradle}"
: "${SCHOOLHUB_ANDROID_SIGNING_PROPERTIES:?Set the path to your private release signing properties}"
if [[ ! -r "$SCHOOLHUB_ANDROID_SIGNING_PROPERTIES" ]]; then
  echo 'Release signing properties cannot be read' >&2
  exit 1
fi
echo '497c8c2a7e5031f6aa847f88104aa80a93532ec32ee17bdb8d1d2f67a194a9c7  android/gradle/wrapper/gradle-wrapper.jar' | sha256sum -c -
flutter pub get --enforce-lockfile
flutter build apk --release --target-platform android-arm,android-arm64,android-x64
mkdir -p dist
cp build/app/outputs/flutter-apk/app-release.apk dist/SchoolHub-0.5-Beta-android.apk
(cd dist && sha256sum SchoolHub-0.5-Beta-android.apk > SchoolHub-0.5-Beta-android.apk.sha256)
