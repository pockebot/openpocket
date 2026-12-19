#!/bin/bash
# Requires a pre-authorized local dependency checkout and installed toolchains.
# No installation, pairing, profile changes, device registration, or uploads.
set -euo pipefail
cd "$(dirname "$0")"
umask 077
root=${CELL_USE_ROOT:?Set CELL_USE_ROOT to the pinned cell-use source directory}
export CELL_USE_ROOT="$(cd "$root" && pwd -P)"
if [[ $(git -C "$CELL_USE_ROOT" rev-parse HEAD) != e2e9b7aab1d84741396a11d5ec0a1c218f222e8c ]] ||
    ! git -C "$CELL_USE_ROOT" diff --quiet HEAD -- ; then
    echo "Unexpected checkout; use unmodified cell-use 0.1.0-alpha.2." >&2
    exit 1
fi
check_space() {
    local available
    available=$(df -kP "$1" | awk 'END{print $4}')
    [[ "$available" =~ ^[0-9]+$ && "$available" -ge 47185920 ]] || {
        echo "Less than 45 GiB free; preserve a 35 GiB reserve plus build margin." >&2
        exit 1
    }
}
check_space .
check_space "$CELL_USE_ROOT"
mode=${1:-check}
case "$mode" in
    check|signing) spec=Signing.yml ;;
    native)
        xcrun xcodebuild -version | grep -E '^Xcode 27(\.|$)' || {
            echo "Select Xcode 27 for this process with DEVELOPER_DIR." >&2
            exit 1
        }
        spec=Runtime.yml
        export RUSTUP_TOOLCHAIN=${RUSTUP_TOOLCHAIN:-stable}
        scripts="$CELL_USE_ROOT/.build/devicehub/Scripts"
        python3 "$CELL_USE_ROOT/Scripts/bootstrap.py"
        check_space "$CELL_USE_ROOT"
        bash "$scripts/build-protocol-xcframework.sh"
        check_space "$CELL_USE_ROOT"
        ;;
    *) echo "Usage: bash build.sh check|signing|native [existing team ID]" >&2; exit 2 ;;
esac
xcodegen generate --spec "$spec"
args=(CODE_SIGNING_ALLOWED=NO)
if [[ -n "${2:-}" ]]; then
    [[ "$2" =~ ^[A-Z0-9]{10}$ && "$mode" != check ]] || exit 2
    args=("DEVELOPMENT_TEAM=$2" CODE_SIGN_STYLE=Automatic)
fi
output=".build/$mode"
check_space .
xcrun xcodebuild -project OpenPocketLab.xcodeproj -scheme OpenPocket \
    -configuration Release -destination 'generic/platform=iOS' -derivedDataPath "$output" \
    "${args[@]}" -quiet build
app="$output/Build/Products/Release-iphoneos/OpenPocket.app"
extension="$app/PlugIns/PocketTunnel.appex"
[[ $(plutil -extract CFBundleIdentifier raw "$app/Info.plist") == ai.openpocket.mobile ]]
[[ $(plutil -extract CFBundleIdentifier raw "$extension/Info.plist") == ai.openpocket.mobile.tunnel ]]
if [[ -n "${2:-}" ]]; then
    codesign --verify --deep --strict "$app"
    for bundle in "$app" "$extension"; do
        codesign -d --entitlements - --xml "$bundle" | plutil -p - | grep packet-tunnel-provider
    done
fi
if [[ "$mode" != native ]]; then
    echo "Packaging check only; no cross-app runtime in this product."
fi
echo "Built $app"
