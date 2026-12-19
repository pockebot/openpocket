#!/bin/bash
# Runs real Session, AutoCheck and GoalPlan on the JVM. SDK stubs are used
# for compilation only: no service, device, account or model is started.
set -euo pipefail
cd "$(dirname "$0")"
umask 077
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-${HOME:?}/Library/Android/sdk}}"
platform="$sdk/platforms/android-36/android.jar"
[[ -f "$platform" ]] || { echo 'Requires installed Android SDK 36.' >&2; exit 1; }
classes=$(mktemp -d)
javac --release 11 -encoding UTF-8 -classpath "$platform" -sourcepath src/main/java \
  -d "$classes" tests/AutoReceiptTest.java
java -ea -cp "$classes" ai.openpocket.standalone.AutoReceiptTest
