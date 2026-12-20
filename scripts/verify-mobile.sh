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
else
    echo "Unknown top-level Android acceptance build." >&2
    exit 1
fi
files=(OpenPocket-Android.apk ios/OpenPocket-iOS.ipa)
verify_probe() {
    local build=$1 relative=$2 probe="$dir/$2"
    local bundle="$probe/Payload/OpenPocket.app" archive="$probe/OpenPocket-iOS-Probe.ipa"
    local entries entry rights n
    codesign --verify --deep --strict "$bundle"
    [[ $(plutil -extract CFBundleIdentifier raw "$bundle/Info.plist") == ai.openpocket.mobile ]]
    [[ $(plutil -extract CFBundleVersion raw "$bundle/Info.plist") == "$build" ]]
    [[ $(plutil -extract CFBundleShortVersionString raw "$bundle/Info.plist") == 0.2.4 ]]
    [[ -s "$bundle/embedded.mobileprovision" && ! -e "$bundle/PlugIns" ]]
    rights=$(codesign -d --entitlements - --xml "$bundle" 2>/dev/null | plutil -convert xml1 -o - -)
    if grep -Eq 'networkextension|packet-tunnel-provider|com\.apple\.developer\.networking\.vpn' <<<"$rights"; then
        echo "Unexpected network extension or VPN entitlement in diagnostic package." >&2
        exit 1
    fi
    for n in 0 2 3 4 5 {24..55}; do
        [[ -s "$bundle/Reference/read-$n.png" ]]
    done
    unzip -tq "$archive"
    entries=$(zipinfo -1 "$archive" | grep -v '/$')
    [[ $(wc -l <<<"$entries") -eq $(find "$bundle" -type f | wc -l) ]]
    [[ $(sort -u <<<"$entries" | wc -l) -eq $(wc -l <<<"$entries") ]]
    while IFS= read -r entry; do
        [[ "$entry" == Payload/OpenPocket.app/* && "$entry" != *'..'* ]]
        unzip -p "$archive" "$entry" | cmp - "$probe/$entry"
    done <<<"$entries"
    files+=("$relative/OpenPocket-iOS-Probe.ipa")

    # Build 6 has a mandatory historical receipt. A new package may predate
    # device testing. Once any JSON is present, require the complete pair.
    local receipts="$probe/Acceptance"
    [[ ! -L "$receipts" && ( ! -e "$receipts" || -d "$receipts" ) ]]
    if [[ $build == 6 ]] || compgen -G "$receipts/*.json" >/dev/null ||
       grep -qF "$relative/Acceptance/" "$dir/ACCEPTANCE.md"; then
        node ios/DeviceLab/OnPhone/verify.mjs "$receipts" --build "$build"
    else
        echo "Probe build $build: signed package only; NO device result; real input NOT tested"
    fi
}
if [[ -d "$dir/ios-probe" ]] || grep -qF 'ios-probe/OpenPocket-iOS-Probe.ipa' "$dir/ACCEPTANCE.md"; then
    verify_probe 6 ios-probe
fi
for build in 7 8 9 10; do
    relative="ios-probe/Build$build"
    if [[ -e "$dir/$relative" ]] || grep -qF "$relative/" "$dir/ACCEPTANCE.md"; then
        verify_probe "$build" "$relative"
    fi
done

# Signed control archives contain the VPN extension; they must not be
# validated as plain apps. Never look up a team, account, key or device.
for build in 4 5 6 7 8 9 10 11 12; do
    relative="ios-control/Build$build"
    if [[ ! -e "$dir/$relative" ]] && ! grep -qF "$relative/" "$dir/ACCEPTANCE.md"; then continue; fi
    control="$dir/$relative/Payload/OpenPocket.app"
    archive="$dir/$relative/OpenPocket-iOS-Control.ipa"
    [[ $(plutil -extract CFBundleVersion raw "$control/Info.plist") == "$build" ]]
    [[ $(plutil -extract CFBundleShortVersionString raw "$control/Info.plist") == 0.3.1 ]]
    bash ios/DeviceLab/Compat/profile-check.sh "$control"
    unzip -tq "$archive"
    entries=$(zipinfo -1 "$archive" | grep -v '/$')
    expected=$(find "$control" -type f | wc -l)
    [[ $(wc -l <<<"$entries") -eq "$expected" && $(sort -u <<<"$entries" | wc -l) -eq "$expected" ]]
    while IFS= read -r entry; do
        [[ "$entry" =~ ^Payload/OpenPocket\.app/[a-zA-Z0-9_@.~/+-]+$ && "$entry" != *'..'* ]]
        unzip -p "$archive" "$entry" | cmp - "$dir/$relative/$entry"
    done <<<"$entries"
    files+=("$relative/OpenPocket-iOS-Control.ipa")
done

# Compare signer certificate digests, never the release key or printed identity.
signer() {
    "$tools/apksigner" verify --min-sdk-version 30 --print-certs "$1" |
        sed -nE 's/^Signer #[0-9]+ certificate SHA-256 digest: ([0-9a-fA-F]{64})$/\1/p'
}
tested_signer=""
if grep -q "^package: .*versionCode='5'" <<<"$badging"; then
    tested_signer=$(signer "$apk")
    [[ "$tested_signer" =~ ^[0-9a-fA-F]{64}$ ]]
fi
for build in 6 7; do
    relative="android/Build$build/OpenPocket-Android.apk"
    if [[ ! -e "$dir/android/Build$build" ]] && ! grep -qF "$relative" "$dir/ACCEPTANCE.md"; then
        continue
    fi
    candidate="$dir/$relative"
    case $build in
        6) version=0.3.1 ;;
        7) version=0.3.2 ;;
    esac
    candidate_signer=$(signer "$candidate")
    [[ "$candidate_signer" =~ ^[0-9a-fA-F]{64}$ ]]
    if [[ $build == 7 || -n "$tested_signer" ]]; then
        [[ "$candidate_signer" == "$tested_signer" ]] || {
            echo "Android build $build does not match the build 5 signer." >&2
            exit 1
        }
    fi
    "$tools/zipalign" -c 4 "$candidate"
    candidate_info=$("$tools/aapt2" dump badging "$candidate")
    grep -F "package: name='ai.openpocket.standalone' versionCode='$build' versionName='$version'" <<<"$candidate_info"
    grep -qF "minSdkVersion:'30'" <<<"$candidate_info"
    grep -qF "targetSdkVersion:'36'" <<<"$candidate_info"
    [[ "$(grep '^uses-permission:' <<<"$candidate_info")" == "uses-permission: name='android.permission.INTERNET'" ]]
    grep -qF "provides-component:'accessibility'" <<<"$candidate_info"
    files+=("$relative")
done
for file in "${files[@]}"; do
    read -r hash _ < <(shasum -a 256 "$dir/$file")
    grep -Fx "$hash  $file" "$dir/ACCEPTANCE.md" || {
        echo "No matching acceptance digest for $file." >&2
        exit 1
    }
done
