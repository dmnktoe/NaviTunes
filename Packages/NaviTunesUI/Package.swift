// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NaviTunesUI",
    defaultLocalization: "en",
    platforms: [.macOS("27.0"), .iOS("27.0")],
    products: [
        .library(name: "NaviTunesUI", targets: ["NaviTunesUI"])
    ],
    dependencies: [
        .package(path: "../DesignTokens"),
        .package(path: "../LibraryStore"),
    ],
    targets: [
        .target(
            name: "NaviTunesUI",
            dependencies: ["DesignTokens", "LibraryStore"],
            resources: [.process("Resources")]
        ),
        .testTarget(name: "NaviTunesUITests", dependencies: ["NaviTunesUI"]),
    ],
    swiftLanguageModes: [.v6]
)
