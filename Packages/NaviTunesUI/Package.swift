// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NaviTunesUI",
    platforms: [.macOS("27.0"), .iOS("27.0")],
    products: [
        .library(name: "NaviTunesUI", targets: ["NaviTunesUI"])
    ],
    dependencies: [
        .package(path: "../DesignTokens"),
        .package(path: "../LibraryStore"),
    ],
    targets: [
        .target(name: "NaviTunesUI", dependencies: ["DesignTokens", "LibraryStore"]),
        .testTarget(name: "NaviTunesUITests", dependencies: ["NaviTunesUI"]),
    ],
    swiftLanguageModes: [.v6]
)
