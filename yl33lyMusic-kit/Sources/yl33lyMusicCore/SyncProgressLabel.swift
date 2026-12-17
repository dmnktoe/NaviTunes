import LibraryStore

extension SyncProgress {
    public var label: String {
        switch phase {
        case .checking: String(localized: "Checking for changes…")
        case .artists: String(localized: "Loading artists…")
        case .albums: String(localized: "Loading albums (\(completed.formatted()))…")
        case .tracks:
            total.map { String(localized: "Loading songs (\(completed.formatted()) of \($0.formatted()))…") }
                ?? String(localized: "Loading songs (\(completed.formatted()))…")
        case .playlists: String(localized: "Loading playlists…")
        case .favorites: String(localized: "Loading favorites…")
        case .cleaningUp: String(localized: "Cleaning up…")
        }
    }
}
