#!/bin/bash
# Offline macOS host check. Requires an existing JDK, SDK 36, and the SDK
# Command-line Tools' Gson 2.x jar. Never bootstrap dependencies or launch an app.
# Covers authorization URL construction, PKCE, byte-stream callback parsing
# and synthetic signed identity/grant validation. Not an Android runtime test:
# no browser, socket, Android JSON implementation, Keystore, token exchange,
# expired-code retry, refresh, revocation, account or model service is exercised.
set -euo pipefail
cd "$(dirname "$0")"
umask 077
if ! command -v sandbox-exec >/dev/null; then
  echo "Requires macOS sandbox-exec to run without network access." >&2
  exit 1
fi
offline=(sandbox-exec -p '(version 1)(allow default)(deny network*)')
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-${HOME:?}/Library/Android/sdk}}"
platform="$sdk/platforms/android-36/android.jar"
gson="${GSON_JAR:-}"
if [[ -z "$gson" ]]; then
  for candidate in "$sdk"/cmdline-tools/latest/lib/external/com/google/code/gson/gson/2.*/gson-2.*.jar; do
    if [[ -f "$candidate" ]]; then gson="$candidate"; break; fi
  done
fi
if [[ ! -f "$platform" || ! -f "$gson" ]]; then
  echo "Set ANDROID_SDK_ROOT to SDK 36 and GSON_JAR to an installed Gson 2.x jar." >&2
  exit 1
fi
prod=src/main/java/ai/openpocket/standalone
work=$(mktemp -d)
mkdir "$work/android" "$work/host"
compiler=("${offline[@]}" javac --release 11 -encoding UTF-8 -Xlint:all -Werror)
# First compile unmodified application sources solely against Android's SDK.
"${compiler[@]}" -cp "$platform" -d "$work/android" \
  "$prod"/Chat{Auth,AuthJson,AuthCallback,Login,Session}.java
# Test-only stubs replace the throwing Android JSON implementations, not
# ChatAuthJson, the callback parser, the PKCE implementation or the verifier.
"${compiler[@]}" -cp "$work/android:$gson:$platform" -d "$work/host" \
  tests/auth/{android/util/JsonReader,org/json/JSONObject,org/json/JSONArray,ChatAuthTest}.java
"${offline[@]}" java -ea -cp "$work/host:$work/android:$gson:$platform" \
  ai.openpocket.standalone.ChatAuthTest
