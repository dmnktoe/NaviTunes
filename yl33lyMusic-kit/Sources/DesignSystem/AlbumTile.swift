import Tokens
import LibraryStore
import SwiftUI

public struct AlbumTile<CoverOverlay: View>: View {
    let album: AlbumRow
    let covers: CoverArtCache
    let coverOverlay: CoverOverlay

    public init(album: AlbumRow, covers: CoverArtCache, @ViewBuilder coverOverlay: () -> CoverOverlay) {
        self.album = album
        self.covers = covers
        self.coverOverlay = coverOverlay()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s - Spacing.xxs) {
            CoverView(id: album.coverArt, size: .grid, covers: covers)
                .clipShape(.rect(cornerRadius: Radius.tile))
                .elevation(.tile)
                .overlay(alignment: .bottomTrailing) { coverOverlay }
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

extension AlbumTile where CoverOverlay == EmptyView {
    public init(album: AlbumRow, covers: CoverArtCache) {
        self.init(album: album, covers: covers) { EmptyView() }
    }
}

