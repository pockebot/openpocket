#!/bin/bash
# Offline artifact integrity check. Does not query devices or install anything.
set -euo pipefail
cd "$(dirname "$0")/.."
dir=${1:-output/mobile}
apk="$dir/OpenPocket-Android.apk"
ipa="$dir/ios/OpenPocket-iOS.ipa"
app="$dir/ios/Payload/OpenPocket.app"
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-${HOME:?}/Library/Android/sdk}}"
tools="$sdk/build-tools/36.0.0"
"$tools/apksigner" verify --min-sdk-version 30 "$apk"
"$tools/zipalign" -c 4 "$apk"
badging=$("$tools/aapt2" dump badging "$apk")
grep -F "package: name='ai.openpocket.standalone'" <<<"$badging"
grep -F "minSdkVersion:'30'" <<<"$badging"
grep -F "targetSdkVersion:'36'" <<<"$badging"
[[ "$(grep '^uses-permission:' <<<"$badging")" == "uses-permission: name='android.permission.INTERNET'" ]]
grep -F "provides-component:'accessibility'" <<<"$badging"
codesign --verify --deep --strict "$app"
[[ $(plutil -extract CFBundleIdentifier raw "$app/Info.plist") == ai.openpocket.mobile ]]
[[ $(plutil -extract MinimumOSVersion raw "$app/Info.plist") == 17.0 ]]
[[ -s "$app/embedded.mobileprovision" && ! -e "$app/PlugIns/PocketTunnel.appex" ]]
# Match every non-directory item inside this known, locally built IPA to its
# separately signed .app counterpart, without extracting untrusted paths.
unzip -tq "$ipa"
entries=$(zipinfo -1 "$ipa" | grep -v '/$')
expected=$(find "$app" -type f | wc -l)
[[ $(wc -l <<<"$entries") -eq "$expected" ]]
[[ $(sort -u <<<"$entries" | wc -l) -eq "$expected" ]]
while IFS= read -r entry; do
    [[ "$entry" == Payload/OpenPocket.app/* && "$entry" != *'..'* ]]
    unzip -p "$ipa" "$entry" | cmp - "$dir/ios/$entry"
done <<<"$entries"
[[ $(plutil -extract failedTests raw "$dir/ios/Acceptance/summary.json") == 0 ]]
[[ $(plutil -extract skippedTests raw "$dir/ios/Acceptance/summary.json") == 0 ]]
[[ $(plutil -extract passedTests raw "$dir/ios/Acceptance/summary.json") == 9 ]]
read -r sha _ < <(shasum -a 256 "$apk")
grep -qF "$sha" "$dir/android/Acceptance/README.md"
shasum -a 256 "$apk" "$ipa"
