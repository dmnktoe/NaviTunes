// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NavidromeKit",
    defaultLocalization: "en",
    platforms: [.macOS("27.0"), .iOS("27.0")],
    products: [
        .library(name: "NavidromeKit", targets: ["NavidromeKit"])
    ],
    targets: [
        .target(name: "NavidromeKit", resources: [.process("Resources")]),
        .testTarget(
            name: "NavidromeKitTests",
            dependencies: ["NavidromeKit"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
