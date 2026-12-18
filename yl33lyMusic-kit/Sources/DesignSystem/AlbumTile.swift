import Tokens
import LibraryStore
import SwiftUI

public struct AlbumTile: View {
    let album: AlbumRow
    let covers: CoverArtCache

    @Environment(\.showsTileTitles) private var showsTitles

    public init(album: AlbumRow, covers: CoverArtCache) {
        self.album = album
        self.covers = covers
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s - Spacing.xxs) {
            CoverView(id: album.coverArt, size: .grid, covers: covers)
                .clipShape(.rect(cornerRadius: Radius.tile))
                .elevation(.tile)
            if showsTitles {
                VStack(alignment: .leading, spacing: 1) {
                    Text(name)
                        .font(.subheadline.weight(.medium))
                    Text(album.artist)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(name), \(album.artist)"), isEnabled: !showsTitles)
        .accessibilityAddTraits(.isButton)
    }

    private var name: String {
        album.name.isEmpty ? String(localized: "Unknown Album", bundle: .module) : album.name
    }
}
