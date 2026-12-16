// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NavidromeKit",
    platforms: [.macOS("27.0"), .iOS("27.0")],
    products: [
        .library(name: "NavidromeKit", targets: ["NavidromeKit"])
    ],
    targets: [
        .target(name: "NavidromeKit"),
        .testTarget(
            name: "NavidromeKitTests",
            dependencies: ["NavidromeKit"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
