#if os(iOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct TrackListScreen: View {
    enum Source {
        case library
        case smartList(SmartList, SmartLists)
        case smartPlaylist(String)
        case selection([String])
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

        nonisolated func letterKey(_ track: TrackRow) -> String? {
            switch self {
            case .title: track.sortTitle
            case .artist: track.artistSort
            case .album: track.albumSort
            case .dateAdded, .playCount: nil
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

    @AppStorage("mobileTrackOrder") private var storedOrder = Order.title.rawValue
    @State private var rows: [TrackRow] = []
    @State private var sections: [LetterSection<TrackRow>] = []
    @State private var isReady = false

    private struct Inputs: Equatable {
        var revision: Int
        var order: String
        var trackIDs: [String]
    }

    private var playback: Playback { session.playback }

    private var sourceTrackIDs: [String] {
        switch source {
        case .library: []
        case .smartList(let list, let lists): lists.trackIDs[list] ?? []
        case .smartPlaylist(let id): session.smartPlaylists.trackIDs[id] ?? []
        case .selection(let ids): ids
        }
    }

    private var smartPlaylistID: String? {
        if case .smartPlaylist(let id) = source { return id }
        return nil
    }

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
            if sections.isEmpty {
                Section {
                    TrackRows(rows: rows, session: session)
                } footer: {
                    if !rows.isEmpty {
                        ListFooter(tracks: rows)
                    }
                }
                .listSectionSeparator(.hidden, edges: .bottom)
            } else {
                ForEach(Array(zip(sections, sectionOffsets)), id: \.0.id) { section, offset in
                    Section {
                        TrackRows(rows: section.items, session: session, queue: rows, offset: offset)
                    } header: {
                        LetterHeader(letter: section.letter)
                    }
                    .sectionIndexLabel(section.letter)
                }
                Section {
                } footer: {
                    ListFooter(tracks: rows)
                }
            }
        }
        .listStyle(.plain)
        .listSectionIndexVisibility(.visible)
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
        .task(id: Inputs(revision: session.content.revision, order: storedOrder, trackIDs: sourceTrackIDs)) {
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
            let arranged = await Self.arranged(session.content.tracks, order: order)
            guard !Task.isCancelled else { return }
            rows = arranged.rows
            sections = arranged.sections
        case .smartList, .smartPlaylist, .selection:
            rows = session.content.rows(for: sourceTrackIDs)
            sections = []
        }
        isReady = true
    }

    @ViewBuilder
    private var emptyState: some View {
        switch source {
        case .library, .selection:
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

    private var sectionOffsets: [Int] {
        var offsets: [Int] = []
        var running = 0
        for section in sections {
            offsets.append(running)
            running += section.items.count
        }
        return offsets
    }

    @concurrent
    private nonisolated static func arranged(
        _ tracks: [TrackRow], order: Order
    ) async -> (rows: [TrackRow], sections: [LetterSection<TrackRow>]) {
        let sorted = tracks.sorted(using: order.sort)
        guard let first = sorted.first, order.letterKey(first) != nil else { return (sorted, []) }
        let sections = LetterIndex.sections(sorted) { order.letterKey($0) ?? "" }
        return (sections.flatMap(\.items), sections)
    }
}
#endif

