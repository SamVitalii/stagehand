// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LiveSetBuilder",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "LiveSetCore", targets: ["LiveSetCore"]),
        .executable(name: "als-gen", targets: ["als-gen"]),
    ],
    targets: [
        .target(name: "LiveSetCore"),
        .executableTarget(name: "als-gen", dependencies: ["LiveSetCore"]),
        .testTarget(name: "LiveSetCoreTests", dependencies: ["LiveSetCore"]),
    ]
)
