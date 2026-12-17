#if os(iOS)
import AudioEngine
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct QueueScreen: View {
    let session: AppModel.Session

    @Environment(\.dismiss) private var dismiss

    private static let limit = 200
    private static let emptyOffset: CGFloat = 120
    private static let levelSide: CGFloat = 14

    private var playback: Playback { session.playback }

    private struct Item: Identifiable {
        let entry: Playback.Queue.Entry
        let track: TrackRow

        var id: Int { entry.id }
    }

    var body: some View {
        let upcoming = playback.queue.upcoming
        let content = session.content
        let shown = upcoming.prefix(Self.limit).compactMap { entry in
            content.row(for: entry.trackID).map { Item(entry: entry, track: $0) }
        }

        NavigationStack {
            List {
                if let current = playback.track {
                    Section {
                        TrackLabel(track: current, covers: session.covers, isCurrent: true) {
                            LiveLevelIndicator(isAnimating: playback.isPlaying)
                                .foregroundStyle(.secondary)
                                .frame(width: Self.levelSide, height: Self.levelSide)
                        }
                        .listRowBackground(Color.clear)
                    } header: {
                        sectionHeader("Now Playing")
                    }
                    .listSectionSeparator(.hidden)
                }
                if !shown.isEmpty {
                    Section {
                        ForEach(shown) { item in
                            Button {
                                playback.jump(to: item.entry.id)
                            } label: {
                                TrackLabel(track: item.track, covers: session.covers)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                        }
                        .onDelete { offsets in
                            playback.removeFromQueue(Set(offsets.map { shown[$0].entry.id }))
                        }
                        if upcoming.count > Self.limit {
                            Text("and \((upcoming.count - Self.limit).formatted()) more")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .listRowBackground(Color.clear)
                        }
                    } header: {
                        sectionHeader("Up Next") {
                            Text(verbatim: summary(shown.map(\.track), total: upcoming.count))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    .listSectionSeparator(.hidden, edges: .top)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, Spacing.xs, for: .scrollContent)
            .navigationTitle("Up Next")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear", systemImage: "trash", role: .destructive) {
                        withAnimation(Motion.standard) { playback.clearUpcoming() }
                    }
                    .disabled(upcoming.isEmpty)
                    .help("Clear")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) { dismiss() }
                }
            }
            .tint(.primary)
            .overlay {
                if shown.isEmpty {
                    ContentUnavailableView(
                        "No Upcoming Songs", systemImage: "music.note.list",
                        description: Text(emptyNote)
                    )
                    .padding(.top, Self.emptyOffset)
                }
            }
        }
    }

    private func sectionHeader(_ title: LocalizedStringKey) -> some View {
        sectionHeader(title) { EmptyView() }
    }

    private func sectionHeader(_ title: LocalizedStringKey, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Spacing.s)
            trailing()
        }
        .textCase(nil)
        .padding(.top, Spacing.s)
    }

    private func summary(_ tracks: [TrackRow], total: Int) -> String {
        let seconds = tracks.reduce(0) { $0 + $1.duration }
        return Formats.count(total, one: String(localized: "song"), many: String(localized: "songs"))
            + " · " + Formats.totalDuration(seconds: seconds)
    }

    private var emptyNote: String {
        switch playback.repeatMode {
        case .off: String(localized: "Playback ends after the current song.")
        case .all: String(localized: "After that, the queue starts over.")
        case .one: String(localized: "The current song repeats.")
        }
    }
}
#endif

