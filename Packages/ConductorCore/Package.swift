// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ConductorCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "ConductorCore", targets: ["ConductorCore"]),
    ],
    targets: [
        .target(name: "ConductorCore"),
        .testTarget(name: "ConductorCoreTests", dependencies: ["ConductorCore"]),
    ],
    swiftLanguageModes: [.v6]
)
