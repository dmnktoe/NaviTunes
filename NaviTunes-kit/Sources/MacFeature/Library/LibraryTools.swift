#if os(macOS)
import AppKit
import LibraryStore
import NaviTunesCore
import OSLog
import SwiftUI
import UniformTypeIdentifiers

/// Get Info, M3U export and import, and the windows that check the library (duplicates, gaps).
///
/// The track table's context menu is AppKit and has no `openWindow`; like `WindowState`, the
/// Library menu hands this object a closure that opens windows as soon as the menu is built.
@Observable
final class LibraryTools {
    static let shared = LibraryTools()

    static let mainWindow = "main"
    static let infoWindow = "track-info"
    static let duplicatesWindow = "duplicates"
    static let gapsWindow = "gaps"

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "LibraryTools")

    /// The songs the info window shows, in selection order.
    var infoIDs: [String] = []
    /// Opens a window by its ID. Set by the Library menu.
    @ObservationIgnored var openWindow: ((String) -> Void)?

    func showInfo(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        infoIDs = ids
        openWindow?(Self.infoWindow)
    }

    // MARK: - Export

    /// Saves the songs as an extended M3U8 file with their paths on the server.
    func export(_ rows: [TrackRow], name: String? = nil) {
        guard !rows.isEmpty else { return }
        let panel = NSSavePanel()
        panel.title = String(localized: "Export Playlist")
        panel.canCreateDirectories = true
        if let type = UTType(filenameExtension: "m3u8") {
            panel.allowedContentTypes = [type]
        }
        let fallback = rows.count == 1 ? rows[0].title : String(localized: "Songs")
        panel.nameFieldStringValue = Self.fileName(name ?? fallback) + ".m3u8"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(M3U.write(rows).utf8).write(to: url, options: .atomic)
            Self.log.info("Exported \(rows.count) tracks")
        } catch {
            Self.log.error("Export failed: \(String(describing: error), privacy: .private)")
            Self.alert(String(localized: "The playlist couldn’t be exported."), detail: error.localizedDescription)
        }
    }

    /// Slashes and colons can't appear in a file name on the Mac.
    private static func fileName(_ name: String) -> String {
        let cleaned = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? String(localized: "Playlist") : cleaned
    }

    // MARK: - Import

    /// Reads an M3U or M3U8 file, finds its songs in the library and creates a playlist from them.
    func importPlaylist(into session: AppModel.Session) {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Import Playlist")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        let types = ["m3u8", "m3u"].compactMap { UTType(filenameExtension: $0) }
        if !types.isEmpty { panel.allowedContentTypes = types }
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            Self.log.error("Reading a playlist file failed: \(String(describing: error), privacy: .private)")
            Self.alert(String(localized: "The file couldn’t be read."), detail: error.localizedDescription)
            return
        }
        let name = url.deletingPathExtension().lastPathComponent
        let tracks = session.content.tracks
        let playlists = session.playlists
        let open = openWindow
        Task {
            let (total, match) = await Self.match(data, in: tracks)
            Self.log.info("Import: \(match.trackIDs.count) of \(total) entries matched")
            guard total > 0 else {
                Self.alert(String(localized: "The file contains no songs."), detail: "")
                return
            }
            guard !match.trackIDs.isEmpty else {
                Self.alert(
                    String(localized: "None of the songs in the file were found in the library."),
                    detail: String(localized: "Songs are found by their path on the server, or by artist, title and duration.")
                )
                return
            }
            playlists.create(named: name, trackIDs: match.trackIDs)
            open?(Self.mainWindow)
            if !match.unmatched.isEmpty {
                Self.alert(
                    String(localized: "Not found in the library: \(match.unmatched.count) of \(total) entries."),
                    detail: Self.describe(match.unmatched)
                )
            }
        }
    }

    @concurrent
    private nonisolated static func match(_ data: Data, in tracks: [TrackRow]) async -> (Int, M3U.Match) {
        let entries = M3U.parse(data)
        return (entries.count, M3U.match(entries, in: tracks))
    }

    /// The first few entries that were not found, one per line.
    private static func describe(_ entries: [M3U.Entry]) -> String {
        let limit = 12
        var lines = entries.prefix(limit).map { (entry: M3U.Entry) -> String in
            if let artist = entry.artist, let title = entry.title { return "\(artist) – \(title)" }
            return entry.title ?? entry.location
        }
        if entries.count > limit {
            let more = entries.count - limit
            lines.append(String(localized: "… and \(more) more"))
        }
        return lines.joined(separator: "\n")
    }

    private static func alert(_ message: String, detail: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = detail
        alert.runModal()
    }

    // MARK: - Track actions in the tool windows

    /// The usual song actions (play, show album, add to playlist, …) for songs in a tool window.
    /// “Show” brings the main window forward.
    static func menuContext(trackIDs: [String], session: AppModel.Session) -> TrackMenuContext {
        let playlists = session.playlists
        let playback = session.playback
        return TrackMenuContext(
            ids: Set(trackIDs),
            ordered: { trackIDs },
            content: session.content,
            playlists: playlists,
            reveal: { selection in
                playlists.reveal = selection
                playlists.selection = .music
                LibraryTools.shared.openWindow?(LibraryTools.mainWindow)
            },
            playback: playback,
            play: { playback.play(trackIDs: trackIDs, startAt: 0) }
        )
    }
}

/// Get Info and export, in the Song menu and in the context menus built from `TrackMenuItems`.
struct LibraryToolsMenuItems: View {
    let context: TrackMenuContext?

    var body: some View {
        let isEmpty = context?.ids.isEmpty ?? true
        Divider()
        Button("Get Info") { LibraryTools.shared.showInfo(context?.ordered() ?? []) }
            .keyboardShortcut("i")
            .disabled(isEmpty)
        Button("Export as Playlist…") {
            if let context { LibraryTools.shared.export(context.content.rows(for: context.ordered())) }
        }
        .disabled(isEmpty)
    }
}

/// Import and export of playlists in the File menu.
struct PlaylistFileMenuItems: View {
    let app: AppModel

    var body: some View {
        Divider()
        Button("Import Playlist…") {
            if let session = app.session { LibraryTools.shared.importPlaylist(into: session) }
        }
        .disabled(app.session == nil)
        Button("Export Playlist…") { exportSelectedPlaylist() }
            .disabled(selectedPlaylist == nil)
    }

    /// The playlist selected in the sidebar.
    private var selectedPlaylist: PlaylistsModel.Summary? {
        guard let playlists = app.session?.playlists, case .playlist(let id)? = playlists.selection else { return nil }
        return playlists.all.first { $0.id == id }
    }

    private func exportSelectedPlaylist() {
        guard let session = app.session, let playlist = selectedPlaylist else { return }
        let rows = session.content.rows(for: session.playlists.tracks(of: playlist.id))
        LibraryTools.shared.export(rows, name: playlist.name)
    }
}
#endif
