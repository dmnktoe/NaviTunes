import LibraryStore
import SwiftUI
import Tokens

public struct CoverDeck: View {
    public struct Card: Identifiable, Hashable {
        public let id: String
        public let coverID: String?

        public init(id: String, coverID: String?) {
            self.id = id
            self.coverID = coverID
        }
    }

    let cards: [Card]
    let covers: CoverArtCache
    let side: CGFloat
    let showsGlow: Bool
    let isPressed: Bool

    public init(cards: [Card], covers: CoverArtCache, side: CGFloat, showsGlow: Bool, isPressed: Bool = false) {
        self.cards = cards
        self.covers = covers
        self.side = side
        self.showsGlow = showsGlow
        self.isPressed = isPressed
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public var body: some View {
        ZStack(alignment: .leading) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                let step = Double(index)
                cover(card.coverID)
                    .overlay {
                        RoundedRectangle(cornerRadius: Radius.artwork, style: .continuous)
                            .fill(.black.opacity(step * Self.dimStep))
                    }
                    .scaleEffect(1 - step * Self.scaleStep, anchor: .trailing)
                    .offset(x: side * Self.peekShare * step)
                    .elevation(index == 0 ? .artwork : .tile)
                    .zIndex(-step)
            }
        }
        .frame(width: side + side * Self.peekShare * Double(max(cards.count - 1, 0)), height: side, alignment: .leading)
        .background(alignment: .leading) {
            if showsGlow, let front = cards.first?.coverID {
                CoverView(id: front, size: .grid, covers: covers)
                    .frame(width: side, height: side)
                    .blur(radius: Self.glowBlur)
                    .opacity(Self.glowOpacity)
            }
        }
        .scaleEffect(isPressed ? Self.pressedScale : 1)
        .animation(Motion.quick, value: isPressed)
        .animation(reduceMotion ? nil : Motion.notice, value: cards)
        .accessibilityHidden(true)
    }

    private func cover(_ id: String?) -> some View {
        CoverView(id: id, size: .grid, covers: covers)
            .frame(width: side, height: side)
            .background(.background)
            .clipShape(.rect(cornerRadius: Radius.artwork, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.artwork, style: .continuous)
                    .strokeBorder(.white.opacity(Self.edgeOpacity), lineWidth: Stroke.hairline)
            }
    }

    private static let peekShare: CGFloat = 0.4
    private static let scaleStep = 0.1
    private static let dimStep = 0.14
    private static let pressedScale: CGFloat = 0.97
    private static let glowBlur: CGFloat = 40
    private static let glowOpacity = 0.5
    private static let edgeOpacity = 0.14
}
