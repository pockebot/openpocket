#!/bin/bash
# Build only. No package resolution, provisioning updates, installation, or launch.
set -euo pipefail
umask 077
cd "$(dirname "$0")"
here=$(pwd -P)
lab=$(cd .. && pwd -P)
if [[ $# -ne 1 || ! ${1:-} =~ ^[A-Z0-9]{10}$ ||
      ${DEVELOPER_DIR:-} != /* || ${CELL_USE_ROOT:-} != /* ]]; then
    echo "Set absolute DEVELOPER_DIR and CELL_USE_ROOT; run bash build.sh EXISTING_TEAM_ID." >&2
    exit 2
fi
team=$1
export DEVELOPER_DIR
export CELL_USE_ROOT
CELL_USE_ROOT=$(cd "$CELL_USE_ROOT" && pwd -P)
pin=e2e9b7aab1d84741396a11d5ec0a1c218f222e8c
if [[ $(git -C "$CELL_USE_ROOT" rev-parse --show-toplevel) != "$CELL_USE_ROOT" ||
      $(git -C "$CELL_USE_ROOT" rev-parse HEAD) != "$pin" ]] ||
   ! git -C "$CELL_USE_ROOT" diff --quiet HEAD --; then
    echo "Expected an unmodified local cell-use 0.1.0-alpha.2 checkout." >&2
    exit 1
fi
for file in Sources/CellUse/Phone{Agent,ActionRunner}.swift \
            Runtime/Sources/PhoneProbeCore/Calculator{OCR,Screen}.swift \
            LICENSE NOTICE THIRD_PARTY_NOTICES.md; do
    [[ -f "$CELL_USE_ROOT/$file" && ! -L "$CELL_USE_ROOT/$file" ]]
    git -C "$CELL_USE_ROOT" ls-files --error-unmatch -- "$file" >/dev/null
done

work="$lab/.build/probe"
refs="$work/Reference"
project="$here/OpenPocketProbe.xcodeproj"
for path in "$lab/.build" "$work" "$refs" "$work/render" "$work/dd" "$project"; do
    [[ ! -L "$path" ]] || { echo "Refusing a symlink in the build paths." >&2; exit 1; }
done
mkdir -p "$refs"
# Probe.yml copies this directory wholesale. Reject unrelated or linked content.
shopt -s nullglob dotglob
for file in "$refs"/*; do
    [[ -f "$file" && ! -L "$file" && ${file##*/} =~ ^read-(0|[2-5]|2[4-9]|[34][0-9]|5[0-5])\.png$ ]] ||
        { echo "Unexpected item in Reference; inspect before rebuilding." >&2; exit 1; }
done
shopt -u nullglob dotglob
xcrun swiftc -swift-version 5 "$lab/Tests/CalculatorFixture.swift" "$here/Render.swift" -o "$work/render"
"$work/render" "$refs"
xcodegen generate --spec "$here/Probe.yml" --project-root "$here" --project "$here"
xcrun xcodebuild -project "$project" -scheme OpenPocket -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$work/dd" -jobs 4 \
    -skipPackageUpdates -disableAutomaticPackageResolution \
    "DEVELOPMENT_TEAM=$team" CODE_SIGN_STYLE=Automatic -quiet build

app="$work/dd/Build/Products/Release-iphoneos/OpenPocket.app"
codesign --verify --deep --strict "$app"
[[ -s "$app/embedded.mobileprovision" ]]
[[ $(plutil -extract CFBundleIdentifier raw "$app/Info.plist") == ai.openpocket.mobile ]]
[[ $(plutil -extract CFBundleShortVersionString raw "$app/Info.plist") == 0.2.4 ]]
[[ $(plutil -extract CFBundleVersion raw "$app/Info.plist") == 10 ]]
entitlements=$(codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -convert xml1 -o - -)
codesign -dv --verbose=4 "$app" 2>&1 | grep -Fx "TeamIdentifier=$team" >/dev/null
extensions=$(find "$app" -name '*.appex' -print)
if [[ -n "$extensions" ]] ||
   grep -Eq 'networkextension|packet-tunnel-provider|com\.apple\.developer\.networking\.vpn' <<<"$entitlements"; then
    echo "Unexpected extension or VPN entitlement in offline probe." >&2
    exit 1
fi
for n in 0 2 3 4 5 {24..55}; do
    [[ -s "$refs/read-$n.png" ]]
    cmp "$refs/read-$n.png" "$app/Reference/read-$n.png"
done
diff -qr "$refs" "$app/Reference"
echo "Verified signed offline probe (37 reference PNGs, no extension or VPN): $app"
