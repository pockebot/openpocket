#!/bin/bash
# Input: a locally built OpenPocket control app. Verify both Mach-O executables.
set -euo pipefail
app=${1:?Path to OpenPocket.app}
mode=${2:?Specify unsigned, sign or provision}
team=${3:-}
case "$mode" in
    unsigned) [[ -z "$team" ]] || exit 2 ;;
    sign|provision) [[ "$team" =~ ^[A-Z0-9]{10}$ ]] || exit 2 ;;
    *) exit 2 ;;
esac
tunnel="$app/PlugIns/PocketTunnel.appex"
value() { plutil -extract "$2" raw "$1/Info.plist"; }
check() {
    local bundle=$1 identifier=$2 executable=$3
    [[ "$(value "$bundle" CFBundleIdentifier)" == "$identifier" ]]
    [[ "$(value "$bundle" CFBundleShortVersionString)" == 0.3.1 ]]
    [[ "$(value "$bundle" CFBundleVersion)" == 11 ]]
    [[ "$(value "$bundle" CFBundleExecutable)" == "$executable" ]]
    [[ "$(value "$bundle" DTPlatformName)" == iphoneos ]]
    [[ "$(xcrun lipo -archs "$bundle/$executable")" == arm64 ]]
    if [[ "$mode" == unsigned ]]; then
        [[ ! -e "$bundle/embedded.mobileprovision" ]]
    else
        codesign --verify --strict "$bundle"
        # Require the entitlement on both the profile and the actual signature.
        codesign -d --entitlements - --xml "$bundle" 2>/dev/null | plutil -convert json -o - - | check_rights "$identifier"
        security cms -D -i "$bundle/embedded.mobileprovision" | plutil -extract Entitlements json -o - - | check_rights "$identifier"
    fi
}
check_rights() {
    node -e '
      const x = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
      const [team, id] = process.argv.slice(1);
      const ne = x["com.apple.developer.networking.networkextension"];
      if (x["com.apple.developer.team-identifier"] !== team ||
          !x["application-identifier"]?.endsWith("." + id) ||
          !Array.isArray(ne) || !ne.includes("packet-tunnel-provider")) {
          throw Error("Wrong team, bundle or Packet Tunnel entitlement");
      }
    ' "$team" "$1"
}
check "$app" ai.openpocket.mobile OpenPocket
check "$tunnel" ai.openpocket.mobile.tunnel PocketTunnel
[[ "$(value "$tunnel" NSExtension.NSExtensionPointIdentifier)" == com.apple.networkextension.packet-tunnel ]]
[[ "$(value "$tunnel" NSExtension.NSExtensionPrincipalClass)" == PocketTunnel.PacketTunnelProvider ]]
for usage in NSLocalNetworkUsageDescription NSMicrophoneUsageDescription NSSpeechRecognitionUsageDescription; do
    [[ -n "$(value "$app" "$usage")" ]]
done
for file in LICENSE NOTICE THIRD_PARTY_NOTICES.md DeviceHub-MIT.txt Licenses/idevice-MIT.txt; do
    [[ -s "$app/$file" ]]
done
for symbol in CellUseRuntime DeviceLabController CalculatorAgent VisualAgent VisualFrame RealtimeVision gpt-realtime-2.1 DeviceHubLive DHAVConferenceReceiver CellUseTunnelController; do
    LC_ALL=C grep -aFq "$symbol" "$app/OpenPocket"
done
LC_ALL=C grep -aFq PacketTunnelProvider "$tunnel/PocketTunnel"
if [[ "$mode" == unsigned ]]; then
    echo 'PASS: arm64 control binary and embedded tunnel. Unsigned; not installable.'
else
    codesign --verify --deep --strict "$app"
    bash "$(dirname "$0")/profile-check.sh" "$app"
    echo 'PASS: both signatures and profiles contain the requested Packet Tunnel entitlement.'
fi
