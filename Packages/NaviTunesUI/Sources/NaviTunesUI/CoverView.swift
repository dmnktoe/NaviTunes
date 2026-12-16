import LibraryStore
import SwiftUI

/// Quadratisches Cover aus dem Cache; zeigt bis zum Laden einen Platzhalter.
public struct CoverView: View {
    let id: String?
    let size: CoverSize
    let covers: CoverArtCache

    @State private var image: CGImage?

    public init(id: String?, size: CoverSize, covers: CoverArtCache) {
        self.id = id
        self.size = size
        self.covers = covers
    }

    public var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(1, contentMode: .fill)
            } else {
                Rectangle().fill(.quaternary)
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.largeTitle)
                            .foregroundStyle(.tertiary)
                    }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .task(id: id) {
            guard let id else {
                image = nil
                return
            }
            // Schon im Speicher: ohne Umweg und ohne Flackern anzeigen.
            image = covers.cachedImage(id: id, size: size)
            if image == nil {
                image = try? await covers.image(id: id, size: size)
            }
        }
    }
}
