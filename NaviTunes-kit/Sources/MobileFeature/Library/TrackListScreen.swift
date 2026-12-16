#if os(iOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

/// A song list: the whole library or a smart list.
struct TrackListScreen: View {
    enum Source {
        /// All tracks, sortable.
        case library
        /// A smart list in its own order.
        case smartList(SmartList, SmartLists)
        /// A smart playlist defined on this device (`SmartPlaylistDefinition.id`), in its own order.
        case smartPlaylist(String)
    }

    nonisolated enum Order: String, CaseIterable, Identifiable, Sendable {
        case title, artist, album, dateAdded, playCount

        var id: String { rawValue }

        var title: String {
            switch self {
            case .title: String(localized: "Title")
            case .artist: String(localized: "Artist")
            case .album: String(localized: "Album")
            case .dateAdded: String(localized: "Recently Added")
            case .playCount: String(localized: "Most Played")
            }
        }

        var sort: TrackSort {
            switch self {
            case .title: TrackSort(.title)
            case .artist: TrackSort(.artist)
            case .album: TrackSort(.album)
            case .dateAdded: TrackSort(.dateAdded, order: .reverse)
            case .playCount: TrackSort(.playCount, order: .reverse)
            }
        }
    }

    let session: AppModel.Session
    let title: String
    let source: Source

    @AppStorage("mobileTrackOrder", store: AppProfile.defaults) private var storedOrder = Order.title.rawValue
    @State private var rows: [TrackRow] = []
    @State private var isReady = false

    private struct Inputs: Equatable {
        var revision: Int
        var order: String
        /// Contents of the smart list; empty for the library.
        var trackIDs: [String]
    }

    private var playback: Playback { session.playback }

    private var smartTrackIDs: [String] {
        switch source {
        case .library: []
        case .smartList(let list, let lists): lists.trackIDs[list] ?? []
        case .smartPlaylist(let id): session.smartPlaylists.trackIDs[id] ?? []
        }
    }

    private var smartPlaylistID: String? {
        if case .smartPlaylist(let id) = source { return id }
        return nil
    }

    /// A smart playlist shows its current name, also after it was renamed here.
    private var shownTitle: String {
        guard let id = smartPlaylistID, let definition = session.smartPlaylists.definition(id) else { return title }
        return definition.name
    }

    private var isLibrary: Bool {
        if case .library = source { true } else { false }
    }

    var body: some View {
        List {
            if !rows.isEmpty {
                Section {
                    PlayShuffleButtons(
                        play: { playback.playInOrder(rows.map(\.id)) },
                        shuffle: { playback.playShuffled(rows.map(\.id)) }
                    )
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }
            Section {
                TrackRows(rows: rows, session: session)
            } footer: {
                if !rows.isEmpty {
                    Text(Formats.count(rows.count, one: String(localized: "song"), many: String(localized: "songs")))
                        .frame(maxWidth: .infinity)
                        .padding(.top, Spacing.s)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(shownTitle)
        .toolbar {
            if isLibrary {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Sort", systemImage: "arrow.up.arrow.down") {
                        Picker("Sort By", selection: $storedOrder) {
                            ForEach(Order.allCases) { order in
                                Text(order.title).tag(order.rawValue)
                            }
                        }
                    }
                }
            }
            if let id = smartPlaylistID {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") { session.smartPlaylists.edit(id) }
                }
            }
        }
        .task(id: Inputs(revision: session.content.revision, order: storedOrder, trackIDs: smartTrackIDs)) {
            await arrange()
        }
        .overlay {
            if !isReady {
                ProgressView()
            } else if rows.isEmpty {
                emptyState
            }
        }
    }

    private func arrange() async {
        switch source {
        case .library:
            let order = Order(rawValue: storedOrder) ?? .title
            let sorted = await Self.sorted(session.content.tracks, by: order.sort)
            // Sorted differently or reloaded in the meantime; the newer computation is already running.
            guard !Task.isCancelled else { return }
            rows = sorted
        case .smartList, .smartPlaylist:
            rows = session.content.rows(for: smartTrackIDs)
        }
        isReady = true
    }

    @ViewBuilder
    private var emptyState: some View {
        switch source {
        case .library:
            ContentUnavailableView("No Songs", systemImage: "music.note")
        case .smartList(let list, _):
            ContentUnavailableView(list.title, systemImage: list.systemImage, description: Text(list.emptyDescription))
        case .smartPlaylist:
            ContentUnavailableView(
                shownTitle, systemImage: SmartPlaylists.systemImage,
                description: Text("No songs match the rules of this smart playlist.")
            )
        }
    }

    @concurrent
    private nonisolated static func sorted(_ tracks: [TrackRow], by sort: TrackSort) async -> [TrackRow] {
        tracks.sorted(using: sort)
    }
}
#endif
