#!/bin/bash
# Host only. No DeviceHub, actual listeners, phone, or app preferences.
set -euo pipefail
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
lab="$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/openpocket-endpoint.XXXXXXXX")
trap 'rm -f "$work/endpoint-tests"; rmdir "$work"' EXIT
profile='(version 1) (allow default) (deny network*)'
/usr/bin/sandbox-exec -p "$profile" xcrun swiftc -swift-version 6 -parse-as-library \
    "$lab/Host/PairingEndpoint.swift" "$lab/Host/PairingResolution.swift" "$lab/Host/PairingChoice.swift" \
    "$lab/Tests/Pairing/PairingEndpointTests.swift" \
    -o "$work/endpoint-tests"
/usr/bin/sandbox-exec -p "$profile" "$work/endpoint-tests"
