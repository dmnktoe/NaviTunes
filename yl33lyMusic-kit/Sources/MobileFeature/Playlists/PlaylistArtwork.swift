#if os(iOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI

struct PlaylistArtwork: View {
    let coverIDs: [String]
    let covers: CoverArtCache
    var isThumbnail = false

    @Environment(\.redactionReasons) private var redactionReasons

    private var tileSize: CoverSize { isThumbnail ? .thumbnail : .grid }

    var body: some View {
        Group {
            if coverIDs.count == 4 {
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        CoverView(id: coverIDs[0], size: tileSize, covers: covers)
                        CoverView(id: coverIDs[1], size: tileSize, covers: covers)
                    }
                    GridRow {
                        CoverView(id: coverIDs[2], size: tileSize, covers: covers)
                        CoverView(id: coverIDs[3], size: tileSize, covers: covers)
                    }
                }
            } else if let first = coverIDs.first {
                CoverView(id: first, size: isThumbnail ? .grid : .large, covers: covers)
            } else {
                Rectangle()
                    .fill(.quaternary)
                    .overlay {
                        if redactionReasons.isEmpty {
                            Image(systemName: "music.note.list")
                                .font(isThumbnail ? .title3 : .largeTitle)
                                .foregroundStyle(.secondary)
                        }
                    }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    static func coverIDs(of rows: some Sequence<TrackRow>) -> [String] {
        var seen = Set<String>()
        var ids: [String] = []
        for row in rows {
            guard let cover = row.coverArt, seen.insert(cover).inserted else { continue }
            ids.append(cover)
            if ids.count == 4 { break }
        }
        return ids
    }
}
#endif
