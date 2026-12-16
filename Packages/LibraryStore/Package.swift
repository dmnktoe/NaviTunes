// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "LibraryStore",
    platforms: [.macOS("27.0"), .iOS("27.0")],
    products: [
        .library(name: "LibraryStore", targets: ["LibraryStore"])
    ],
    dependencies: [
        .package(path: "../NavidromeKit")
    ],
    targets: [
        .target(name: "LibraryStore", dependencies: ["NavidromeKit"]),
        .testTarget(name: "LibraryStoreTests", dependencies: ["LibraryStore", "NavidromeKit"]),
    ],
    swiftLanguageModes: [.v6]
)
