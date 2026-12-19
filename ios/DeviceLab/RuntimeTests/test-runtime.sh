#!/bin/bash
# Offline macOS checks. Inputs: local checkout and an existing Compat/prepare.mjs output.
set -euo pipefail
umask 077
[[ $# -eq 1 && -n "${CELL_USE_ROOT:-}" ]] || {
    echo "Usage: CELL_USE_ROOT=/path/to/cell-use bash $0 /path/to/PocketNative" >&2
    exit 2
}
lab=$(cd "$(dirname "$0")/.." && pwd -P)
cell=$(cd "$CELL_USE_ROOT" && pwd -P)
base=$(cd "$1" && pwd -P)
[[ -f "$base/Package.swift" && -d "$base/Sources/PhoneProbeRouting" ]]
work=$(mktemp -d /private/tmp/openpocket-runtime.XXXXXXXX)
cleanup() {
    [[ "$work" =~ ^/private/tmp/openpocket-runtime\.[[:alnum:]]{8}$ && ! -L "$work" ]] || return 1
    rm -r "$work"
}
trap cleanup EXIT
cd "$work"
export TMPDIR="$work" CLANG_MODULE_CACHE_PATH="$work/modules"
profile="(version 1)(allow default)(deny network*)(deny file-write*)\
(allow file-write* (subpath \"$work\") (literal \"/dev/null\") (literal \"/dev/stdout\") (literal \"/dev/stderr\"))"
offline() { /usr/bin/sandbox-exec -p "$profile" "$@"; }

# Use the reviewed upstream tests only. Do not run a package manifest, resolve
# dependencies, include a live client or build a network extension.
pin=e2e9b7aab1d84741396a11d5ec0a1c218f222e8c
[[ "$(offline git -C "$cell" rev-parse HEAD)" == "$pin" ]]
changes=$(offline git --no-optional-locks -C "$cell" status --porcelain --ignored --untracked-files=all \
    -- Sources/CellUse Runtime/Sources/CellUseRuntime Runtime/Sources/PhoneProbeCore Runtime/Tests)
[[ -z "$changes" ]] || { echo "Modified or extra CellUse sources; refusing to run." >&2; exit 1; }
for mod in PhoneProbeCore CellUseRuntime; do
    offline diff -qr "$base/Sources/$mod" "$cell/Runtime/Sources/$mod"
done

developer=$(offline xcode-select -p)
frameworks="$developer/Platforms/MacOSX.platform/Developer/Library/Frameworks"
plugins="$developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/host/plugins/testing"
swift() {
    offline xcrun --sdk macosx swiftc -swift-version 6 -parse-as-library -enable-testing \
        -whole-module-optimization -package-name PocketNative -target arm64-apple-macosx26.0 \
        -I . -F "$frameworks" -plugin-path "$plugins" "$@"
}
for mod in CellUse DeviceHubCore DeviceHubDiagnostics PhoneProbeCore DeviceHubClient \
    DeviceHubPersistence DeviceHubMedia DeviceHubTransport CellUseRuntime PhoneProbeRouting \
    CellUseRuntimeTests PhoneProbeCoreTests PhoneProbeRoutingTests; do
    case "$mod" in
        CellUse) src="$cell/Sources/CellUse" ;;
        *Tests) src="$cell/Runtime/Tests/$mod" ;;
        *) src="$base/Sources/$mod" ;;
    esac
    swift -emit-module -emit-object -module-name "$mod" "$src"/*.swift -o "$mod.o"
done
swift -Xlinker -rpath -Xlinker "$frameworks" -o RuntimeChecks *.o \
    "$lab/Host/CalculatorFeed.swift" "$lab/Host/LiveFrameGate.swift" \
    "$lab/Policy/CalculatorAgent.swift" "$lab/Policy/CalculatorLabels.swift" "$lab/Policy/DigitGlyphs.swift" \
    "$lab/Policy/CalculatorColumns.swift" \
    "$lab/Visual/"*.swift "$lab/VisualTests/VisualFrameTests.swift" \
    "$lab/Tests/CalculatorFixture.swift" "$lab/RuntimeTests/"*.swift
offline ./RuntimeChecks --no-parallel
