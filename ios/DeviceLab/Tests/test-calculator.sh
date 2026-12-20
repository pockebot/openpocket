#!/bin/bash
# Host-only test. Pass a local checkout of cell-use 0.1.0-alpha.2.
# Compile just the observation types and recognizer; no SwiftPM or device runtime.
set -euo pipefail
cell="${1:?Pass the path to the pinned cell-use checkout}"
shift
# Optional: --first-step 42 < /path/to/cleared-calculator.png
# Accept an explicit PNG on stdin only. No screenshot path in process arguments.
[[ $# -eq 0 || ( $# -eq 1 && "$1" == --sweep ) || ( $# -eq 2 && ( "$1" == --first-step || "$1" == --live-step ) ) ]] || exit 2
profile='(version 1) (allow default) (deny network*)'
if [[ $# -eq 2 ]]; then
    [[ ! -t 0 && "$2" =~ ^[2345789][0-9]$ ]] || exit 2
    [[ "$(git -C "$cell" rev-parse HEAD)" == e2e9b7aab1d84741396a11d5ec0a1c218f222e8c ]]
    [[ -z "$(git -C "$cell" status --porcelain -- Sources/CellUse Runtime/Sources/PhoneProbeCore)" ]]
    profile+=' (deny file-write*)'
fi
lab="$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/openpocket-calculator.XXXXXXXX")
cleanup() {
    for module in CellUse PhoneProbeCore; do
        rm -f "$work/$module".{o,swiftmodule,swiftdoc,swiftsourceinfo,abi.json}
    done
    rm -f "$work/calculator-tests"
    rmdir "$work"
}
trap cleanup EXIT

compiler=(xcrun swiftc -swift-version 5 -parse-as-library)
compile_module() {
    local module=$1
    shift
    "${compiler[@]}" -module-name "$module" -emit-module -emit-module-path "$work/$module.swiftmodule" \
        -emit-object -whole-module-optimization "$@" -o "$work/$module.o" </dev/null
}
compile_module CellUse "$cell/Sources/CellUse"/Phone{Agent,ActionRunner}.swift
compile_module PhoneProbeCore "$cell/Runtime/Sources/PhoneProbeCore"/Calculator{OCR,Screen}.swift
"${compiler[@]}" -I "$work" "$work/CellUse.o" "$work/PhoneProbeCore.o" \
    "$lab/Policy"/*.swift "$lab/Visual/VisualFrame.swift" "$lab/Tests"/*.swift -o "$work/calculator-tests" </dev/null
/usr/bin/sandbox-exec -p "$profile" "$work/calculator-tests" "$@"
