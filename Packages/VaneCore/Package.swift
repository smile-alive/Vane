// swift-tools-version: 6.4
import PackageDescription

/// 和 app target 的并发设置一致，否则同一段 async 代码在两边的执行位置不同。
let swiftSettings: [SwiftSetting] = [
    "NonisolatedNonsendingByDefault", "InferIsolatedConformances", "MemberImportVisibility",
].map { .enableUpcomingFeature($0) }

let package = Package(
    name: "VaneCore",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "VaneCore", targets: ["VaneCore"]),
        .executable(name: "vane-probe", targets: ["vane-probe"]),
    ],
    targets: [
        .target(
            name: "CSensors",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .target(
            name: "VaneCore",
            dependencies: ["CSensors"],
            swiftSettings: swiftSettings,
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(
            name: "vane-probe",
            dependencies: ["VaneCore"],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "VaneCoreTests",
            dependencies: ["VaneCore"],
            swiftSettings: swiftSettings
        ),
    ]
)
