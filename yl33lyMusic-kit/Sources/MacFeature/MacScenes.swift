#if os(macOS)
import yl33lyMusicCore
import SwiftUI
import Tokens

public struct MacScenes: Scene {
    let app: AppModel

    @AppStorage(SettingsKey.showsMenuBarPlayer, store: AppProfile.defaults) private var showsMenuBarPlayer = true
    @AppStorage(SettingsKey.miniPlayerFloats, store: AppProfile.defaults) private var miniPlayerFloats = true

    public init(app: AppModel) {
        self.app = app
    }

    public var body: some Scene {
        Window("yl33ly Music", id: "main") {
            RootView()
                .environment(app)
                .tint(Palette.accent)
        }
        .defaultAppStorage(AppProfile.defaults)
        .defaultSize(width: 1120, height: 720)
        .commands {
            PlaylistCommands(app: app)
            SearchCommands()
            EqualizerCommands()
            UpdateCommands()
            MiniPlayerCommands()
            MusicViewCommands()
            TrackCommands(app: app)
            PlaybackCommands(app: app)
            LibraryCommands(app: app)
            AboutCommands()
        }

        Window("MiniPlayer", id: "mini") {
            MiniPlayerView()
                .environment(app)
                .tint(Palette.accent)
        }
        .defaultAppStorage(AppProfile.defaults)
        .windowLevel(miniPlayerFloats ? .floating : .normal)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .windowBackgroundDragBehavior(.enabled)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .defaultPosition(.topTrailing)
        .commandsRemoved()

        Window("Equalizer", id: "equalizer") {
            EqualizerView()
                .environment(app)
                .tint(Palette.accent)
        }
        .defaultAppStorage(AppProfile.defaults)
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .defaultPosition(.center)
        .commandsRemoved()

        Window("Song Info", id: LibraryTools.infoWindow) {
            TrackInfoWindow()
                .environment(app)
                .tint(Palette.accent)
        }
        .defaultAppStorage(AppProfile.defaults)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .commandsRemoved()

        Window("Duplicates", id: LibraryTools.duplicatesWindow) {
            DuplicatesWindow()
                .environment(app)
                .tint(Palette.accent)
        }
        .defaultAppStorage(AppProfile.defaults)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .commandsRemoved()

        Window("Gaps", id: LibraryTools.gapsWindow) {
            GapsWindow()
                .environment(app)
                .tint(Palette.accent)
        }
        .defaultAppStorage(AppProfile.defaults)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .commandsRemoved()

        Window("Lyrics", id: "lyrics") {
            LyricsWindow()
                .environment(app)
                .tint(Palette.accent)
        }
        .defaultAppStorage(AppProfile.defaults)
        .defaultSize(width: 360, height: 520)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .commandsRemoved()

        Window("About yl33ly Music", id: AboutWindow.id) {
            AboutWindow()
                .tint(Palette.accent)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .windowBackgroundDragBehavior(.enabled)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .defaultPosition(.center)
        .commandsRemoved()

        Settings {
            SettingsView()
                .environment(app)
                .tint(Palette.accent)
        }
        .defaultAppStorage(AppProfile.defaults)
        .defaultSize(width: 760, height: 560)

        MenuBarExtra(isInserted: $showsMenuBarPlayer) {
            MenuBarPlayerView()
                .environment(app)
                .tint(Palette.accent)
        } label: {
            MenuBarPlayerLabel(app: app)
        }
        .menuBarExtraStyle(.window)
        .defaultAppStorage(AppProfile.defaults)
    }
}

struct LibraryCommands: Commands {
    let app: AppModel

    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.libraryHistory) private var history

    private static let views: [(title: String, item: SidebarItem, symbol: String, key: KeyEquivalent)] = [
        (String(localized: "Home"), .home, "house", "1"),
        (String(localized: "Songs"), .music, "music.note", "2"),
        (String(localized: "Artists"), .artists, "music.mic", "3"),
        (String(localized: "Albums"), .albums, "square.stack", "4"),
        (String(localized: "Genres"), .genres, "music.quarternote.3", "5"),
    ]

    var body: some Commands {
        CommandMenu("Library") {
            let _ = (LibraryTools.shared.openWindow = { openWindow(id: $0) })
            libraryItems.labelStyle(.titleAndIcon)
        }
    }

    @ViewBuilder
    private var libraryItems: some View {
        Button("Back", systemImage: "chevron.backward") { history?.back() }
            .keyboardShortcut("[")
            .disabled(!(history?.canGoBack ?? false))
        Button("Forward", systemImage: "chevron.forward") { history?.forward() }
            .keyboardShortcut("]")
            .disabled(!(history?.canGoForward ?? false))

        Divider()

        ForEach(Self.views, id: \.title) { view in
            Button(view.title, systemImage: view.symbol) {
                if app.session?.playlists.selection == view.item {
                    WindowState.shared.rootRequests += 1
                } else {
                    app.session?.playlists.selection = view.item
                }
                openWindow(id: "main")
            }
            .keyboardShortcut(view.key)
            .disabled(app.session == nil)
        }

        Divider()

        Button("Sync Library", systemImage: "arrow.triangle.2.circlepath") { app.refresh() }
            .keyboardShortcut("r")
            .disabled(app.session == nil || app.isSynchronizing)
        Button("Reload Entire Library", systemImage: "arrow.clockwise") { app.refresh(mode: .full) }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(app.session == nil || app.isSynchronizing)

        Divider()

        Button("Find Duplicates", systemImage: "square.on.square") { openWindow(id: LibraryTools.duplicatesWindow) }
            .disabled(app.session == nil)
        Button("Find Gaps", systemImage: "magnifyingglass") { openWindow(id: LibraryTools.gapsWindow) }
            .disabled(app.session == nil)
    }
}
#endif

