import SwiftUI
import Tokens

public struct TrackLabelStyle: Sendable, Equatable {
    public enum Density: String, CaseIterable, Identifiable, Sendable {
        case compact, regular, spacious

        public var id: Self { self }
    }

    public enum Subtitle: String, CaseIterable, Identifiable, Sendable {
        case artist, artistAndAlbum, none

        public var id: Self { self }
    }

    public var density: Density
    public var subtitle: Subtitle
    public var showsArtwork: Bool
    public var showsDuration: Bool
    public var showsFavorite: Bool

    public init(
        density: Density = .regular, subtitle: Subtitle = .artistAndAlbum, showsArtwork: Bool = true,
        showsDuration: Bool = true, showsFavorite: Bool = true
    ) {
        self.density = density
        self.subtitle = subtitle
        self.showsArtwork = showsArtwork
        self.showsDuration = showsDuration
        self.showsFavorite = showsFavorite
    }

    var artworkSide: CGFloat {
        switch density {
        case .compact: Self.compactArtwork
        case .regular: CoverMetric.row
        case .spacious: Self.spaciousArtwork
        }
    }

    var verticalPadding: CGFloat {
        switch density {
        case .compact: -Spacing.xs
        case .regular: 0
        case .spacious: Spacing.xs
        }
    }

    var titleFont: Font? { density == .compact ? .subheadline : nil }
    var subtitleFont: Font { density == .compact ? .footnote : .subheadline }

    private static let compactArtwork: CGFloat = 34
    private static let spaciousArtwork: CGFloat = 56
}

extension EnvironmentValues {
    @Entry public var trackLabelStyle = TrackLabelStyle()
    @Entry public var showsTileTitles = true
}
