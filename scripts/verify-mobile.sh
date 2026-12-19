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
elif grep -q "^package: .*versionCode='5'" <<<"$badging"; then
    grep -q "^package: .*versionName='0.3.0'" <<<"$badging"
    # Only the one-start, local Google Calculator run was observed on build 5.
    # A previous build's per-step approvals or Lab tests cannot stand in for it.
    node - "$dir/android/Acceptance/pixel-10-pro.json" "$sha" <<'JS'
const assert = require("node:assert/strict");
const data = JSON.parse(require("node:fs").readFileSync(process.argv[2], "utf8"));
assert.equal(data.installedApkSHA256, process.argv[3]);
assert.equal(data.package, "ai.openpocket.standalone");
assert.equal(data.version, "0.3.0");
assert.equal(data.build, 5);
assert.equal(data.device, "Pixel 10 Pro");
assert.equal(data.android, "16");
assert.equal(data.sdk, 36);
const calc = data.systemCalculator;
assert.equal(calc.package, "com.google.android.calculator");
assert.equal(calc.input, "36＋28");
assert.equal(calc.startControl, "自动执行");
assert.equal(calc.startCount, 1);
assert.equal(calc.approvalsDuringExecution, 0);
assert.equal(calc.cloudRequests, 0);
assert.deepEqual(calc.display.map(row => [row[0], row[1]]),
    [["result_final", ["64", ""]], ["clr", ["", "全部清除"]]]);
assert.deepEqual(calc.msg.map(row => row[0]),
    ["最近的应用任务", "自动执行完成 · 结果已核对：64  ·  已执行 6 步"]);
assert.equal(data.cloudLoginTested, false);
assert.equal(data.liveInferenceTested, false);
assert.equal(data.automaticLabDeviceTested, false);
console.log("PASS: recorded Pixel one-start Calculator run: 36 + 28 = 64, 6 steps, 0 mid-run approvals");
JS
fi
files=(OpenPocket-Android.apk ios/OpenPocket-iOS.ipa)
if [[ -d "$dir/ios-probe" ]] || grep -qF 'ios-probe/OpenPocket-iOS-Probe.ipa' "$dir/ACCEPTANCE.md"; then
    probe="$dir/ios-probe"
    bundle="$probe/Payload/OpenPocket.app"
    codesign --verify --deep --strict "$bundle"
    [[ $(plutil -extract CFBundleIdentifier raw "$bundle/Info.plist") == ai.openpocket.mobile ]]
    [[ $(plutil -extract CFBundleVersion raw "$bundle/Info.plist") == 6 ]]
    [[ $(plutil -extract CFBundleShortVersionString raw "$bundle/Info.plist") == 0.2.4 ]]
    [[ -s "$bundle/embedded.mobileprovision" && ! -e "$bundle/PlugIns" ]]
    archive="$probe/OpenPocket-iOS-Probe.ipa"
    unzip -tq "$archive"
    entries=$(zipinfo -1 "$archive" | grep -v '/$')
    [[ $(wc -l <<<"$entries") -eq $(find "$bundle" -type f | wc -l) ]]
    [[ $(sort -u <<<"$entries" | wc -l) -eq $(wc -l <<<"$entries") ]]
    while IFS= read -r entry; do
        [[ "$entry" == Payload/OpenPocket.app/* && "$entry" != *'..'* ]]
        unzip -p "$archive" "$entry" | cmp - "$probe/$entry"
    done <<<"$entries"
    node ios/DeviceLab/OnPhone/verify.mjs "$probe/Acceptance"
    files+=(ios-probe/OpenPocket-iOS-Probe.ipa)
fi
if [[ -d "$dir/android/Build6" ]] || grep -qF 'android/Build6/OpenPocket-Android.apk' "$dir/ACCEPTANCE.md"; then
    candidate="$dir/android/Build6/OpenPocket-Android.apk"
    "$tools/apksigner" verify --min-sdk-version 30 "$candidate"
    "$tools/zipalign" -c 4 "$candidate"
    candidate_info=$("$tools/aapt2" dump badging "$candidate")
    grep -F "package: name='ai.openpocket.standalone' versionCode='6' versionName='0.3.1'" <<<"$candidate_info"
    files+=(android/Build6/OpenPocket-Android.apk)
fi
for file in "${files[@]}"; do
    read -r hash _ < <(shasum -a 256 "$dir/$file")
    grep -Fx "$hash  $file" "$dir/ACCEPTANCE.md" || {
        echo "No matching acceptance digest for $file." >&2
        exit 1
    }
done
