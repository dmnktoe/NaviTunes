#if os(iOS)
import DesignSystem
import LibraryStore
import SwiftUI
import Tokens

struct ListFooter: View {
    let tracks: [TrackRow]

    var body: some View {
        VStack(spacing: Spacing.xxs) {
            Text(Formats.count(tracks.count, one: String(localized: "song"), many: String(localized: "songs")))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            Text(verbatim: details)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.l)
        .padding(.bottom, Spacing.xl)
    }

    private var details: String {
        let seconds = tracks.reduce(0) { $0 + $1.duration }
        let bytes = tracks.reduce(0) { $0 + $1.size }
        return "\(Formats.totalDuration(seconds: seconds)) · \(Formats.size(bytes: bytes))"
    }
}
#endif
