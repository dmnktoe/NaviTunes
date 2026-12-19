#if os(macOS)
import AudioEngine
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct SettingsView: View {
    @State private var selection = Category.general

    private enum Category: String, CaseIterable, Identifiable {
        case general, library, playback, notifications, server, storage

        var id: Self { self }

        var title: LocalizedStringKey {
            switch self {
            case .general: "General"
            case .library: "Library"
            case .playback: "Playback"
            case .notifications: "Notifications"
            case .server: "Server"
            case .storage: "Storage"
            }
        }

        var icon: String {
            switch self {
            case .general: "gearshape"
            case .library: "square.stack"
            case .playback: "play.circle"
            case .notifications: "bell"
            case .server: "server.rack"
            case .storage: "internaldrive"
            }
        }

        @ViewBuilder var pane: some View {
            switch self {
            case .general: GeneralSettings()
            case .library: LibrarySettings()
            case .playback: PlaybackSettings()
            case .notifications: NotificationSettings()
            case .server: ServerSettings()
            case .storage: StorageSettings()
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Spacing.xs) {
                ForEach(Category.allCases) { category in
                    Button {
                        selection = category
                    } label: {
                        VStack(spacing: Spacing.xs) {
                            Image(systemName: category.icon)
                                .font(.system(size: 20, weight: .medium))
                                .accessibilityHidden(true)
                            Text(category.title)
                                .font(.callout.weight(.medium))
                        }
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .padding(.horizontal, Spacing.s)
                        .foregroundStyle(selection == category ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .background {
                            if selection == category {
                                RoundedRectangle(cornerRadius: Radius.tile)
                                    .fill(.fill.tertiary)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityAddTraits(selection == category ? .isSelected : [])
                }
            }
            .padding(.horizontal, Spacing.xl)
            .padding(.vertical, Spacing.s)
            .background(.bar)
            Divider()
            ScrollView {
                selection.pane
                    .toggleStyle(.checkbox)
                    .padding(Spacing.xl)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(selection)
            .background(.fill.quaternary, in: .rect(cornerRadius: Radius.tile))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.tile).strokeBorder(.separator, lineWidth: Stroke.hairline)
                    .allowsHitTesting(false)
            }
            .padding(Spacing.l)
        }
        .frame(minWidth: 700, idealWidth: 760, minHeight: 450, idealHeight: 560)
    }
}

private struct GeneralSettings: View {
    @AppStorage(SettingsKey.showsMenuBarPlayer, store: AppProfile.defaults) private var showsMenuBarPlayer = true
    @AppStorage(SettingsKey.menuBarPlayerIcon, store: AppProfile.defaults) private var menuBarIcon = MenuBarPlayerIcon.cover
    @AppStorage(SettingsKey.menuBarShowsTitle, store: AppProfile.defaults) private var menuBarShowsTitle = true
    @State private var updater = AppUpdater.shared

    var body: some View {
        Form {
            Section {
                Toggle("Show in menu bar", isOn: $showsMenuBarPlayer)
                Picker("Menu Bar Icon", selection: $menuBarIcon) {
                    ForEach(MenuBarPlayerIcon.allCases, id: \.self) { icon in
                        Text(icon.title).tag(icon)
                    }
                }
                .disabled(!showsMenuBarPlayer)
                Toggle("Show Track Title in Menu Bar", isOn: $menuBarShowsTitle)
                    .disabled(!showsMenuBarPlayer)
            } header: {
                Text("Menu Bar Player")
            } footer: {
                Text("A small player with the current song, the controls and the next songs.")
            }
            Section("Updates") {
                if updater.isAvailable {
                    Toggle("Automatically check for updates", isOn: $updater.checksAutomatically)
                    LabeledContent("Version \(AppProfile.version)") {
                        Button("Check Now…") { updater.checkForUpdates() }
                            .disabled(!updater.canCheck)
                    }
                } else {
                    LabeledContent("Version \(AppProfile.version)") {
                        Text("This build does not check for updates.")
                            .foregroundStyle(.secondary)
                    }
                }
                Link("Release Notes", destination: AppProfile.releaseNotesURL)
                    .buttonStyle(.accentLink)
            }
        }
        .formStyle(.columns)
    }
}

private struct LibrarySettings: View {
    @AppStorage(SettingsKey.syncOnActivate) private var syncOnActivate = true
    @AppStorage(SettingsKey.showFeaturedOnlyArtists, store: AppProfile.defaults) private var showFeaturedOnlyArtists = true
    @AppStorage(SettingsKey.showPlaylistHeader, store: AppProfile.defaults) private var showsPlaylistHeader = true
    @AppStorage(SettingsKey.showMissingAlbumTracks, store: AppProfile.defaults) private var showMissingAlbumTracks = false

    var body: some View {
        Form {
            Section {
                Toggle("Check for changes when switching to yl33ly Music", isOn: $syncOnActivate)
            } header: {
                Text("Synchronization")
            } footer: {
                Text("At most every five minutes. yl33ly Music always syncs at launch.")
            }
            Section {
                Toggle("Show artists with only guest appearances", isOn: $showFeaturedOnlyArtists)
                Toggle("Show a header above playlists", isOn: $showsPlaylistHeader)
            } header: {
                Text("Appearance")
            } footer: {
                Text("Artwork, name, Play and Shuffle above playlists, smart playlists, Favorites, Most Played and the Mix of the Day.")
            }
            Section {
                Toggle("Show Missing Album Tracks", isOn: $showMissingAlbumTracks)
            } header: {
                Text(verbatim: "MusicBrainz")
            } footer: {
                Text("Show tracks you do not own by default when MusicBrainz identifies the album edition.")
            }
        }
        .formStyle(.columns)
    }
}

private struct NotificationSettings: View {
    @AppStorage(SettingsKey.backgroundNotifications) private var backgroundNotifications = true
    @AppStorage(SettingsKey.songNotifications) private var songNotifications = true

    var body: some View {
        Form {
            Section {
                Toggle("Notify me about problems in the background", isOn: $backgroundNotifications)
                Toggle("Show a notification when the song changes", isOn: $songNotifications)
            } footer: {
                Text("Only while yl33ly Music isn’t the active app. A failed sync or download shows a notification, and so does each new song, with a button for the next one.")
            }
        }
        .formStyle(.columns)
    }
}

private struct PlaybackSettings: View {
    @Environment(AppModel.self) private var app
    @State private var isConfirmingClearHistory = false
    @AppStorage(SettingsKey.crossfade) private var crossfade = false
    @AppStorage(SettingsKey.crossfadeSeconds)
    private var crossfadeSeconds = SettingsKey.defaultCrossfadeSeconds
    @AppStorage(SettingsKey.volumeAdjustment)
    private var volumeAdjustment = VolumeAdjustment.Mode.off.rawValue

    var body: some View {
        Form {
            Section {
                Toggle("Crossfade songs", isOn: $crossfade)
                LabeledContent("Duration") {
                    HStack {
                        Slider(value: $crossfadeSeconds, in: 1...12, step: 1)
                            .accessibilityLabel("Crossfade duration")
                        Text("\(Int(crossfadeSeconds)) s")
                            .monospacedDigit()
                            .frame(width: 34, alignment: .trailing)
                    }
                }
                .disabled(!crossfade)
            } header: {
                Text("Transitions")
            } footer: {
                Text("Consecutive songs from the same album are never crossfaded; they play without a gap.")
            }
            Section {
                Picker("Adjust volume", selection: $volumeAdjustment) {
                    Text("Off").tag(VolumeAdjustment.Mode.off.rawValue)
                    Text("Per Song").tag(VolumeAdjustment.Mode.track.rawValue)
                    Text("Per Album").tag(VolumeAdjustment.Mode.album.rawValue)
                }
            } header: {
                Text(verbatim: "ReplayGain")
            } footer: {
                Text("Evens out loudness differences using the ReplayGain information in the files. “Per Album” keeps the differences within an album. Songs without this information stay unchanged.")
            }
            StreamingQualitySection()
            Section {
                LabeledContent("Player") {
                    Button("Stop Playback") { app.session?.endPlayback() }
                        .disabled(app.session?.hasPlayer != true)
                }
                LabeledContent("Recently Played") {
                    Button("Clear…") { isConfirmingClearHistory = true }
                        .disabled(app.session?.content.hasRecentlyPlayed != true)
                }
            } header: {
                Text("History")
            } footer: {
                Text("Stopping ends playback and empties the queue. Clearing Recently Played empties the list and Continue Listening on this Mac; play counts on the server stay.")
            }
        }
        .formStyle(.columns)
        .confirmationDialog("Clear Recently Played?", isPresented: $isConfirmingClearHistory) {
            Button("Clear Recently Played", role: .destructive) { app.session?.content.clearRecentlyPlayed() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Play counts and Most Played aren’t affected.")
        }
        .onChange(of: crossfade) { app.session?.playback.playbackSettingsChanged() }
        .onChange(of: crossfadeSeconds) { app.session?.playback.playbackSettingsChanged() }
        .onChange(of: volumeAdjustment) { app.session?.playback.playbackSettingsChanged() }
    }
}

private struct ServerSettings: View {
    @Environment(AppModel.self) private var app
    @State private var isConfirmingSignOut = false
    @State private var servers = ServerManagement()

    var body: some View {
        Form {
            if let account = app.session?.account {
                Section("Current server") {
                    LabeledContent("Address") {
                        Text(verbatim: account.baseURL.absoluteString)
                            .multilineTextAlignment(.trailing)
                            .textSelection(.enabled)
                    }
                    LabeledContent("Username", value: account.username)
                    LabeledContent("Status", value: status)
                    LabeledContent("Account") {
                        Button("Sign Out…") { isConfirmingSignOut = true }
                            .disabled(app.isSynchronizing)
                    }
                }
                Section("Synchronization") {
                    LabeledContent("Library") {
                        Button("Sync Now") { app.refresh() }
                    }
                    LabeledContent("Local library") {
                        Button("Reload Entire Library") { app.refresh(mode: .full) }
                    }
                }
                .disabled(app.isSynchronizing)
            } else {
                Section {
                    Text("No server is set up.")
                        .foregroundStyle(.secondary)
                }
            }
            ServerListSection(management: servers)
        }
        .formStyle(.columns)
        .serverManagement(servers)
        .confirmationDialog("Sign out of the server?", isPresented: $isConfirmingSignOut) {
            Button("Sign Out") {
                Task { await app.signOut(deletingData: false) }
            }
            Button("Sign Out and Delete Local Data", role: .destructive) {
                Task { await app.signOut(deletingData: true) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The password is removed from the keychain. The music on the server is not affected.")
        }
    }

    private var status: String {
        if app.isSynchronizing { return String(localized: "Syncing…") }
        return switch app.connection {
        case .online: String(localized: "Connected")
        case .offline: String(localized: "Unreachable")
        case .unauthorized: String(localized: "Sign-in failed")
        case .unknown: String(localized: "Connecting…")
        }
    }
}

private struct StorageSettings: View {
    @Environment(AppModel.self) private var app
    @AppStorage(SettingsKey.coverCacheLimit)
    private var coverCacheLimit = SettingsKey.defaultCoverCacheLimit

    @AppStorage(SettingsKey.prefetchCovers) private var prefetchCovers = true

    @State private var coverBytes: Int?
    @State private var databaseBytes: Int?

    var body: some View {
        Form {
            Section {
                LabeledContent("Library database", value: databaseBytes.map(Formats.size) ?? "–")
                LabeledContent("Artwork", value: coverBytes.map(Formats.size) ?? "–")
            } header: {
                Text("Disk Usage")
            } footer: {
                Text("Both are copies from the server and are downloaded again when needed.")
            }
            Section {
                Toggle("Download album artwork in advance", isOn: $prefetchCovers)
                LabeledContent {
                    Button("Download Now") { app.prefetchCovers(manual: true) }
                        .disabled(app.session == nil || app.coverPrefetch != nil)
                } label: {
                    if let progress = app.coverPrefetch {
                        ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1))) {
                            Text("Artwork for \(progress.done.formatted()) of \(progress.total.formatted()) albums")
                        }
                    } else {
                        Text("All album artwork")
                    }
                }
            } header: {
                Text("Artwork")
            } footer: {
                Text(app.coverPrefetchNote ?? String(localized: "After every sync, yl33ly Music downloads the artwork of all albums instead of waiting until you browse. The album grid and Cover Flow are complete right away, even without a connection."))
            }
            Section("Artwork Cache") {
                Picker("Artwork cache limit", selection: $coverCacheLimit) {
                    Text("250 MB").tag(250)
                    Text("500 MB").tag(500)
                    Text("1 GB").tag(1000)
                    Text("2 GB").tag(2000)
                    Text("Unlimited").tag(0)
                }
                Button("Clear Artwork Cache") {
                    Task {
                        await app.session?.covers.removeAll()
                        await measure()
                    }
                }
                .disabled(app.session == nil || coverBytes == 0)
            }
            DownloadStorageSection()
        }
        .formStyle(.columns)
        .task(id: app.session?.library.location) { await measure() }
        .onChange(of: prefetchCovers) { app.prefetchCovers() }
        .onChange(of: app.coverPrefetch == nil) {
            Task { await measure() }
        }
        .onChange(of: coverCacheLimit) {
            app.pruneCoverCache()
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                await measure()
            }
        }
    }

    private func measure() async {
        guard let session = app.session else {
            coverBytes = nil
            databaseBytes = nil
            return
        }
        coverBytes = await session.covers.diskUsage()
        databaseBytes = session.library.databaseSize()
    }
}
#endif

