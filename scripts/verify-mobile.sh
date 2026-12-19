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
summary="$dir/ios/Acceptance/summary.json"
[[ $(plutil -extract result raw "$summary") == Passed ]]
[[ $(plutil -extract failedTests raw "$summary") == 0 ]]
[[ $(plutil -extract skippedTests raw "$summary") == 0 ]]
case $(plutil -extract CFBundleVersion raw "$app/Info.plist") in
    1) tests=9 ;;
    2) tests=10 ;;
    *) echo "Unknown iOS acceptance build." >&2; exit 1 ;;
esac
[[ $(plutil -extract passedTests raw "$summary") == "$tests" ]]
[[ $(plutil -extract totalTestCount raw "$summary") == "$tests" ]]
read -r sha _ < <(shasum -a 256 "$apk")
grep -qF "$sha" "$dir/android/Acceptance/README.md"
if grep -qF "versionCode='4'" <<<"$badging"; then
    # Check the reviewed Pixel receipt, not an older emulator report. This
    # verifies internal consistency; it is not remote device attestation.
    node - "$dir/android/Acceptance/pixel-10-pro.json" "$sha" <<'JS'
const assert = require("node:assert/strict");
const data = JSON.parse(require("node:fs").readFileSync(process.argv[2], "utf8"));
const {systemCalculator: calc, independentLab: lab} = data;
assert.equal(data.installedApkSHA256, process.argv[3]);
assert.equal(data.package, "ai.openpocket.standalone");
assert.equal(data.version, "0.2.1");
assert.equal(data.build, 4);
assert.equal(new Set([data.uid, calc.uid, lab.uid]).size, 3);
assert.equal(calc.package, "com.google.android.calculator");
assert.equal(calc.systemApp, true);
assert.equal(calc.approvedActions, 4);
assert.deepEqual(calc.result.map(row => [row[0], row[1][0]]), [["result_final", "15"]]);
assert.match(calc.receipt, /结果已核对：15.*已执行 4 步/);
assert.equal(lab.package, "ai.openpocket.standalone.lab");
assert.ok(lab.after.includes("hello") && lab.after.includes("Marked"));
assert.match(lab.receipt, /已执行 3 步/);
assert.ok(lab.stopBeforeFirstAction.includes("Sample") && lab.stopBeforeFirstAction.includes("Ready"));
assert.match(lab.stopReceipt, /手动停止.*已执行 0 步/);
assert.ok(lab.transport.includes("10 / 10 groups passed"));
console.log("PASS: recorded Pixel Calculator final result, separate Lab actions, cancellation and transport checks");
JS
fi
for file in OpenPocket-Android.apk ios/OpenPocket-iOS.ipa; do
    read -r hash _ < <(shasum -a 256 "$dir/$file")
    grep -Fx "$hash  $file" "$dir/ACCEPTANCE.md" || {
        echo "No matching acceptance digest for $file." >&2
        exit 1
    }
done
