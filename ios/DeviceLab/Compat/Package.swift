// swift-tools-version: 6.0
import Foundation
import PackageDescription

let package = Package(
    name: "PocketNative",
    platforms: [.iOS("26.5")],
    products: [
        "DeviceHubCore", "DeviceHubClient", "DeviceHubDiagnostics", "DeviceHubMedia",
        "DeviceHubPersistence", "DeviceHubTransport", "PhoneProbeCore", "CellUseRuntime"
    ].map { Product.library(name: $0, targets: [$0]) },
    dependencies: [
        .package(name: "CellUse", path: ProcessInfo.processInfo.environment["CELL_USE_ROOT"]!)
    ],
    targets: [
        .target(name: "DeviceHubCore"),
        .target(name: "DeviceHubClient", dependencies: ["DeviceHubCore"]),
        .target(name: "DeviceHubDiagnostics"),
        .target(name: "DeviceHubMedia", dependencies: ["DeviceHubCore", "DeviceHubClient"]),
        .target(name: "DeviceHubPersistence", dependencies: ["DeviceHubCore"]),
        .target(name: "DeviceHubTransport", dependencies: [
            "DeviceHubClient", "DeviceHubCore", "DeviceHubDiagnostics", "DeviceHubMedia", "DeviceHubPersistence"
        ]),
        .target(name: "PhoneProbeCore"),
        .target(name: "CellUseRuntime", dependencies: [
            .product(name: "CellUse", package: "CellUse"), "DeviceHubClient", "DeviceHubCore", "DeviceHubMedia"
        ])
    ]
)
