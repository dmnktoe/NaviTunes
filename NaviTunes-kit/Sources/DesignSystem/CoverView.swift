import LibraryStore
import SwiftUI

public struct CoverView: View {
    let id: String?
    let size: CoverSize
    let covers: CoverArtCache

    @State private var image: CGImage?
    @Environment(\.redactionReasons) private var redactionReasons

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
                        if redactionReasons.isEmpty {
                            Image(systemName: "music.note")
                                .font(.largeTitle)
                                .foregroundStyle(.tertiary)
                        }
                    }
            }
        }
        .aspectRatio(1, contentMode: .fit)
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

