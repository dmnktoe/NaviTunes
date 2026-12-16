import Foundation
import NavidromeKit
import SwiftData
@testable import LibraryStore

/// Ein simulierter Server plus ein frischer Spiegel in einem temporären Ordner.
final class Harness: Sendable {
    static let configuration = ServerConfiguration(
        baseURL: URL(string: "https://musik.example.com")!, username: "anna", password: "geheim"
    )

    let server: FakeNavidrome
    let client: SubsonicClient
    let root: URL
    let location: LibraryLocation
    let library: Library

    init(_ fake: FakeLibrary = .small, pageSize: Int = 500) throws {
        server = FakeNavidrome(fake)
        client = SubsonicClient(configuration: Self.configuration, transport: server)
        root = URL.temporaryDirectory.appending(path: "NaviTunesTests-\(UUID().uuidString)")
        location = LibraryLocation(configuration: Self.configuration, root: root)
        library = try Library(location: location, pageSize: pageSize)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult
    func sync(_ mode: SyncMode = .automatic) async throws -> SyncSummary {
        try await library.synchronize(using: client, mode: mode)
    }

    // Jede Abfrage mit frischem Kontext: so sieht der Test, was wirklich auf der Platte steht.

    func tracks() throws -> [LibraryTrack] {
        try ModelContext(library.container).fetch(FetchDescriptor<LibraryTrack>(sortBy: [SortDescriptor(\.id)]))
    }

    func track(_ id: String) throws -> LibraryTrack? {
        try ModelContext(library.container)
            .fetch(FetchDescriptor<LibraryTrack>(predicate: #Predicate { $0.id == id })).first
    }

    func albums() throws -> [LibraryAlbum] {
        try ModelContext(library.container).fetch(FetchDescriptor<LibraryAlbum>(sortBy: [SortDescriptor(\.id)]))
    }

    func album(_ id: String) throws -> LibraryAlbum? {
        try ModelContext(library.container)
            .fetch(FetchDescriptor<LibraryAlbum>(predicate: #Predicate { $0.id == id })).first
    }

    func artists() throws -> [LibraryArtist] {
        try ModelContext(library.container).fetch(FetchDescriptor<LibraryArtist>(sortBy: [SortDescriptor(\.id)]))
    }

    func genres() throws -> [LibraryGenre] {
        try ModelContext(library.container).fetch(FetchDescriptor<LibraryGenre>(sortBy: [SortDescriptor(\.name)]))
    }

    func playlists() throws -> [LibraryPlaylist] {
        try ModelContext(library.container).fetch(FetchDescriptor<LibraryPlaylist>(sortBy: [SortDescriptor(\.id)]))
    }

    func state() throws -> LibraryState? {
        try ModelContext(library.container).fetch(FetchDescriptor<LibraryState>()).first
    }
}
