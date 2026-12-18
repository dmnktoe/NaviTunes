#if os(iOS)
import DesignSystem
import LibraryStore
import NavidromeKit
import yl33lyMusicCore
import SwiftUI
import Tokens

struct AlbumDetailScreen: View {
    let session: AppModel.Session
    let albumID: String

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(Navigator.self) private var navigator: Navigator?
    @State private var lines: [Line] = []
    @State private var isReady = false
    @State private var coverAccent: CoverAccent?
    @State private var release: Album?
    @State private var isShowingCover = false
    @Namespace private var coverTransition

    nonisolated struct Line: Sendable {
        var track: TrackRow
        var discHeader: Int?
    }

    private var tracks: [TrackRow] { lines.map(\.track) }

    private var playback: Playback { session.playback }
    private var album: AlbumRow? { session.content.albums.first { $0.id == albumID } }

    private var coverMaximum: CGFloat {
        verticalSizeClass == .compact ? CoverMetric.portrait : CoverMetric.heroMaximum
    }

    var body: some View {
        layout
            .navigationTitle(album?.name ?? "")
            .navigationSubtitle(album?.artist ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { downloadButton }
            }
            .task(id: session.content.revision) {
                lines = await Self.albumLines(albumID, in: session.content.tracks)
                isReady = true
            }
            .task(id: albumID) {
                release = nil
                let album = try? await session.client.album(id: albumID).album
                guard !Task.isCancelled else { return }
                release = album
            }
            .overlay {
                if isReady, tracks.isEmpty {
                    ContentUnavailableView("Album Not Found", systemImage: "square.stack")
                }
            }
            .fullScreenCover(isPresented: $isShowingCover) {
                CoverViewer(
                    coverID: album?.coverArt,
                    title: album.map { $0.name.isEmpty ? String(localized: "Unknown Album") : $0.name } ?? "",
                    subtitle: album?.artist ?? "",
                    covers: session.covers
                )
                .navigationTransition(.zoom(sourceID: albumID, in: coverTransition))
            }
    }

    @ViewBuilder
    private var layout: some View {
        if sizeClass == .regular || verticalSizeClass == .compact {
            HStack(alignment: .top, spacing: 0) {
                ScrollView {
                    header
                        .padding(.vertical, Spacing.l)
                }
                .frame(width: coverMaximum + 2 * Spacing.xxl)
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
                    ListFooter(tracks: tracks, date: info.date, copyright: info.copyright)
                }
            }
            .listSectionSeparator(.hidden, edges: .bottom)
        }
        .listStyle(.plain)
    }

    private func artistLine(_ album: AlbumRow) -> some View {
        let artists = album.linkedArtists(in: tracks)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                ForEach(Array(artists.enumerated()), id: \.element.key) { index, artist in
                    if index > 0 {
                        Text(verbatim: artists.nameSeparator)
                            .foregroundStyle(.secondary)
                    }
                    Button(artist.name) { navigator?.show(.artist(key: artist.key, name: artist.name)) }
                        .foregroundStyle(.tint)
                }
            }
            .lineLimit(1)
            Menu {
                ForEach(artists) { artist in
                    Button(artist.name) { navigator?.show(.artist(key: artist.key, name: artist.name)) }
                }
            } label: {
                Text(album.artist)
                    .foregroundStyle(.tint)
                    .multilineTextAlignment(.center)
            }
            .menuIndicator(.hidden)
        }
        .font(.title3)
        .buttonStyle(.plain)
    }

    private var header: some View {
        VStack(spacing: Spacing.m) {
            Button { isShowingCover = true } label: {
                CoverView(id: album?.coverArt, size: .large, covers: session.covers)
                    .frame(maxWidth: coverMaximum)
                    .clipShape(.rect(cornerRadius: Radius.artwork))
                    .matchedTransitionSource(id: albumID, in: coverTransition)
            }
            .buttonStyle(PressStyle())
            .disabled(album?.coverArt == nil)
            .accessibilityLabel(Text("Show Cover"))
            .elevation(.artwork)
            .padding(.horizontal, Spacing.xxl)
            .padding(.top, Spacing.s)

            VStack(spacing: Spacing.xs) {
                Text(album?.name ?? "")
                    .font(.title2.weight(.semibold))
                    .tracking(-0.4)
                    .multilineTextAlignment(.center)
                if let album {
                    artistLine(album)
                    Text(details(of: album))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            PlayShuffleButtons(
                emphasis: .tinted(accentColor),
                isPlaying: playback.isPlaying(fromAnyOrderOf: tracks.map(\.id)) && playback.isPlaying,
                play: {
                    if playback.isPlaying(fromAnyOrderOf: tracks.map(\.id)) {
                        playback.togglePlayPause()
                    } else {
                        playback.playInOrder(tracks.map(\.id))
                    }
                },
                shuffle: { playback.playShuffled(tracks.map(\.id)) }
            )
            .disabled(tracks.isEmpty)
        }
        .padding(.bottom, Spacing.s)
        .tint(accentColor)
        .animation(Motion.standard, value: coverAccent)
        .task(id: album?.coverArt) {
            guard let id = album?.coverArt,
                  let image = try? await session.covers.image(id: id, size: .large) else { return }
            let accent = await CoverAccent.extract(from: image)
            guard !Task.isCancelled else { return }
            coverAccent = accent
        }
    }

    private var accentColor: Color {
        switch coverAccent {
        case .color(let color): color
        case .monochrome: Color.primary
        case nil: Palette.accent
        }
    }

    private var downloadButton: some View {
        KeepOfflineButton(
            isKept: session.downloads.isKept(album: albumID), trackIDs: tracks.map(\.id), downloads: session.downloads
        ) { kept in
            session.downloads.setKept(kept, album: albumID)
        }
    }

    private var info: ReleaseInfo {
        ReleaseInfo(release: release, album: album)
    }

    private func details(of album: AlbumRow) -> String {
        var parts = [info.kind.title]
        if let genre = album.genres.first { parts.append(genre) }
        if let year = info.year { parts.append(String(year)) }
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

