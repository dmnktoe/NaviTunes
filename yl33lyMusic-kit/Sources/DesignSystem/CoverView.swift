import LibraryStore
import SwiftUI
import Tokens

public struct CoverView: View {
    let id: String?
    let size: CoverSize
    let covers: CoverArtCache

    @State private var image: CGImage?
    @State private var isMissing = false
    @Environment(\.redactionReasons) private var redactionReasons

    public init(id: String?, size: CoverSize, covers: CoverArtCache) {
        self.id = id
        self.size = size
        self.covers = covers
        _isMissing = State(initialValue: id == nil)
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
                        if isMissing, redactionReasons.isEmpty {
                            GeometryReader { proxy in
                                Image(systemName: "music.note")
                                    .font(.system(size: proxy.size.width * Self.symbolScale, weight: .medium))
                                    .foregroundStyle(.tertiary)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                    }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .task(id: id) {
            guard let id else {
                image = nil
                isMissing = true
                return
            }
            image = covers.cachedImage(id: id, size: size)
            isMissing = false
            guard image == nil else { return }
            let loaded = try? await covers.image(id: id, size: size)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.standard) {
                image = loaded
                isMissing = loaded == nil
            }
        }
    }

    private static let symbolScale: CGFloat = 0.38
}

