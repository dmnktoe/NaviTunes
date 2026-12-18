#if os(macOS)
import yl33lyMusicCore
import SwiftUI

enum BrowseViewMode: String, CaseIterable {
    case grid
    case list
    case coverFlow
}

enum BrowseSection {
    case artists
    case genres
    case albums

    var modeKey: String {
        switch self {
        case .artists: SettingsKey.artistViewMode
        case .genres: SettingsKey.genreViewMode
        case .albums: SettingsKey.albumViewMode
        }
    }

    var sortFieldKey: String { "\(SettingsKey.trackSortField).\(name)" }
    var sortAscendingKey: String { "\(SettingsKey.trackSortAscending).\(name)" }

    private var name: String {
        switch self {
        case .artists: "artists"
        case .genres: "genres"
        case .albums: "albums"
        }
    }

    func title(_ mode: BrowseViewMode) -> String {
        switch (self, mode) {
        case (.artists, .grid): String(localized: "Artist Cards")
        case (.artists, .list): String(localized: "Artist List")
        case (.genres, .grid): String(localized: "Genre Tiles")
        case (.genres, .list): String(localized: "Genre List")
        case (.albums, .grid): String(localized: "Album Grid")
        case (.albums, .list): String(localized: "Album List")
        case (_, .coverFlow): String(localized: "Cover Flow")
        }
    }

    func systemImage(_ mode: BrowseViewMode) -> String {
        switch (self, mode) {
        case (_, .grid): "square.grid.2x2"
        case (_, .coverFlow): "square.stack.3d.forward.dottedline"
        case (.albums, .list): "square.fill.text.grid.1x2"
        case (_, .list): "list.bullet"
        }
    }
}

extension AppStorage where Value == BrowseViewMode {
    init(_ section: BrowseSection) {
        self.init(wrappedValue: .grid, section.modeKey)
    }
}

#endif
