#!/bin/bash
# Host-only test. Pass a local checkout of cell-use 0.1.0-alpha.2.
# Compile just the observation types and recognizer; no SwiftPM or device runtime.
set -euo pipefail
cell="${1:?Pass the path to the pinned cell-use checkout}"
shift
[[ $# -eq 0 || ( $# -eq 1 && "$1" == --sweep ) ]] || exit 2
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
        -emit-object -whole-module-optimization "$@" -o "$work/$module.o"
}
compile_module CellUse "$cell/Sources/CellUse"/Phone{Agent,ActionRunner}.swift
compile_module PhoneProbeCore "$cell/Runtime/Sources/PhoneProbeCore"/Calculator{OCR,Screen}.swift
"${compiler[@]}" -I "$work" "$work/CellUse.o" "$work/PhoneProbeCore.o" \
    "$lab/Policy"/*.swift "$lab/Tests"/*.swift -o "$work/calculator-tests"
/usr/bin/sandbox-exec -p '(version 1) (allow default) (deny network*)' "$work/calculator-tests" "$@"
