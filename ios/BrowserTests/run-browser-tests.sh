#!/bin/bash
set -euo pipefail

# Use an explicitly selected throwaway simulator only. The test harness has the
# same bundle ID as OpenPocket and must never replace an app on another device.
cd "$(dirname "$0")/../.."
sim="$1"
[[ "$sim" =~ ^[0-9A-Fa-f-]{36}$ ]]
xcrun simctl list devices booted | grep -E '^[[:space:]]+OpenPocket-Browser-QA-' | grep -F "($sim) (Booted)"
work=$(mktemp -d /tmp/openpocket-browser-test.XXXXXXXX)
bundle="$work/OpenPocket.app"
mkdir "$bundle"
cp ios/BrowserTests/BrowserQA.plist "$bundle/Info.plist"
xcrun --sdk iphonesimulator swiftc -swift-version 5 -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
    -target "$(uname -m)-apple-ios17.0-simulator" \
    ios/OpenPocket/Sources/Browser/*.swift ios/BrowserTests/BrowserSessionTests.swift \
    -o "$bundle/OpenPocket"
codesign -s - "$bundle"
xcrun simctl install "$sim" "$bundle"
run=$(uuidgen)
xcrun simctl launch --terminate-running-process "$sim" ai.openpocket.mobile "$run"
container=$(xcrun simctl get_app_container "$sim" ai.openpocket.mobile data)
result="$container/Library/Caches/$run.txt"
for tick in {1..45}; do
    if [[ -f "$result" ]]; then
        cat "$result"
        grep -q '^PASS:' "$result"
        exit
    fi
    sleep 1
done
echo "Timed out waiting for WebKit verification." >&2
exit 1
