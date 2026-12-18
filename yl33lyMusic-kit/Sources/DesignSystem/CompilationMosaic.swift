import LibraryStore
import SwiftUI

public struct CompilationMosaic: View {
    let coverIDs: [String]
    let covers: CoverArtCache

    public init(coverIDs: [String], covers: CoverArtCache) {
        self.coverIDs = coverIDs
        self.covers = covers
    }

    public var body: some View {
        if coverIDs.isEmpty {
            Rectangle()
                .fill(.quaternary)
                .aspectRatio(1, contentMode: .fit)
                .accessibilityHidden(true)
        } else {
            PlaylistArtwork(coverIDs: Self.tiles(coverIDs), covers: covers)
        }
    }

    public static func tiles(_ ids: [String]) -> [String] {
        switch ids.count {
        case 2: [ids[0], ids[1], ids[1], ids[0]]
        case 3: [ids[0], ids[1], ids[2], ids[0]]
        default: Array(ids.prefix(4))
        }
    }
}
