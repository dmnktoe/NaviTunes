import DesignTokens
import LibraryStore
import SwiftUI

/// Ein Album als Kachel: Cover, darunter Name und Interpret. Für Raster und waagerechte Leisten.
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
                Text(album.name.isEmpty ? "Unbekanntes Album" : album.name)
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
