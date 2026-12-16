#if os(iOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

/// An album: cover, details, playback buttons and the songs in album order. In a regular width
/// (iPad) the cover and details stand beside the songs instead of above them.
struct AlbumDetailScreen: View {
    let session: AppModel.Session
    let albumID: String

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var lines: [Line] = []
    @State private var isReady = false

    /// A track of the album; with several discs, the disc number precedes the first track of each disc.
    nonisolated struct Line: Sendable {
        var track: TrackRow
        var discHeader: Int?
    }

    private var tracks: [TrackRow] { lines.map(\.track) }

    private var playback: Playback { session.playback }
    private var album: AlbumRow? { session.content.albums.first { $0.id == albumID } }

    /// Width of the column with cover and details beside the songs.
    private static let headerWidth = CoverMetric.heroMaximum + 2 * Spacing.xxl

    var body: some View {
        layout
            .navigationTitle(album?.name ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { downloadButton }
            }
            .task(id: session.content.revision) {
                lines = await Self.albumLines(albumID, in: session.content.tracks)
                isReady = true
            }
            .overlay {
                if isReady, tracks.isEmpty {
                    ContentUnavailableView("Album Not Found", systemImage: "square.stack")
                }
            }
    }

    @ViewBuilder
    private var layout: some View {
        if sizeClass == .regular {
            HStack(alignment: .top, spacing: 0) {
                ScrollView {
                    header
                        .padding(.vertical, Spacing.l)
                }
                .frame(width: Self.headerWidth)
                trackList(showsHeader: false)
            }
        } else {
            trackList(showsHeader: true)
        }
    }

    private func trackList(showsHeader: Bool) -> some View {
        List {
            if showsHeader {
                Section {
                    header
                        .frame(maxWidth: .infinity)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
            }

            Section {
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    if let disc = line.discHeader {
                        Text("Disc \(disc)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .listRowSeparator(.hidden)
                    }
                    Button {
                        playback.play(trackIDs: tracks.map(\.id), startAt: index)
                    } label: {
                        TrackRowView(track: line.track, session: session, number: line.track.trackNumber)
                    }
                    .buttonStyle(.plain)
                    .trackActions(line.track, session: session)
                }
            } footer: {
                if !tracks.isEmpty {
                    Text(Formats.summary(
                        tracks: tracks.count, seconds: tracks.reduce(0) { $0 + $1.duration },
                        bytes: tracks.reduce(0) { $0 + $1.size }
                    ))
                    .frame(maxWidth: .infinity)
                    .padding(.top, Spacing.s)
                }
            }
        }
        .listStyle(.plain)
    }

    private var header: some View {
        VStack(spacing: Spacing.m) {
            CoverView(id: album?.coverArt, size: .large, covers: session.covers)
                .frame(maxWidth: CoverMetric.heroMaximum)
                .clipShape(.rect(cornerRadius: Radius.artwork))
                .elevation(.artwork)
                .padding(.horizontal, Spacing.xxl)
                .padding(.top, Spacing.s)

            VStack(spacing: Spacing.xs) {
                Text(album?.name ?? "")
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                if let album {
                    NavigationLink(value: MobileRoute.artist(key: album.artistKey, name: album.artist)) {
                        Text(album.artist)
                            .font(.title3)
                            .foregroundStyle(.tint)
                    }
                    .buttonStyle(.plain)
                    Text(details(of: album))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            PlayShuffleButtons(
                play: { playback.playInOrder(tracks.map(\.id)) },
                shuffle: { playback.playShuffled(tracks.map(\.id)) }
            )
            .disabled(tracks.isEmpty)
        }
        .padding(.bottom, Spacing.s)
    }

    private var downloadButton: some View {
        KeepOfflineButton(
            isKept: session.downloads.isKept(album: albumID), trackIDs: tracks.map(\.id), downloads: session.downloads
        ) { kept in
            session.downloads.setKept(kept, album: albumID)
        }
    }

    private func details(of album: AlbumRow) -> String {
        var parts: [String] = []
        if let genre = album.genres.first { parts.append(genre) }
        if album.year > 0 { parts.append(String(album.year)) }
        return parts.joined(separator: " · ")
    }

    @concurrent
    private nonisolated static func albumLines(_ albumID: String, in tracks: [TrackRow]) async -> [Line] {
        let sorted = tracks.filter { $0.albumID == albumID }
            .sorted { ($0.discNumber, $0.trackNumber, $0.sortTitle) < ($1.discNumber, $1.trackNumber, $1.sortTitle) }
        let hasDiscs = Set(sorted.map(\.discNumber)).count > 1
        return sorted.enumerated().map { index, track in
            let startsDisc = index == 0 || sorted[index - 1].discNumber != track.discNumber
            return Line(track: track, discHeader: hasDiscs && startsDisc ? max(track.discNumber, 1) : nil)
        }
    }
}
#endif
