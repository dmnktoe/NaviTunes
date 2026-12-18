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
    public static func tiles(genres: [String], albums: [AlbumRow]) async -> [GenreTile] {
        var songs: [String: Int] = [:]
        var covers: [String: (id: String, songs: Int)] = [:]
        for album in albums {
            for genre in album.genres {
                songs[genre, default: 0] += album.songCount
                if let cover = album.coverArt, album.songCount > covers[genre]?.songs ?? -1 {
                    covers[genre] = (cover, album.songCount)
                }
            }
        }
        return genres
            .sorted { (songs[$0] ?? 0, $1) > (songs[$1] ?? 0, $0) }
            .map { GenreTile(name: $0, coverArt: covers[$0]?.id) }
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
    private static let imageStrength = 0.5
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
