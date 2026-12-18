#if os(iOS)
import DesignSystem
import LibraryStore
import SwiftUI
import Tokens

struct ListFooter: View {
    let tracks: [TrackRow]
    var date: String?
    var copyright: String?

    var body: some View {
        VStack(spacing: Spacing.xxs) {
            if let date {
                Text(verbatim: date)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, Spacing.xs)
            }
            Text(Formats.count(tracks.count, one: String(localized: "song"), many: String(localized: "songs")))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            Text(verbatim: details)
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let copyright {
                Text(verbatim: copyright)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, Spacing.xs)
            }
        }
        .animation(Motion.standard, value: date)
        .animation(Motion.standard, value: copyright)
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
