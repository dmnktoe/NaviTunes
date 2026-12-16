// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DesignTokens",
    platforms: [.macOS("27.0"), .iOS("27.0")],
    products: [
        .library(name: "DesignTokens", targets: ["DesignTokens"])
    ],
    targets: [
        .target(name: "DesignTokens")
    ],
    swiftLanguageModes: [.v6]
)
