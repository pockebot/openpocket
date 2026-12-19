#!/bin/bash
# Build against installed Swift and two pinned local CellUse source files.
# No account, API request, app, phone, or package manager is involved.
set -euo pipefail
umask 077
lab=$(cd "$(dirname "$0")/.." && pwd -P)
cell=$(cd "${1:?Pass a local cell-use checkout}" && pwd -P)
[[ "$(git -C "$cell" rev-parse HEAD)" == e2e9b7aab1d84741396a11d5ec0a1c218f222e8c ]]
[[ -z "$(git -C "$cell" status --porcelain -- Sources/CellUse/Phone{Agent,ActionRunner}.swift)" ]]
work=$(mktemp -d /private/tmp/openpocket-vision.XXXXXXXX)
cleanup() {
    [[ "$work" =~ ^/private/tmp/openpocket-vision\.[[:alnum:]]{8}$ && ! -L "$work" ]] || return 1
    rm -r "$work"
}
trap cleanup EXIT
swift=(xcrun --sdk macosx swiftc -swift-version 6 -parse-as-library)
"${swift[@]}" -module-name CellUse -emit-module -emit-module-path "$work/CellUse.swiftmodule" \
    -whole-module-optimization -emit-object "$cell/Sources/CellUse"/Phone{Agent,ActionRunner}.swift -o "$work/CellUse.o"
"${swift[@]}" -I "$work" "$work/CellUse.o" "$lab/Visual/"*.swift "$lab/VisualTests/"*.swift -o "$work/visual-tests"
shift
[[ $# -le 1 ]] || exit 2
/usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network*)' "$work/visual-tests" "$@"
