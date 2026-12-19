#!/bin/bash
# Experimental single-package build with local signed inputs only when requested.
# No tool installation, user agreement, device registration or installation.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
cell=${CELL_USE_ROOT:-.build/cell-use}
export CELL_USE_ROOT="$(cd "$cell" && pwd -P)"
hub="$CELL_USE_ROOT/.build/devicehub"
mode=${1:-unsigned}
team=${2:-}
case "$mode" in
    unsigned) [[ $# -le 1 ]] || exit 2 ;;
    sign|provision) [[ $# -eq 2 && "$team" =~ ^[A-Z0-9]{10}$ ]] || exit 2 ;;
    *) echo 'Usage: bash ios/DeviceLab/Compat/build.sh unsigned | sign TEAM | provision TEAM' >&2; exit 2 ;;
esac
space() {
    local free
    free=$(df -kP . | awk 'END {print $4}')
    [[ "$free" =~ ^[0-9]+$ && "$free" -ge 47185920 ]] || {
        echo "Stop: need 45 GiB free including reserve." >&2
        exit 1
    }
}
space
xcrun xcodebuild -version | grep -E '^Xcode 26\.6(\.|$)'
[[ "$(xcrun --sdk iphoneos --show-sdk-version)" == 26.5 ]]
[[ "$(git -C "$CELL_USE_ROOT" rev-parse HEAD)" == e2e9b7aab1d84741396a11d5ec0a1c218f222e8c ]]
[[ -z "$(git -C "$CELL_USE_ROOT" status --porcelain --untracked-files=all)" ]]
[[ -d "$hub/Vendor/idevice" && -d "$hub/.git" && ! -L .build ]]
# Upstream checks the pinned commit and complete patch set, including idevice.
offline=(sandbox-exec -p '(version 1)(allow default)(deny network*)')
"${offline[@]}" python3 "$CELL_USE_ROOT/Scripts/bootstrap.py"

mkdir -p .build
export OP_DEVICE_WORK="$(mktemp -d "$PWD/.build/arm64.XXXXXXXX")"
work="$OP_DEVICE_WORK"
echo "Working directory: $work"
node Compat/prepare.mjs "$work/PocketNative"
rust=${RUSTUP_TOOLCHAIN:-stable}
target=aarch64-apple-ios
RUSTC="$(rustup which rustc --toolchain "$rust")" \
    SDKROOT="$(xcrun --sdk iphoneos --show-sdk-path)" \
    CARGO_TARGET_DIR="$work/cargo" CARGO_INCREMENTAL=0 IPHONEOS_DEPLOYMENT_TARGET=26.5 \
    "${offline[@]}" rustup run "$rust" cargo build --locked --offline --jobs 4 --release \
    --manifest-path "$hub/Rust/Cargo.toml" --package device-hub-ffi --target "$target"
space
xcrun xcodebuild -create-xcframework \
    -library "$work/cargo/$target/release/libdevice_hub_ffi.a" \
    -headers "$hub/Rust/DeviceHubFFI/include" -output "$work/DeviceHubFFI.xcframework"
xcodegen generate --spec "$work/Compat.yml" --project-root "$PWD" --project "$PWD"
args=(CODE_SIGNING_ALLOWED=NO)
if [[ "$mode" != unsigned ]]; then
    args=("DEVELOPMENT_TEAM=$team" CODE_SIGN_STYLE=Automatic)
    if [[ "$mode" == provision ]]; then args+=(-allowProvisioningUpdates); fi
fi
space
xcrun xcodebuild -project OpenPocketLab.xcodeproj -scheme OpenPocket -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$work/dd" -jobs 5 \
    -skipPackageUpdates "${args[@]}" -quiet build
app="$work/dd/Build/Products/Release-iphoneos/OpenPocket.app"
bash Compat/verify.sh "$app" "$mode" "$team"
echo "Built: $app"
