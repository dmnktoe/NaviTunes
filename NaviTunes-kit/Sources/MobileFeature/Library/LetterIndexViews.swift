#if os(iOS)
import SwiftUI
import Tokens

struct LetterHeader: View {
    let letter: String

    var body: some View {
        Text(verbatim: letter)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

struct LetterScrubber: View {
    let letters: [String]
    let select: (String) -> Void

    @State private var current: String?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(letters, id: \.self) { letter in
                Text(verbatim: letter)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tint)
                    .frame(width: Self.width, height: Self.rowHeight)
            }
        }
        .padding(.vertical, Spacing.xs)
        .contentShape(.rect)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in pick(at: value.location.y) }
                .onEnded { _ in current = nil }
        )
        .sensoryFeedback(.selection, trigger: current)
        .accessibilityElement()
        .accessibilityLabel(Text("Section Index"))
        .accessibilityAdjustableAction { direction in
            let index = current.flatMap { letters.firstIndex(of: $0) } ?? 0
            let next = direction == .increment ? min(index + 1, letters.count - 1) : max(index - 1, 0)
            choose(letters[next])
        }
    }

    private func pick(at y: CGFloat) {
        guard !letters.isEmpty else { return }
        let index = Int((y - Spacing.xs) / Self.rowHeight)
        choose(letters[min(max(index, 0), letters.count - 1)])
    }

    private func choose(_ letter: String) {
        guard letter != current else { return }
        current = letter
        select(letter)
    }

    static let width: CGFloat = 18
    static let rowHeight: CGFloat = 15
}
#endif
