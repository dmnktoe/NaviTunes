import SwiftUI

@main
struct NaviTunesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var app = AppModel()

    var body: some Scene {
        // Ein einzelnes Fenster wie bei iTunes, keine Tabs.
        Window("NaviTunes", id: "main") {
            RootView()
                .environment(app)
                // Die App-Farbe auch dann, wenn in den Systemeinstellungen eine feste Akzentfarbe gewählt ist.
                .tint(Color("AccentColor"))
        }
        .defaultSize(width: 1120, height: 720)
        .commands {
            PlaylistCommands(app: app)
            SearchCommands()
            // Im Menü „Fenster“ steht der zuletzt genannte Block oben.
            EqualizerCommands()
            UpdateCommands()
            MiniPlayerCommands()
            MusicViewCommands()
            TrackCommands()
            PlaybackCommands(app: app)
            LibraryCommands(app: app)
        }

        Window("Mini-Player", id: "mini") {
            MiniPlayerView()
                .environment(app)
                .tint(Color("AccentColor"))
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .windowBackgroundDragBehavior(.enabled)
        // Ob er beim Start wiederkommt, merkt sich die App selbst (je Profil).
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .defaultPosition(.topTrailing)
        // Den Eintrag im Menü „Fenster“ stellt die App selbst (mit Ein- und Ausblenden).
        .commandsRemoved()

        Window("Equalizer", id: "equalizer") {
            EqualizerView()
                .environment(app)
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .defaultPosition(.center)
        .commandsRemoved()

        Settings {
            SettingsView()
                .environment(app)
        }
    }
}

/// Das Menü „Mediathek“: die vier Ansichten (⌘1 bis ⌘4) und der Abgleich mit dem Server.
struct LibraryCommands: Commands {
    let app: AppModel

    @Environment(\.openWindow) private var openWindow

    private static let views: [(title: String, item: SidebarItem, key: KeyEquivalent)] = [
        ("Musik", .music, "1"), ("Interpreten", .artists, "2"), ("Alben", .albums, "3"), ("Genres", .genres, "4"),
    ]

    var body: some Commands {
        CommandMenu("Mediathek") {
            ForEach(Self.views, id: \.title) { view in
                Button(view.title) {
                    app.session?.playlists.selection = view.item
                    // Aus dem Mini-Player heraus kommt das Hauptfenster dazu.
                    openWindow(id: "main")
                }
                .keyboardShortcut(view.key)
                .disabled(app.session == nil)
            }

            Divider()

            Button("Mediathek abgleichen") { app.refresh() }
                .keyboardShortcut("r")
                .disabled(app.session == nil || app.isSynchronizing)
            Button("Vollständig neu laden") { app.refresh(mode: .full) }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(app.session == nil || app.isSynchronizing)
        }
    }
}
