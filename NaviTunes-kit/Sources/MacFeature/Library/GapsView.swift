#if os(macOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

/// The Gaps window (Library menu).
struct GapsWindow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if let session = app.session {
                GapsView(session: session)
            } else {
                ContentUnavailableView("No Library", systemImage: "music.note.list")
            }
        }
        .frame(minWidth: 560, idealWidth: 680, minHeight: 360, idealHeight: 560)
    }
}

/// What is missing in the library, one kind at a time: holes in the track numbers of albums, and
/// songs without genre, year or cover. Each line stands for an album.
struct GapsView: View {
    let session: AppModel.Session

    enum Kind: Hashable, CaseIterable, Identifiable {
        case missingTracks
        case genre
        case year
        case cover

        var id: Self { self }

        var title: String {
            switch self {
            case .missingTracks: String(localized: "Missing Tracks")
            case .genre: String(localized: "No Genre")
            case .year: String(localized: "No Year")
            case .cover: String(localized: "No Cover")
            }
        }
    }

    @State private var kind = Kind.missingTracks
    @State private var gaps: LibraryGaps?
    @State private var selection: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            Picker("Show", selection: $kind) {
                ForEach(Kind.allCases) { kind in
                    Text(verbatim: label(kind)).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(Spacing.m)
            Divider()
            results
            Divider()
            Text("Tags can’t be changed through Navidrome’s interface. Fix them in the files on the server, then sync the library.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Spacing.l)
                .padding(.vertical, Spacing.s)
        }
        .task(id: session.content.revision) {
            guard session.content.isLoaded else { return }
            let found = await Self.find(session.content.tracks)
            guard !Task.isCancelled else { return }
            gaps = found
        }
        .onChange(of: kind) { selection = [] }
        .focusedSceneValue(\.trackMenu, LibraryTools.menuContext(trackIDs: trackIDs(selection), session: session))
    }

    @concurrent
    private nonisolated static func find(_ tracks: [TrackRow]) async -> LibraryGaps {
        LibraryGaps.find(in: tracks)
    }

    // MARK: - Lists

    @ViewBuilder
    private var results: some View {
        if let gaps {
            if items(in: gaps).isEmpty {
                ContentUnavailableView("Nothing Missing", systemImage: "checkmark.circle")
            } else {
                list(items(in: gaps))
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func list(_ items: [GapItem]) -> some View {
        List(items, selection: $selection) { item in
            GapRow(item: item)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            Button("Show Album") { showAlbum(ids) }
                .disabled(ids.count != 1)
            Divider()
            TrackMenuItems(context: LibraryTools.menuContext(trackIDs: trackIDs(ids), session: session))
        } primaryAction: { ids in
            showAlbum(ids)
        }
    }

    /// One line per album (missing numbers: per disc).
    private func items(in gaps: LibraryGaps) -> [GapItem] {
        switch kind {
        case .missingTracks:
            gaps.missingTracks.map { disc in
                GapItem(
                    id: disc.id, album: disc.album, albumArtist: disc.albumArtist, albumID: disc.albumID,
                    detail: Self.missingText(disc), trackIDs: disc.trackIDs
                )
            }
        case .genre: gaps.withoutGenre.map(Self.item)
        case .year: gaps.withoutYear.map(Self.item)
        case .cover: gaps.withoutCover.map(Self.item)
        }
    }

    private static func item(_ album: LibraryGaps.AlbumTracks) -> GapItem {
        let count = album.tracks.count
        let detail = count == 1 ? String(localized: "1 song") : String(localized: "\(count) songs")
        return GapItem(
            id: album.id, album: album.album, albumArtist: album.albumArtist, albumID: album.albumID,
            detail: detail, trackIDs: album.tracks.map(\.id)
        )
    }

    private static func missingText(_ disc: LibraryGaps.MissingTracks) -> String {
        let numbers = disc.missing.map(String.init).joined(separator: ", ")
        let highest = disc.highest
        if disc.disc > 0 {
            let number = disc.disc
            return String(localized: "Disc \(number): missing \(numbers) of \(highest)")
        }
        return String(localized: "Missing \(numbers) of \(highest)")
    }

    private func label(_ kind: Kind) -> String {
        guard let gaps else { return kind.title }
        let count = switch kind {
        case .missingTracks: gaps.missingTracks.count
        case .genre: gaps.withoutGenre.count
        case .year: gaps.withoutYear.count
        case .cover: gaps.withoutCover.count
        }
        return "\(kind.title) (\(count.formatted()))"
    }

    // MARK: - Actions

    private func currentItems() -> [GapItem] {
        guard let gaps else { return [] }
        return items(in: gaps)
    }

    /// The songs of the selected lines, in list order.
    private func trackIDs(_ ids: Set<String>) -> [String] {
        guard !ids.isEmpty else { return [] }
        return currentItems().filter { ids.contains($0.id) }.flatMap(\.trackIDs)
    }

    private func showAlbum(_ ids: Set<String>) {
        guard ids.count == 1, let item = currentItems().first(where: { ids.contains($0.id) }),
              let first = item.trackIDs.first, let row = session.content.row(for: first) else { return }
        session.playlists.reveal = BrowserSelection(artistKey: row.albumArtistKey, albumID: row.albumID)
        session.playlists.selection = .music
        LibraryTools.shared.openWindow?(LibraryTools.mainWindow)
    }
}

private struct GapItem: Identifiable {
    let id: String
    let album: String
    let albumArtist: String
    let albumID: String?
    let detail: String
    let trackIDs: [String]
}

private struct GapRow: View {
    let item: GapItem

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(verbatim: item.album.isEmpty ? String(localized: "Unknown Album") : item.album)
                    .lineLimit(1)
                Text(verbatim: item.albumArtist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(verbatim: item.detail)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, Spacing.xxs)
    }
}
#endif
