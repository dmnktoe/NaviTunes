#if os(iOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

/// Entry point to the library: what's new, the four views of the collection and the smart lists.
struct LibraryHomeScreen: View {
    let session: AppModel.Session
    let smartLists: SmartLists

    @Environment(AppModel.self) private var app
    @State private var recent: [AlbumRow] = []

    private var content: LibraryContent { session.content }

    var body: some View {
        List {
            statusRows

            if !recent.isEmpty {
                Section("Recently Added") {
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: Spacing.l) {
                            ForEach(recent) { album in
                                NavigationLink(value: MobileRoute.album(album.id)) {
                                    AlbumTile(album: album, covers: session.covers)
                                        .frame(width: CoverMetric.shelf)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, Spacing.l)
                        .padding(.vertical, Spacing.s)
                    }
                    .scrollIndicators(.hidden)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }

            Section("Library") {
                NavigationLink(value: MobileRoute.albums) {
                    Label("Albums", systemImage: "square.stack")
                        .badge(content.albums.count)
                }
                NavigationLink(value: MobileRoute.artists) {
                    Label("Artists", systemImage: "music.mic")
                }
                NavigationLink(value: MobileRoute.tracks) {
                    Label("Songs", systemImage: "music.note")
                        .badge(content.tracks.count)
                }
                NavigationLink(value: MobileRoute.genres) {
                    Label("Genres", systemImage: "guitars")
                        .badge(content.browser.genres.count)
                }
                NavigationLink(value: MobileRoute.radio) {
                    Label("Radio", systemImage: "dot.radiowaves.left.and.right")
                }
                NavigationLink {
                    DownloadsScreen(session: session)
                } label: {
                    Label("Downloaded", systemImage: "arrow.down.circle")
                        .badge(session.downloads.downloadedIDs.count)
                }
            }

            Section("Smart Playlists") {
                ForEach(SmartList.allCases) { list in
                    NavigationLink(value: MobileRoute.smartList(list)) {
                        Label(list.title, systemImage: list.systemImage)
                            .badge(smartLists.count(list))
                    }
                }
                ForEach(session.smartPlaylists.definitions) { playlist in
                    SmartPlaylistLink(playlist: playlist, session: session)
                }
                Button("New Smart Playlist", systemImage: "plus") { session.smartPlaylists.createNew() }
            }

            if content.isLoaded, !content.tracks.isEmpty {
                Section {
                    Text(Formats.summary(tracks: content.tracks.count, seconds: content.totalDuration, bytes: content.totalSize))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }
        }
        .navigationTitle("Library")
        .refreshable { await app.refreshAndWait() }
        .task(id: content.revision) {
            recent = await Self.recentAlbums(content.albums)
        }
        .overlay {
            if !content.isLoaded, let error = content.loadError {
                ContentUnavailableView(
                    "Library Unavailable", systemImage: "externaldrive.badge.exclamationmark",
                    description: Text("\(error) Pull down to try again.")
                )
            } else if !content.isLoaded {
                ProgressView("Loading library…")
            } else if content.tracks.isEmpty, !app.isSynchronizing {
                ContentUnavailableView(
                    "No Music Yet", systemImage: "music.note.house",
                    description: Text("No songs were found on the server. Pull down to sync again.")
                )
            }
        }
    }

    /// Sync, connection and errors: only visible when there is something to say.
    @ViewBuilder
    private var statusRows: some View {
        if let progress = app.syncProgress {
            Section {
                HStack(spacing: Spacing.m) {
                    if let fraction = progress.fraction {
                        ProgressView(value: fraction)
                            .progressViewStyle(.circular)
                    } else {
                        ProgressView()
                    }
                    Text("Syncing library…")
                        .foregroundStyle(.secondary)
                }
            }
        }
        switch app.connection {
        case .offline(let reason):
            Section {
                Label {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text("Server Unreachable")
                        Text("You’re seeing the library as it was last loaded. \(reason)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "wifi.slash")
                        .foregroundStyle(.orange)
                }
            }
        case .unauthorized:
            Section {
                Label("The server rejected the password. Enter it again in Settings.", systemImage: "lock.trianglebadge.exclamationmark")
                    .foregroundStyle(.red)
            }
        case .unknown, .online:
            EmptyView()
        }
        if let error = app.syncError {
            Section {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
        }
    }

    /// The twenty newest albums.
    @concurrent
    private nonisolated static func recentAlbums(_ albums: [AlbumRow]) async -> [AlbumRow] {
        Array(
            albums.filter { $0.dateAdded != nil }
                .sorted { ($0.dateAdded ?? .distantPast, $0.id) > ($1.dateAdded ?? .distantPast, $1.id) }
                .prefix(20)
        )
    }
}
#endif
