#if os(iOS)
import DesignSystem
import LibraryStore
import SwiftUI
import Tokens

struct AlbumPeek: View {
    let album: AlbumRow
    let covers: CoverArtCache

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            ZStack {
                CoverView(id: album.coverArt, size: .grid, covers: covers)
                CoverView(id: album.coverArt, size: .large, covers: covers)
            }
            .frame(width: Self.side, height: Self.side)
            .clipShape(.rect(cornerRadius: Radius.artwork, style: .continuous))
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(verbatim: album.name.isEmpty ? String(localized: "Unknown Album") : album.name)
                    .font(.headline)
                    .lineLimit(2)
                Text(verbatim: detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, Spacing.xs)
        }
        .padding(Spacing.m)
        .frame(width: Self.side + Spacing.m * 2, alignment: .leading)
    }

    private var detail: String {
        let artist = album.artist.isEmpty ? String(localized: "Unknown Artist") : album.artist
        return album.year > 0 ? "\(artist) · \(album.year)" : artist
    }

    private static let side: CGFloat = 260
}

extension View {
    func albumContextMenu(
        _ album: AlbumRow, covers: CoverArtCache, @ViewBuilder actions: () -> some View
    ) -> some View {
        contextMenu {
            actions()
        } preview: {
            AlbumPeek(album: album, covers: covers)
        }
    }
}
#endif
