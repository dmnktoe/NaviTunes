import LibraryStore
import SwiftUI
import Tokens

public struct GenreTile: Sendable, Identifiable, Equatable {
    public let name: String
    public let coverArt: String?

    public var id: String { name }

    public init(name: String, coverArt: String?) {
        self.name = name
        self.coverArt = coverArt
    }

    @concurrent
    public static func tiles(genres: [String], albums: [AlbumRow], seed: Int = dayOfEra()) async -> [GenreTile] {
        var songs: [String: Int] = [:]
        var candidates: [String: [String]] = [:]
        for album in albums {
            for genre in album.genres {
                songs[genre, default: 0] += album.songCount
                if let cover = album.coverArt { candidates[genre, default: []].append(cover) }
            }
        }
        let ordered = genres.sorted { (songs[$0] ?? 0, $1) > (songs[$1] ?? 0, $0) }
        let covers = assignCovers(genres: ordered, candidates: candidates, seed: seed)
        return ordered.map { GenreTile(name: $0, coverArt: covers[$0]) }
    }

    public nonisolated static func assignCovers(genres: [String], candidates: [String: [String]], seed: Int) -> [String: String] {
        var used: Set<String> = []
        var assigned: [String: String] = [:]
        for genre in genres {
            let shuffled = Set(candidates[genre] ?? []).sorted { (mix($0, seed), $0) < (mix($1, seed), $1) }
            guard let cover = shuffled.first(where: { !used.contains($0) }) ?? shuffled.first else { continue }
            used.insert(cover)
            assigned[genre] = cover
        }
        return assigned
    }

    public nonisolated static func dayOfEra(_ date: Date = .now) -> Int {
        Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
    }

    private nonisolated static func mix(_ text: String, _ seed: Int) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325 ^ UInt64(bitPattern: Int64(seed))
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return hash
    }
}

public struct GenreTileView: View {
    let genre: GenreTile
    let color: Color
    let covers: CoverArtCache

    public init(genre: GenreTile, color: Color, covers: CoverArtCache) {
        self.genre = genre
        self.color = color
        self.covers = covers
    }

    public static let palette: [Color] = [.pink, .orange, .indigo, .green, .red, .teal, .purple, .yellow, .blue, .mint, .brown, .cyan]

    public static func color(at index: Int) -> Color {
        palette[index % palette.count]
    }

    private static let aspect: CGFloat = 1.5
    private static let shade = 0.35
    private static let imageStrength = 0.28
    #if os(macOS)
    private static let titleFont = Font.title3.bold()
    #else
    private static let titleFont = Font.headline
    #endif

    public var body: some View {
        color
            .overlay {
                GeometryReader { proxy in
                    CoverView(id: genre.coverArt, size: .grid, covers: covers)
                        .frame(width: proxy.size.width, height: proxy.size.width)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .opacity(Self.imageStrength)
                        .blendMode(.luminosity)
                }
            }
            .compositingGroup()
            .overlay {
                LinearGradient(colors: [.clear, .black.opacity(Self.shade)], startPoint: .center, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                Text(genre.name)
                    .font(Self.titleFont)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .padding(Spacing.m)
            }
            .aspectRatio(Self.aspect, contentMode: .fit)
            .clipShape(.rect(cornerRadius: Radius.tile))
            .contentShape(.rect(cornerRadius: Radius.tile))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(genre.name))
            .accessibilityAddTraits(.isButton)
    }
}
