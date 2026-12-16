#if os(iOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

/// “Download”, “Cancel Download” or “Remove Download” in a song's menu.
struct DownloadMenuItems: View {
    let trackID: String
    let downloads: DownloadsModel

    var body: some View {
        if downloads.isDownloaded(trackID) {
            Button("Remove Download", systemImage: "trash") {
                downloads.remove(trackIDs: [trackID])
            }
        } else if downloads.transfers[trackID] != nil {
            Button("Cancel Download", systemImage: "xmark.circle") {
                downloads.cancel(trackIDs: [trackID])
            }
        } else {
            Button("Download", systemImage: "arrow.down.circle") {
                downloads.download(trackIDs: [trackID])
            }
        }
    }
}

/// Keeps an album or playlist on the device, or no longer. While its songs load, the button shows the progress.
struct KeepOfflineButton: View {
    let isKept: Bool
    let trackIDs: [String]
    let downloads: DownloadsModel
    let setKept: (Bool) -> Void

    @State private var isConfirmingRemoval = false

    var body: some View {
        Button {
            if isKept { isConfirmingRemoval = true } else { setKept(true) }
        } label: {
            label
        }
        .disabled(!isKept && trackIDs.isEmpty)
        .accessibilityLabel(isKept ? Text("Remove Download") : Text("Download"))
        .confirmationDialog("Remove the downloaded songs?", isPresented: $isConfirmingRemoval, titleVisibility: .visible) {
            Button("Remove Download", role: .destructive) { setKept(false) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They stay on the server and can be downloaded again.")
        }
    }

    @ViewBuilder
    private var label: some View {
        if isKept, downloads.isTransferring(trackIDs) {
            ProgressView(value: downloads.progress(of: trackIDs))
                .progressViewStyle(.circular)
        } else if isKept {
            Image(systemName: "arrow.down.circle.fill")
        } else {
            Image(systemName: "arrow.down.circle")
        }
    }
}

/// The downloaded songs, grouped by album.
struct DownloadsScreen: View {
    let session: AppModel.Session

    @State private var groups: [AlbumGroup] = []
    @State private var isReady = false

    /// The downloaded songs of one album, in album order.
    nonisolated struct AlbumGroup: Sendable, Identifiable {
        var id: String
        var album: String
        var artist: String
        var tracks: [TrackRow]
    }

    private struct Inputs: Equatable {
        var revision: Int
        var downloaded: Set<String>
    }

    private var downloads: DownloadsModel { session.downloads }
    private var allTrackIDs: [String] { groups.flatMap { $0.tracks.map(\.id) } }

    var body: some View {
        List {
            if !groups.isEmpty {
                Section {
                    PlayShuffleButtons(
                        play: { session.playback.playInOrder(allTrackIDs) },
                        shuffle: { session.playback.playShuffled(allTrackIDs) }
                    )
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }
            ForEach(groups) { group in
                Section {
                    TrackRows(rows: group.tracks, session: session, numbered: true)
                } header: {
                    header(for: group)
                }
            }
            if !groups.isEmpty {
                Section {
                    Text(summary)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Downloaded")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: Inputs(revision: session.content.revision, downloaded: downloads.downloadedIDs)) {
            groups = await Self.groups(session.content.tracks, downloaded: downloads.downloadedIDs)
            isReady = true
        }
        .overlay {
            if isReady, groups.isEmpty {
                ContentUnavailableView(
                    "No Downloads", systemImage: "arrow.down.circle",
                    description: Text("Downloaded songs play without a connection. Download a song from its menu, or a whole album or playlist with the download button.")
                )
            }
        }
    }

    private func header(for group: AlbumGroup) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(group.album.isEmpty ? String(localized: "Unknown Album") : group.album)
                .font(.headline)
                .foregroundStyle(.primary)
            if !group.artist.isEmpty {
                Text(group.artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var summary: String {
        let tracks = groups.flatMap { $0.tracks }
        return Formats.summary(
            tracks: tracks.count, seconds: tracks.reduce(0) { $0 + $1.duration }, bytes: downloads.totalBytes
        )
    }

    @concurrent
    private nonisolated static func groups(_ tracks: [TrackRow], downloaded: Set<String>) async -> [AlbumGroup] {
        let kept = tracks.filter { downloaded.contains($0.id) }
        let byAlbum = Dictionary(grouping: kept) { track in track.albumID ?? ("name:" + track.album) }
        let groups = byAlbum.compactMap { key, rows -> (sortKey: String, group: AlbumGroup)? in
            let sorted = rows.sorted {
                ($0.discNumber, $0.trackNumber, $0.sortTitle) < ($1.discNumber, $1.trackNumber, $1.sortTitle)
            }
            guard let first = sorted.first else { return nil }
            let group = AlbumGroup(id: key, album: first.album, artist: first.albumArtist, tracks: sorted)
            return (first.albumArtistSort + "\u{1}" + first.albumSort + "\u{1}" + key, group)
        }
        return groups.sorted { $0.sortKey < $1.sortKey }.map { $0.group }
    }
}

/// Downloads in the settings: space used, cellular and removing everything.
struct DownloadSettingsSection: View {
    let downloads: DownloadsModel

    @AppStorage(SettingsKey.downloadOverCellular, store: AppProfile.defaults) private var overCellular = false
    @State private var isConfirmingRemoval = false

    var body: some View {
        Section {
            LabeledContent("Downloaded Songs", value: downloads.downloadedIDs.count.formatted())
            LabeledContent("Space Used", value: Formats.size(bytes: downloads.totalBytes))
            Toggle("Download over Cellular", isOn: $overCellular)
                .onChange(of: overCellular) { downloads.networkSettingChanged() }
            Button("Remove All Downloads", role: .destructive) { isConfirmingRemoval = true }
                .disabled(downloads.downloadedIDs.isEmpty && downloads.transfers.isEmpty)
                .confirmationDialog("Remove All Downloads?", isPresented: $isConfirmingRemoval, titleVisibility: .visible) {
                    Button("Remove All Downloads", role: .destructive) { downloads.removeAll() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Albums and playlists are no longer kept offline. The music on the server isn’t affected.")
                }
        } header: {
            Text("Downloads")
        } footer: {
            Text(footer)
        }
    }

    private var footer: String {
        if downloads.isWaitingForWiFi {
            return String(localized: "New songs of albums and playlists kept offline are waiting for Wi-Fi.")
        }
        return String(localized: "Albums and playlists kept offline download their new songs after every sync, only on Wi-Fi unless cellular is allowed. Songs you download yourself always start right away.")
    }
}
#endif
