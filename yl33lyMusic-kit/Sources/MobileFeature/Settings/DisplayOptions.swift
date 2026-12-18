#if os(iOS)
import DesignSystem
import SwiftUI
import Tokens
import yl33lyMusicCore

struct DisplayOptions: ViewModifier {
    @AppStorage(SettingsKey.mobileRowDensity) private var density = TrackLabelStyle.Density.regular
    @AppStorage(SettingsKey.mobileRowSubtitle) private var subtitle = TrackLabelStyle.Subtitle.artistAndAlbum
    @AppStorage(SettingsKey.mobileRowArtwork) private var showsArtwork = true
    @AppStorage(SettingsKey.mobileRowDuration) private var showsDuration = true
    @AppStorage(SettingsKey.mobileRowFavorite) private var showsFavorite = true
    @AppStorage(SettingsKey.mobileRowSeparators) private var showsSeparators = true
    @AppStorage(SettingsKey.mobileTileTitles) private var showsTileTitles = true
    @AppStorage(SettingsKey.mobileAppearance) private var appearance = Appearance.system
    @AppStorage(SettingsKey.mobileAccent) private var accent = AccentChoice.pink

    func body(content: Content) -> some View {
        content
            .tint(accent.color)
            .preferredColorScheme(appearance.colorScheme)
            .environment(
                \.trackLabelStyle,
                TrackLabelStyle(
                    density: density, subtitle: subtitle, showsArtwork: showsArtwork,
                    showsDuration: showsDuration, showsFavorite: showsFavorite
                )
            )
            .environment(\.showsRowSeparators, showsSeparators)
            .environment(\.showsTileTitles, showsTileTitles)
    }
}

extension EnvironmentValues {
    @Entry var showsRowSeparators = true
}

nonisolated enum CollectionLayout: String, CaseIterable, Identifiable, Sendable {
    case grid, list

    var id: Self { self }

    var title: String {
        switch self {
        case .grid: String(localized: "Grid")
        case .list: String(localized: "List")
        }
    }

    var systemImage: String {
        switch self {
        case .grid: "square.grid.2x2"
        case .list: "list.bullet"
        }
    }
}

enum GridColumns {
    static let automatic = 0
    static let compactChoices = [2, 3]
    static let regularChoices = [3, 4, 5, 6]

    static func items(_ count: Int, spacing: CGFloat) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: count)
    }
}

nonisolated enum PlayerBackground: String, CaseIterable, Identifiable, Sendable {
    case colors, artwork, black

    var id: Self { self }
}

nonisolated enum AccentChoice: String, CaseIterable, Identifiable, Sendable {
    case pink, red, orange, yellow, green, mint, teal, blue, indigo, purple, graphite

    var id: Self { self }

    var color: Color {
        switch self {
        case .pink: Palette.accent
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .mint: .mint
        case .teal: .teal
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .graphite: .gray
        }
    }

    var title: String {
        switch self {
        case .pink: String(localized: "Pink")
        case .red: String(localized: "Red")
        case .orange: String(localized: "Orange")
        case .yellow: String(localized: "Yellow")
        case .green: String(localized: "Green")
        case .mint: String(localized: "Mint")
        case .teal: String(localized: "Teal")
        case .blue: String(localized: "Blue")
        case .indigo: String(localized: "Indigo")
        case .purple: String(localized: "Purple")
        case .graphite: String(localized: "Graphite")
        }
    }
}

nonisolated enum Appearance: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark

    var id: Self { self }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

extension View {
    func displayOptions() -> some View {
        modifier(DisplayOptions())
    }
}
#endif
