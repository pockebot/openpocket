#!/bin/bash
# Local compiler only. No devices, provisioning, cloud accounts or downloads.
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d "${TMPDIR:-/tmp}/openpocket-swift.XXXXXXXX")
src=OpenPocket/Sources
run() {
    local name=$1
    shift
    xcrun swiftc -swift-version 5 "$@" -o "$work/$name"
    /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network*)' "$work/$name"
    unlink "$work/$name"
}
run arithmetic "$src"/Core/Arithmetic.swift PlannerTests/ArithmeticTests.swift
run planner "$src"/Core/*.swift PlannerTests/PlannerTests.swift
run integration "$src"/{Core,Integrations}/*.swift IntegrationTests/DeviceIntegrationTests.swift
run transport "$src"/{Core,Integrations}/*.swift PlannerTests/TransportTests.swift
run screen "$src"/Screen/ScreenReader.swift PlannerTests/ScreenTests.swift
run skills "$src"/Skills/MobileSkill.swift PlannerTests/SkillTests.swift
run workspace "$src"/Workspace/LocalWorkspace.swift PlannerTests/WorkspaceTests.swift
run browser "$src"/Browser/BrowserPlan.swift BrowserTests/BrowserPlanTests.swift
run reader "$src"/Browser/{BrowserPlan,ReaderPage}.swift BrowserTests/ReaderTransportTests.swift
rmdir "$work"
