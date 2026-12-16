import DesignTokens
import LibraryStore
import NaviTunesUI
import SwiftUI

/// Einstieg in die Mediathek: was neu ist, die vier Sichten auf die Sammlung und die intelligenten Listen.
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
                Section("Zuletzt hinzugefügt") {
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

            Section("Mediathek") {
                NavigationLink(value: MobileRoute.albums) {
                    Label("Alben", systemImage: "square.stack")
                        .badge(content.albums.count)
                }
                NavigationLink(value: MobileRoute.artists) {
                    Label("Interpreten", systemImage: "music.mic")
                }
                NavigationLink(value: MobileRoute.tracks) {
                    Label("Titel", systemImage: "music.note")
                        .badge(content.tracks.count)
                }
                NavigationLink(value: MobileRoute.genres) {
                    Label("Genres", systemImage: "guitars")
                        .badge(content.browser.genres.count)
                }
            }

            Section("Intelligente Listen") {
                ForEach(SmartList.allCases) { list in
                    NavigationLink(value: MobileRoute.smartList(list)) {
                        Label(list.title, systemImage: list.systemImage)
                            .badge(smartLists.count(list))
                    }
                }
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
        .navigationTitle("Mediathek")
        .refreshable { await app.refreshAndWait() }
        .task(id: content.revision) {
            recent = await Self.recentAlbums(content.albums)
        }
        .overlay {
            if !content.isLoaded, let error = content.loadError {
                ContentUnavailableView(
                    "Mediathek nicht lesbar", systemImage: "externaldrive.badge.exclamationmark",
                    description: Text(error + " Zieh nach unten, um es erneut zu versuchen.")
                )
            } else if !content.isLoaded {
                ProgressView("Mediathek wird geladen …")
            } else if content.tracks.isEmpty, !app.isSynchronizing {
                ContentUnavailableView(
                    "Noch keine Musik", systemImage: "music.note.house",
                    description: Text("Auf dem Server wurden keine Titel gefunden. Zieh nach unten, um erneut abzugleichen.")
                )
            }
        }
    }

    /// Abgleich, Verbindung und Fehler: nur zu sehen, wenn es etwas zu sagen gibt.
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
                    Text("Mediathek wird abgeglichen …")
                        .foregroundStyle(.secondary)
                }
            }
        }
        switch app.connection {
        case .offline(let reason):
            Section {
                Label {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text("Server nicht erreichbar")
                        Text("Du siehst den zuletzt geladenen Stand. \(reason)")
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
                Label("Der Server lehnt das Passwort ab. Gib es unter „Einstellungen“ neu ein.", systemImage: "lock.trianglebadge.exclamationmark")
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

    /// Die zwanzig neuesten Alben.
    @concurrent
    private nonisolated static func recentAlbums(_ albums: [AlbumRow]) async -> [AlbumRow] {
        Array(
            albums.filter { $0.dateAdded != nil }
                .sorted { ($0.dateAdded ?? .distantPast, $0.id) > ($1.dateAdded ?? .distantPast, $1.id) }
                .prefix(20)
        )
    }
}
