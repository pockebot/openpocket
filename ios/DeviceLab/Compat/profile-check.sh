#!/bin/bash
# Use only a supplied local OpenPocket.app. Do not search for identities or devices.
set +x
set -eu
if [[ $# != 1 || -z $1 ]]; then
    echo 'FAIL: usage'
    exit 2
fi
if [[ ${OPENPOCKET_PROFILE_DEVICE_UDID+x} && -z ${OPENPOCKET_PROFILE_DEVICE_UDID:-} ]]; then
    echo 'FAIL: device-format'
    exit 2
fi
node_bin=$(command -v node) || { echo 'FAIL: runtime'; exit 2; }
script_dir=$(dirname "$0")
policy='(version 1)(allow default)(deny network*)(deny file-write*)
    (deny file-read* (regex #"/Library/(Keychains|Accounts|MobileDevice|Developer/Xcode/UserData)(/|$)"))'
result=$(
    printf '%s' "${OPENPOCKET_PROFILE_DEVICE_UDID:-}" |
        /usr/bin/env -i OP_PROFILE_SANDBOX=offline PATH=/usr/bin:/bin LC_ALL=C \
            /usr/bin/sandbox-exec -p "$policy" "$node_bin" "$script_dir/profile-check.mjs" "$1" 2>/dev/null
) || { echo 'FAIL: runtime'; exit 2; }
case "$result" in
    shared-device|matched-device) echo "PASS: offline-profile $result" ;;
    bundle|profile|signature|signer|tunnel|packet-tunnel|extra-network-extension|validity|team|prefix|identifier|development|devices|device|device-format)
        echo "FAIL: $result"; exit 1 ;;
    *) echo 'FAIL: runtime'; exit 2 ;;
esac
