import DesignTokens
import LibraryStore
import SwiftUI

/// An album as a tile: cover, with name and artist below. For grids and horizontal shelves.
public struct AlbumTile: View {
    let album: AlbumRow
    let covers: CoverArtCache

    public init(album: AlbumRow, covers: CoverArtCache) {
        self.album = album
        self.covers = covers
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s - Spacing.xxs) {
            CoverView(id: album.coverArt, size: .grid, covers: covers)
                .clipShape(.rect(cornerRadius: Radius.tile))
                .elevation(.tile)
            VStack(alignment: .leading, spacing: 1) {
                Text(album.name.isEmpty ? String(localized: "Unknown Album", bundle: .module) : album.name)
                    .font(.subheadline.weight(.medium))
                Text(album.artist)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
