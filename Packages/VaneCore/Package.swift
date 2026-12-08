// swift-tools-version: 6.4
import PackageDescription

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
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(
            name: "vane-probe",
            dependencies: ["VaneCore"]
        ),
        .testTarget(
            name: "VaneCoreTests",
            dependencies: ["VaneCore"]
        ),
    ]
)
