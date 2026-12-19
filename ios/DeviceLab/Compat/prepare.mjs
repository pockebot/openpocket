// Mechanical source adapter for the Xcode 26.6 toolchain. Never touch the checkout.
// Only transform the checksum-pinned inputs below, in the generated package.
import { createHash } from "node:crypto";
import { cpSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import assert from "node:assert/strict";

const cell = resolve(process.env.CELL_USE_ROOT);
const out = resolve(process.argv[2]);
const hub = join(cell, ".build/devicehub/Packages/DeviceHubKit/Sources");
const modules = ["DeviceHubCore", "DeviceHubClient", "DeviceHubDiagnostics",
    "DeviceHubMedia", "DeviceHubPersistence", "DeviceHubTransport"];
mkdirSync(out); // Require a fresh directory.
for (const name of modules) {
    cpSync(join(hub, name), join(out, "Sources", name), {recursive: true});
}
for (const name of ["PhoneProbeCore", "CellUseRuntime", "PhoneProbeRouting"]) {
    cpSync(join(cell, "Runtime/Sources", name), join(out, "Sources", name), {recursive: true});
}
function adapt(file, expected, update) {
    const path = join(out, "Sources", file + ".swift");
    const src = readFileSync(path, "utf8");
    assert.equal(createHash("sha256").update(src).digest("hex"), expected, "Unexpected " + file);
    writeFileSync(path, "// OpenPocket adaptation: Xcode 26 explicit dependency wiring.\n" + update(src));
}

// Replace @DependencyClient with an explicit initializer. Every operation is
// mandatory: there are no test, preview or unimplemented defaults to call.
adapt("DeviceHubClient/DeviceHubClient", "92daf58dad51f7a9ac67e1e4da2233a1f49227767b95ffd1c78919e72f4c0384",
    () => `import DeviceHubCore

public struct DeviceHubClient: Sendable {
    public let pairedDevices: @Sendable () async throws -> [DeviceSummary]
    public let availability: @Sendable () -> AsyncStream<[DeviceSummary]>
    public let pair: @Sendable (PairingRequest) -> AsyncThrowingStream<PairingEvent, Error>
    public let connect: @Sendable (DeviceID) async throws -> DeviceSession
    public let forget: @Sendable (DeviceID) async throws -> Void

    public init(pairedDevices: @escaping @Sendable () async throws -> [DeviceSummary],
                availability: @escaping @Sendable () -> AsyncStream<[DeviceSummary]>,
                pair: @escaping @Sendable (PairingRequest) -> AsyncThrowingStream<PairingEvent, Error>,
                connect: @escaping @Sendable (DeviceID) async throws -> DeviceSession,
                forget: @escaping @Sendable (DeviceID) async throws -> Void) {
        self.pairedDevices = pairedDevices
        self.availability = availability
        self.pair = pair
        self.connect = connect
        self.forget = forget
    }
}
`);

adapt("DeviceHubPersistence/PairingPersistenceClient", "4c2f880b388c1c96ccee3b2cb62ccb8bacb49ece9741fd7033e91c302bedb06b",
    src => src.slice(src.indexOf("import DeviceHubCore"), src.indexOf("    public static let testValue"))
        .replace(/\/\/\/ Injectable[\s\S]+?@DependencyClient\n/, "")
        .replace("PairingPersistenceClient: DependencyKey", "PairingPersistenceClient") + "}\n");

adapt("DeviceHubClient/DeviceSession", "60008a3cc91d00a3908dfa34246072f13c4a05d76ee16a542544e7bc955a5769",
    src => src.replace("import IssueReporting", "import OSLog")
        + '\nprivate func reportIssue(_ message: StaticString) {\n'
        + '    Logger(subsystem: "ai.openpocket.mobile", category: "DeviceSession").error("\\(String(describing: message), privacy: .public)")\n}\n');

// Swift 6.3 needs the thrown type written on the closure itself, as well as
// its parameter. Keep the default verification failure and capability guard.
adapt("DeviceHubTransport/NativeSessionLifecycle", "0e55f07ade48fa2844eed4a2e7a9920600cc0849ef0fee00a1084a617b5cc680",
    src => src.replace("throws(NativeSessionFailure) -> Void = { _ in",
        "throws(NativeSessionFailure) -> Void = { (_: NativeRemoteSessionRequest) async throws(NativeSessionFailure) -> Void in"));

// VTSessionCopyProperty writes a +1 retained CF pointer, not ARC-managed
// Swift storage. Transfer it once; never change the decoder policy.
adapt("DeviceHubMedia/HEVCVideoDecoder", "e7609d2ac56a003db5e9cca359e7e50f42fc2202ad3f71b061155bb69f9936c2",
    src => src.replace("var hardwareValue: CFTypeRef?", "var hardwareValue: Unmanaged<CFTypeRef>?")
        .replace("hardwareValue as? NSNumber", "hardwareValue?.takeRetainedValue() as? NSNumber"));
adapt("PhoneProbeRouting/RoutedNativeClient", "aa9a35ebdee4d7c596f8252e2acd7bf28afd841cd53003fefcd14541e741a5c6",
    src => src.replace("VPNRouteStatus = VPNRouteCheck.status", "VPNRouteStatus = { VPNRouteCheck.status(for: $0) }"));

// Xcode compiles the route helpers into the host, not the Swift package.
cpSync(new URL("Package.swift", import.meta.url), join(out, "Package.swift"));

// Use the same sources, entitlements, private-media target and tunnel extension
// as Runtime.yml. Only substitute the local source package + arm64 archive.
const runtime = readFileSync(new URL("../Runtime.yml", import.meta.url), "utf8");
const spec = runtime
    .replace(/packages:\n[\s\S]*?\ntargets:/, "packages:\n  PocketNative:\n    path: ${OP_DEVICE_WORK}/PocketNative\ntargets:")
    .replaceAll("package: DeviceHubKit,", "package: PocketNative,")
    .replaceAll("package: CellUseNative,", "package: PocketNative,")
    .replace("${CELL_USE_ROOT}/Runtime/Sources/PhoneProbeRouting", "${OP_DEVICE_WORK}/PocketNative/Sources/PhoneProbeRouting")
    .replaceAll("${CELL_USE_ROOT}/.build/devicehub/Rust/Artifacts/", "${OP_DEVICE_WORK}/")
    .replaceAll('"27.0"', '"26.5"');
writeFileSync(join(out, "../Compat.yml"), spec, {flag: "wx"});
