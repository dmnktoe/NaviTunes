#if os(macOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

/// The Duplicates window (Library menu).
struct DuplicatesWindow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if let session = app.session {
                DuplicatesView(session: session)
            } else {
                ContentUnavailableView("No Library", systemImage: "music.note.list")
            }
        }
        .frame(minWidth: 620, idealWidth: 760, minHeight: 360, idealHeight: 560)
    }
}

/// Songs that are probably the same recording, grouped, with what helps decide which copy to keep.
struct DuplicatesView: View {
    let session: AppModel.Session

    @State private var sameAlbumOnly = false
    @State private var groups: [Duplicates.Group] = []
    @State private var isSearching = true
    @State private var selection: Set<String> = []

    private struct Inputs: Hashable {
        var revision: Int
        var sameAlbumOnly: Bool
    }

    var body: some View {
        VStack(spacing: 0) {
            results
            Divider()
            footer
        }
        .task(id: Inputs(revision: session.content.revision, sameAlbumOnly: sameAlbumOnly)) {
            guard session.content.isLoaded else { return }
            isSearching = true
            let found = await Self.find(session.content.tracks, sameAlbumOnly: sameAlbumOnly)
            guard !Task.isCancelled else { return }
            groups = found
            isSearching = false
        }
        .focusedSceneValue(\.trackMenu, LibraryTools.menuContext(trackIDs: ordered(selection), session: session))
    }

    @concurrent
    private nonisolated static func find(_ tracks: [TrackRow], sameAlbumOnly: Bool) async -> [Duplicates.Group] {
        Duplicates.groups(in: tracks, sameAlbumOnly: sameAlbumOnly)
    }

    @ViewBuilder
    private var results: some View {
        if isSearching {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if groups.isEmpty {
            ContentUnavailableView("No Duplicates", systemImage: "checkmark.circle", description: Text("No two songs share title, artist and length."))
        } else {
            list
        }
    }

    private var list: some View {
        List(selection: $selection) {
            ForEach(groups) { group in
                Section {
                    ForEach(group.tracks) { track in
                        DuplicateRow(track: track)
                            .tag(track.id)
                    }
                } header: {
                    Text(verbatim: "\(group.artist) – \(group.title)")
                }
            }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            TrackMenuItems(context: LibraryTools.menuContext(trackIDs: ordered(ids), session: session))
        } primaryAction: { ids in
            session.playback.play(trackIDs: ordered(ids), startAt: 0)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.m) {
                Toggle("Same album only", isOn: $sameAlbumOnly)
                Spacer()
                Text(verbatim: summary)
                    .foregroundStyle(.secondary)
            }
            Text("NaviTunes can’t delete files on the server. Remove the copies you don’t want from the music folder, then sync the library.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s)
    }

    private var summary: String {
        let count = groups.count
        return count == 1 ? String(localized: "1 group") : String(localized: "\(count) groups")
    }

    /// The IDs in the order of the list.
    private func ordered(_ ids: Set<String>) -> [String] {
        guard !ids.isEmpty else { return [] }
        return groups.flatMap { $0.tracks.map(\.id) }.filter { ids.contains($0) }
    }
}

/// A copy: title and album, then format, bit rate, size and length, then the path on the server.
private struct DuplicateRow: View {
    let track: TrackRow

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: track.title)
                    .lineLimit(1)
                Text(verbatim: track.album)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Text(verbatim: quality)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Text(verbatim: track.path ?? "")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(track.path ?? "")
        }
        .padding(.vertical, Spacing.xxs)
    }

    private var quality: String {
        [
            TrackColumn.text(.format, track),
            TrackColumn.text(.bitRate, track),
            track.size > 0 ? Formats.size(bytes: track.size) : "",
            TrackColumn.text(.duration, track),
        ]
        .filter { !$0.isEmpty }
        .joined(separator: " · ")
    }
}
#endif
