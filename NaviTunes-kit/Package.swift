// swift-tools-version: 6.2
import PackageDescription

/// The app layers (`NaviTunesCore` and the two features) run on the main actor unless a declaration
/// says otherwise, with approachable concurrency — the same settings the app targets use.
let appLayer: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
    name: "NaviTunes-kit",
    defaultLocalization: "en",
    platforms: [.macOS("27.0"), .iOS("27.0")],
    products: [
        .library(name: "Tokens", targets: ["Tokens"]),
        .library(name: "DesignSystem", targets: ["DesignSystem"]),
        .library(name: "NavidromeKit", targets: ["NavidromeKit"]),
        .library(name: "LibraryStore", targets: ["LibraryStore"]),
        .library(name: "AudioEngine", targets: ["AudioEngine"]),
        .library(name: "NaviTunesCore", targets: ["NaviTunesCore"]),
        .library(name: "MacFeature", targets: ["MacFeature"]),
        .library(name: "MobileFeature", targets: ["MobileFeature"]),
        .library(name: "WidgetFeature", targets: ["WidgetFeature"]),
    ],
    dependencies: [
        // Updates for the Mac app. Sparkle checks every update against the public key (SUPublicEDKey).
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        // MARK: - Foundation

        /// Spacing, radii, cover sizes, elevation and motion shared by both apps.
        .target(name: "Tokens"),

        /// Subsonic / OpenSubsonic client for Navidrome: requests, models, errors, keychain.
        .target(name: "NavidromeKit", resources: [.process("Resources")]),

        /// The SwiftData mirror of the library, sync, cover cache and the value rows the views use.
        .target(name: "LibraryStore", dependencies: ["NavidromeKit"]),

        /// Streaming, decoding, gapless playback and crossfade on AVAudioEngine; the play queue.
        .target(name: "AudioEngine", resources: [.process("Resources")]),

        /// Views shared by both apps: cover, album tile, song label, play and shuffle buttons, formats.
        .target(
            name: "DesignSystem",
            dependencies: ["Tokens", "LibraryStore"],
            resources: [.process("Resources")]
        ),

        /// What the iOS app leaves for its widget: the current song in the App Group. Foundation only.
        .target(name: "NowPlayingShare"),

        // MARK: - App layers

        /// The app's state, shared by Mac and iOS: account, session, library in memory, playback,
        /// playlists, smart lists, navigation, Now Playing.
        .target(
            name: "NaviTunesCore",
            dependencies: ["NavidromeKit", "LibraryStore", "AudioEngine"],
            swiftSettings: appLayer
        ),

        /// The Mac app's windows, menus and views (AppKit and SwiftUI). Compiles to nothing on iOS.
        .target(
            name: "MacFeature",
            dependencies: [
                "NaviTunesCore", "DesignSystem", "Tokens", "LibraryStore", "NavidromeKit", "AudioEngine",
                .product(name: "Sparkle", package: "Sparkle", condition: .when(platforms: [.macOS])),
            ],
            swiftSettings: appLayer
        ),

        /// The iPhone and iPad app's screens. Compiles to nothing on macOS.
        .target(
            name: "MobileFeature",
            dependencies: ["NaviTunesCore", "DesignSystem", "Tokens", "LibraryStore", "NavidromeKit", "AudioEngine", "NowPlayingShare"],
            swiftSettings: appLayer
        ),

        /// The iOS widgets (Now Playing). Linked by the widget extension, which can't use the app's
        /// model: it reads only what `NowPlayingShare` holds. Compiles to nothing on macOS.
        .target(
            name: "WidgetFeature",
            dependencies: ["Tokens", "NowPlayingShare"],
            resources: [.process("Resources")]
        ),

        // MARK: - Tests

        .testTarget(
            name: "NavidromeKitTests",
            dependencies: ["NavidromeKit"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "LibraryStoreTests", dependencies: ["LibraryStore", "NavidromeKit"]),
        .testTarget(
            name: "AudioEngineTests",
            dependencies: ["AudioEngine"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "DesignSystemTests", dependencies: ["DesignSystem"]),
        .testTarget(name: "NaviTunesCoreTests", dependencies: ["NaviTunesCore"]),
    ],
    swiftLanguageModes: [.v6]
)
