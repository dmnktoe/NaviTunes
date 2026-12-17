import LibraryStore
import SwiftUI

public struct ArtistImage: View {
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
                Circle().fill(.quaternary)
                    .overlay {
                        GeometryReader { proxy in
                            Image(systemName: "music.mic")
                                .resizable()
                                .scaledToFit()
                                .frame(width: proxy.size.width * 0.4, height: proxy.size.height * 0.4)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .foregroundStyle(.tertiary)
                        }
                    }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(.circle)
        .accessibilityHidden(true)
        .task(id: id) {
            guard let id else {
                image = nil
                return
            }
            image = covers.cachedImage(id: id, size: size)
            if image == nil {
                image = try? await covers.image(id: id, size: size)
            }
        }
    }
}
