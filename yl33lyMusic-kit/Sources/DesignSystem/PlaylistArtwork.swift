import LibraryStore
import SwiftUI

public struct PlaylistArtwork: View {
    let coverIDs: [String]
    let covers: CoverArtCache
    let isThumbnail: Bool

    public init(coverIDs: [String], covers: CoverArtCache, isThumbnail: Bool = false) {
        self.coverIDs = coverIDs
        self.covers = covers
        self.isThumbnail = isThumbnail
    }

    @Environment(\.redactionReasons) private var redactionReasons

    private var tileSize: CoverSize { isThumbnail ? .thumbnail : .grid }

    public var body: some View {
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

    public static func coverIDs(of rows: some Sequence<TrackRow>) -> [String] {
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
