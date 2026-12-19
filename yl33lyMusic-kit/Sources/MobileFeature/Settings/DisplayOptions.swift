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
    @AppStorage(SettingsKey.mobileStillArtwork) private var holdsArtworkStill = false

    func body(content: Content) -> some View {
        content
            .tint(Palette.accent)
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
            .environment(\.holdsArtworkStill, holdsArtworkStill)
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

nonisolated enum HomeSection: String, CaseIterable, Identifiable, Sendable {
    case continueListening, randomSongs, recentlyPlayed, favorites, recentlyAdded, dailyMix, playlists, smartPlaylists, artists, decades

    var id: Self { self }

    var title: String {
        switch self {
        case .continueListening: String(localized: "Continue Listening")
        case .randomSongs: String(localized: "Random Songs")
        case .recentlyPlayed: String(localized: "Recently Played")
        case .favorites: String(localized: "Favorites")
        case .recentlyAdded: String(localized: "Recently Added")
        case .dailyMix: String(localized: "Mix of the Day")
        case .playlists: String(localized: "Playlists")
        case .smartPlaylists: String(localized: "Smart Playlists")
        case .artists: String(localized: "Artist Spotlight")
        case .decades: String(localized: "Decades")
        }
    }

    var systemImage: String {
        switch self {
        case .continueListening: "play.circle"
        case .randomSongs: "shuffle"
        case .recentlyPlayed: "clock.arrow.circlepath"
        case .favorites: "heart"
        case .recentlyAdded: "plus.square.on.square"
        case .dailyMix: "sparkles"
        case .playlists: "music.note.list"
        case .smartPlaylists: "gearshape.2"
        case .artists: "music.mic"
        case .decades: "calendar"
        }
    }
}

nonisolated struct HomeLayout: RawRepresentable, Equatable, Sendable {
    struct Entry: Identifiable, Equatable, Sendable {
        var section: HomeSection
        var isShown: Bool

        var id: HomeSection { section }
    }

    var entries: [Entry]

    init(entries: [Entry]) {
        self.entries = entries
    }

    init?(rawValue: String) {
        var seen = Set<HomeSection>()
        var entries: [Entry] = []
        for token in rawValue.split(separator: Self.separator) {
            let isHidden = token.hasPrefix(Self.hiddenMark)
            let name = isHidden ? String(token.dropFirst(Self.hiddenMark.count)) : String(token)
            guard let section = HomeSection(rawValue: name), seen.insert(section).inserted else { continue }
            entries.append(Entry(section: section, isShown: !isHidden))
        }
        for section in HomeSection.allCases where !seen.contains(section) {
            entries.append(Entry(section: section, isShown: true))
        }
        self.entries = entries
    }

    var rawValue: String {
        entries.map { ($0.isShown ? "" : Self.hiddenMark) + $0.section.rawValue }.joined(separator: String(Self.separator))
    }

    var shown: [HomeSection] { entries.filter(\.isShown).map(\.section) }

    static let standard = HomeLayout(entries: HomeSection.allCases.map { Entry(section: $0, isShown: true) })

    private static let separator: Character = ","
    private static let hiddenMark = "!"
}

nonisolated enum LibraryPage: String, CaseIterable, Identifiable, Sendable {
    case playlists, albums, compilations, artists, songs, genres, radio, settings

    var id: Self { self }

    var title: String {
        switch self {
        case .playlists: String(localized: "Playlists")
        case .albums: String(localized: "Albums")
        case .compilations: String(localized: "Compilations")
        case .artists: String(localized: "Artists")
        case .songs: String(localized: "Songs")
        case .genres: String(localized: "Genres")
        case .radio: String(localized: "Radio")
        case .settings: String(localized: "More")
        }
    }

    var systemImage: String {
        switch self {
        case .playlists: "music.note.list"
        case .albums: "square.stack"
        case .compilations: "person.2.crop.square.stack"
        case .artists: "music.mic"
        case .songs: "music.note"
        case .genres: "guitars"
        case .radio: "dot.radiowaves.left.and.right"
        case .settings: "ellipsis.circle"
        }
    }
}

nonisolated struct TabChoice: RawRepresentable, Equatable, Sendable {
    var pages: [LibraryPage]

    init(pages: [LibraryPage]) {
        self.pages = Array(pages.prefix(Self.limit))
    }

    init?(rawValue: String) {
        let names = rawValue.split(separator: Self.separator)
        let hasMore = names.contains(Substring(LibraryPage.settings.rawValue))
        var pages: [LibraryPage] = []
        for name in names {
            let page = name == "favorites" && !hasMore ? .settings : LibraryPage(rawValue: String(name))
            guard let page, !pages.contains(page) else { continue }
            pages.append(page)
        }
        self.init(pages: pages)
    }

    var rawValue: String {
        pages.map(\.rawValue).joined(separator: String(Self.separator))
    }

    static let standard = TabChoice(pages: [.playlists, .settings])
    static let limit = 3
    static let compactLimit = 2

    private static let separator: Character = ","
}

nonisolated enum PlayerBackground: String, CaseIterable, Identifiable, Sendable {
    case colors, artwork, black

    var id: Self { self }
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
