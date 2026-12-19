#!/bin/bash
# Build a development-signed iPhone app with existing Xcode profiles. This
# script does not register devices, change accounts, install apps or upload.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
team=${1:?Usage: bash ios/package-device.sh TEAMID [unique output directory]}
[[ "$team" =~ ^[A-Z0-9]{10}$ ]] || exit 2
dest=${2:-output/mobile/ios}
if [[ -e "$dest" || -L "$dest" ]]; then
    echo "Use a new output directory; refusing to merge an older signature." >&2
    exit 2
fi
work=ios/OpenPocket/.build/Device
xcrun xcodebuild -project ios/OpenPocket/OpenPocket.xcodeproj -scheme OpenPocket \
    -destination 'generic/platform=iOS' -configuration Release -derivedDataPath "$work" \
    DEVELOPMENT_TEAM="$team" CODE_SIGN_STYLE=Automatic -quiet build
app="$work/Build/Products/Release-iphoneos/OpenPocket.app"
verify() {
    local app_path=$1
    codesign --verify --deep --strict "$app_path"
    [[ $(plutil -extract CFBundleIdentifier raw "$app_path/Info.plist") == ai.openpocket.mobile ]]
    [[ $(plutil -extract DTPlatformName raw "$app_path/Info.plist") == iphoneos ]]
    [[ -s "$app_path/embedded.mobileprovision" ]]
    [[ $(xcrun lipo -archs "$app_path/OpenPocket") == arm64 ]]
    for action in OpenPocketCalculateIntent ReadScreenIntent DraftIntent; do
        grep -q "$action" "$app_path/Metadata.appintents/extract.actionsdata"
    done
}
verify "$app"
mkdir -p "$dest/Payload"
ditto --norsrc --noextattr "$app" "$dest/Payload/OpenPocket.app"
verify "$dest/Payload/OpenPocket.app"
ditto -c -k --norsrc --noextattr --keepParent "$dest/Payload" "$dest/OpenPocket-iOS.ipa"
check=$(mktemp -d "$work/verify.XXXXXXXX")
ditto -x -k "$dest/OpenPocket-iOS.ipa" "$check"
verify "$check/Payload/OpenPocket.app"
diff -qr "$dest/Payload/OpenPocket.app" "$check/Payload/OpenPocket.app"
shasum -a 256 "$dest/OpenPocket-iOS.ipa"
