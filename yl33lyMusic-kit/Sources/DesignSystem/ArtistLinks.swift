import LibraryStore
import SwiftUI

public struct ArtistLinks: View {
    let credits: [ArtistCredit]
    let open: (ArtistCredit) -> Void

    public init(_ credits: [ArtistCredit], open: @escaping (ArtistCredit) -> Void) {
        self.credits = credits
        self.open = open
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(credits.enumerated()), id: \.element.key) { index, credit in
                if index > 0 {
                    Text(verbatim: credits.nameSeparator)
                        .layoutPriority(1)
                }
                ArtistLink(credit: credit) { open(credit) }
            }
        }
        .lineLimit(1)
    }
}

private struct ArtistLink: View {
    let credit: ArtistCredit
    let open: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: open) {
            Text(verbatim: credit.name)
                .underline(isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        #if os(macOS)
        .pointerStyle(.link)
        #endif
        .accessibilityHint(Text("Go to Artist", bundle: .module))
    }
}
