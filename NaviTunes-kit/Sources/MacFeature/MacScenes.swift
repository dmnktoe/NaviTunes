#if os(macOS)
import NaviTunesCore
import SwiftUI

/// Every window and menu of the Mac app. The app target owns the model and the delegate and only
/// hands the model in here.
public struct MacScenes: Scene {
    let app: AppModel

    @AppStorage(SettingsKey.showsMenuBarPlayer, store: AppProfile.defaults) private var showsMenuBarPlayer = true
    @AppStorage(SettingsKey.miniPlayerFloats, store: AppProfile.defaults) private var miniPlayerFloats = true

    public init(app: AppModel) {
        self.app = app
    }

    public var body: some Scene {
        // A single window as in iTunes, no tabs.
        Window("NaviTunes", id: "main") {
            RootView()
                .environment(app)
                // The app color, even when a fixed accent color is chosen in System Settings.
                .tint(Color("AccentColor"))
        }
        .defaultAppStorage(AppProfile.defaults)
        .defaultSize(width: 1120, height: 720)
        .commands {
            PlaylistCommands(app: app)
            SearchCommands()
            // In the Window menu, the block named last appears on top.
            EqualizerCommands()
            UpdateCommands()
            MiniPlayerCommands()
            MusicViewCommands()
            TrackCommands(app: app)
            PlaybackCommands(app: app)
            LibraryCommands(app: app)
        }

        Window("MiniPlayer", id: "mini") {
            MiniPlayerView()
                .environment(app)
                .tint(Color("AccentColor"))
        }
        .defaultAppStorage(AppProfile.defaults)
        // The MiniPlayer's pin button: above all other windows or not.
        .windowLevel(miniPlayerFloats ? .floating : .normal)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .windowBackgroundDragBehavior(.enabled)
        // Whether it comes back at launch is remembered by the app itself (per profile).
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .defaultPosition(.topTrailing)
        // The app provides its own Window menu item (with show and hide).
        .commandsRemoved()

        Window("Equalizer", id: "equalizer") {
            EqualizerView()
                .environment(app)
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
        }
        .defaultAppStorage(AppProfile.defaults)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .commandsRemoved()

        Window("Duplicates", id: LibraryTools.duplicatesWindow) {
            DuplicatesWindow()
                .environment(app)
        }
        .defaultAppStorage(AppProfile.defaults)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .commandsRemoved()

        Window("Gaps", id: LibraryTools.gapsWindow) {
            GapsWindow()
                .environment(app)
        }
        .defaultAppStorage(AppProfile.defaults)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .commandsRemoved()

        Window("Lyrics", id: "lyrics") {
            LyricsWindow()
                .environment(app)
                .tint(Color("AccentColor"))
        }
        .defaultAppStorage(AppProfile.defaults)
        .defaultSize(width: 360, height: 520)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        // Opened from Controls ▸ Show Lyrics.
        .commandsRemoved()

        Settings {
            SettingsView()
                .environment(app)
        }
        .defaultAppStorage(AppProfile.defaults)

        MenuBarExtra("NaviTunes", systemImage: "music.note", isInserted: $showsMenuBarPlayer) {
            MenuBarPlayerView()
                .environment(app)
                .tint(Color("AccentColor"))
        }
        .menuBarExtraStyle(.window)
        .defaultAppStorage(AppProfile.defaults)
    }
}

/// The Library menu: the four views (⌘1 to ⌘4) and syncing with the server.
struct LibraryCommands: Commands {
    let app: AppModel

    @Environment(\.openWindow) private var openWindow

    private static let views: [(title: String, item: SidebarItem, key: KeyEquivalent)] = [
        (String(localized: "Songs"), .music, "1"), (String(localized: "Artists"), .artists, "2"),
        (String(localized: "Albums"), .albums, "3"), (String(localized: "Genres"), .genres, "4"),
    ]

    var body: some Commands {
        CommandMenu("Library") {
            // Lets the track table's context menu (AppKit) open windows.
            let _ = (LibraryTools.shared.openWindow = { openWindow(id: $0) })
            ForEach(Self.views, id: \.title) { view in
                Button(view.title) {
                    app.session?.playlists.selection = view.item
                    // From the MiniPlayer, the main window comes along.
                    openWindow(id: "main")
                }
                .keyboardShortcut(view.key)
                .disabled(app.session == nil)
            }

            Divider()

            Button("Sync Library") { app.refresh() }
                .keyboardShortcut("r")
                .disabled(app.session == nil || app.isSynchronizing)
            Button("Reload Entire Library") { app.refresh(mode: .full) }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(app.session == nil || app.isSynchronizing)

            Divider()

            Button("Find Duplicates") { openWindow(id: LibraryTools.duplicatesWindow) }
                .disabled(app.session == nil)
            Button("Find Gaps") { openWindow(id: LibraryTools.gapsWindow) }
                .disabled(app.session == nil)
        }
    }
}
#endif
