#if os(macOS)
import AudioEngine
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct QueueList: View {
    let playback: Playback
    let content: LibraryContent

    private static let limit = 200
    private static let width: CGFloat = 320
    private static let listHeight: CGFloat = 340
    private static let headerHeight: CGFloat = 40

    var body: some View {
        let upcoming = playback.queue.upcoming
        let shown = Array(upcoming.prefix(Self.limit))
        let rows = Dictionary(content.rows(for: Set(shown.map(\.trackID))).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Up Next")
                    .font(.headline)
                Spacer()
                if !upcoming.isEmpty {
                    Button("Clear") { playback.clearUpcoming() }
                        .buttonStyle(.borderless)
                }
            }
            .frame(minHeight: Self.headerHeight)
            .padding(.horizontal, Spacing.l)

            if shown.isEmpty {
                ContentUnavailableView(
                    "No Upcoming Songs", systemImage: "music.note.list",
                    description: Text(emptyNote)
                )
                .padding(.top, Spacing.s)
                .padding(.bottom, Spacing.xl)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                Divider()
                List {
                    ForEach(shown) { entry in
                        QueueRow(track: rows[entry.trackID])
                            .contentShape(.rect)
                            .onTapGesture(count: 2) { playback.jump(to: entry.id) }
                            .symbolContextMenu {
                                Button("Play Now", systemImage: "play.fill") { playback.jump(to: entry.id) }
                                Button("Remove from Up Next", systemImage: "minus.circle") { playback.removeFromQueue([entry.id]) }
                            }
                    }
                    if upcoming.count > shown.count {
                        Text("and \((upcoming.count - shown.count).formatted()) more")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .listStyle(.inset)
                .frame(height: Self.listHeight)
            }
        }
        .frame(width: Self.width)
    }

    private var emptyNote: String {
        switch playback.repeatMode {
        case .off: String(localized: "Playback stops after the current song.")
        case .all: String(localized: "After that, the queue starts again from the beginning.")
        case .one: String(localized: "The current song repeats.")
        }
    }
}

private struct QueueRow: View {
    let track: TrackRow?

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(track?.title ?? String(localized: "Unknown Song"))
                Text([track?.artist, track?.album].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " — "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            Text(Formats.trackTime(seconds: track?.duration ?? 0))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
#endif

