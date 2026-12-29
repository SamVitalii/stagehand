// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LiveSetBuilder",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "LiveSetCore", targets: ["LiveSetCore"]),
        .executable(name: "als-gen", targets: ["als-gen"]),
        .executable(name: "LiveSetBuilderApp", targets: ["LiveSetBuilderApp"]),
    ],
    targets: [
        .target(name: "LiveSetCore"),
        .executableTarget(name: "als-gen", dependencies: ["LiveSetCore"]),
        .executableTarget(name: "LiveSetBuilderApp", dependencies: ["LiveSetCore"]),
        .testTarget(name: "LiveSetCoreTests", dependencies: ["LiveSetCore"]),
    ]
)
