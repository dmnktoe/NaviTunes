import DesignTokens
import LibraryStore
import NaviTunesUI
import SwiftUI

/// Eine Titelliste: die ganze Mediathek oder eine intelligente Liste.
struct TrackListScreen: View {
    enum Source {
        /// Alle Titel, sortierbar.
        case library
        /// Eine intelligente Liste in ihrer eigenen Reihenfolge.
        case smartList(SmartList, SmartLists)
    }

    nonisolated enum Order: String, CaseIterable, Identifiable, Sendable {
        case title, artist, album, dateAdded, playCount

        var id: String { rawValue }

        var title: String {
            switch self {
            case .title: "Titel"
            case .artist: "Interpret"
            case .album: "Album"
            case .dateAdded: "Zuletzt hinzugefügt"
            case .playCount: "Meistgespielt"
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
        /// Inhalt der intelligenten Liste; leer für die Mediathek.
        var trackIDs: [String]
    }

    private var playback: Playback { session.playback }

    private var smartTrackIDs: [String] {
        if case .smartList(let list, let lists) = source { lists.trackIDs[list] ?? [] } else { [] }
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
                    Text(Formats.count(rows.count, one: "Titel", many: "Titel"))
                        .frame(maxWidth: .infinity)
                        .padding(.top, Spacing.s)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(title)
        .toolbar {
            if isLibrary {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Sortieren", systemImage: "arrow.up.arrow.down") {
                        Picker("Sortieren nach", selection: $storedOrder) {
                            ForEach(Order.allCases) { order in
                                Text(order.title).tag(order.rawValue)
                            }
                        }
                    }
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
            // Inzwischen wurde anders sortiert oder neu geladen; die neuere Rechnung läuft schon.
            guard !Task.isCancelled else { return }
            rows = sorted
        case .smartList:
            rows = session.content.rows(for: smartTrackIDs)
        }
        isReady = true
    }

    @ViewBuilder
    private var emptyState: some View {
        switch source {
        case .library:
            ContentUnavailableView("Keine Titel", systemImage: "music.note")
        case .smartList(let list, _):
            ContentUnavailableView(list.title, systemImage: list.systemImage, description: Text(list.emptyDescription))
        }
    }

    @concurrent
    private nonisolated static func sorted(_ tracks: [TrackRow], by sort: TrackSort) async -> [TrackRow] {
        tracks.sorted(using: sort)
    }
}
