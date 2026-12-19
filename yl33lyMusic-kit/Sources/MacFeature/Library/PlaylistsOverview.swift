#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct PlaylistsOverview: View {
    let session: AppModel.Session
    let smartLists: SmartLists

    private var playlists: PlaylistsModel { session.playlists }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxl) {
                Text("Playlists")
                    .font(.largeTitle.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                playlistSection
                smartSection
            }
            .background(LegacyScroller())
            .padding(.horizontal, Spacing.xl)
            .padding(.vertical, Spacing.xl)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusBar(text: status)
        }
    }

    private var status: String {
        let count = playlists.all.count + SmartList.allCases.count + session.smartPlaylists.definitions.count
        return count == 1 ? String(localized: "1 playlist") : String(localized: "\(count.formatted()) playlists")
    }

    // MARK: Playlists

    @ViewBuilder
    private var playlistSection: some View {
        if playlists.all.isEmpty {
            ContentUnavailableView {
                Label("No Playlists", systemImage: "music.note.list")
            } description: {
                Text("Drag songs from the library onto the playlist, or choose “Add to Playlist”.")
            } actions: {
                Button("New Playlist", systemImage: TrackMenuIcon.newPlaylist) { playlists.create() }
            }
            .frame(maxWidth: .infinity)
        } else {
            LazyVGrid(columns: Self.cardColumns, alignment: .leading, spacing: Spacing.xl) {
                ForEach(playlists.all) { playlist in
                    card(playlist)
                }
            }
        }
    }

    private func card(_ playlist: PlaylistsModel.Summary) -> some View {
        let ids = playlists.tracks(of: playlist.id)
        return PlaylistCard(
            name: playlist.name,
            detail: songCount(ids.count),
            coverIDs: PlaylistArtwork.coverIDs(of: session.content.rows(for: ids)),
            isReadOnly: playlist.isReadOnly,
            isKept: session.downloads.isKept(playlist: playlist.id),
            covers: session.covers,
            open: { playlists.selection = .playlist(playlist.id) },
            play: ids.isEmpty ? nil : { session.playback.play(trackIDs: ids, startAt: 0) }
        )
        .symbolContextMenu {
            Button("Play", systemImage: TrackMenuIcon.play) { session.playback.play(trackIDs: ids, startAt: 0) }
            Button("Shuffle", systemImage: "shuffle") { session.playback.playShuffled(ids) }
            Button("Play Next", systemImage: TrackMenuIcon.playNext) { session.playback.playNext(ids) }
            Button("Add to Up Next", systemImage: TrackMenuIcon.enqueue) { session.playback.enqueue(ids) }
        }
    }

    // MARK: Smart Playlists

    private var smartSection: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                Text("Smart Playlists")
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Spacing.m)
                Button("New Smart Playlist…", systemImage: "plus") { session.smartPlaylists.createNew() }
                    .buttonStyle(.accentLink)
            }
            LazyVGrid(columns: Self.smartColumns, alignment: .leading, spacing: Spacing.m) {
                ForEach(SmartList.allCases) { list in
                    Button {
                        playlists.selection = .smart(list)
                    } label: {
                        SmartPlaylistCard(title: list.title, detail: songCount(smartLists.count(list)), systemImage: list.systemImage)
                    }
                    .buttonStyle(.plain)
                }
                ForEach(session.smartPlaylists.definitions) { playlist in
                    Button {
                        playlists.selection = .smartPlaylist(playlist.id)
                    } label: {
                        SmartPlaylistCard(
                            title: playlist.name, detail: songCount(session.smartPlaylists.count(playlist.id)),
                            systemImage: SmartPlaylists.systemImage
                        )
                    }
                    .buttonStyle(.plain)
                    .symbolContextMenu {
                        Button("Edit…", systemImage: "pencil") { session.smartPlaylists.edit(playlist.id) }
                        Button("Duplicate", systemImage: "plus.square.on.square") { _ = session.smartPlaylists.duplicate(playlist.id) }
                        Divider()
                        Button("Delete…", systemImage: "trash") { session.smartPlaylists.confirmingDeletion = playlist }
                    }
                }
            }
        }
    }

    private func songCount(_ count: Int) -> String {
        Formats.count(count, one: String(localized: "song"), many: String(localized: "songs"))
    }

    private static let cardColumns = [
        GridItem(.adaptive(minimum: CoverMetric.tileMinimum, maximum: CoverMetric.tileMaximum), spacing: Spacing.xl, alignment: .top)
    ]
    private static let smartColumns = [
        GridItem(.adaptive(minimum: 240, maximum: 320), spacing: Spacing.m, alignment: .top)
    ]
}

struct PlaylistCard: View {
    let name: String
    let detail: String
    let coverIDs: [String]
    let isReadOnly: Bool
    let isKept: Bool
    let covers: CoverArtCache
    let open: () -> Void
    let play: (() -> Void)?

    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            PlaylistArtwork(coverIDs: coverIDs, covers: covers)
                .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
                .elevation(.tile)
                .overlay(alignment: .bottomTrailing) {
                    if let play, isHovering {
                        CoverPlayButton(String(localized: "Play \(name)"), action: play)
                            .allowsWindowActivationEvents(true)
                            .padding(Spacing.s)
                            .help(Text("Play \(name)"))
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    }
                }
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Button(action: open) {
                    Text(name)
                }
                .buttonStyle(.plainLink)
                .font(AlbumNameLinks.titleFont)
                HStack(spacing: Spacing.xs) {
                    if isKept {
                        Image(systemName: "arrow.down.circle.fill")
                            .accessibilityLabel(Text("Downloaded"))
                    }
                    if isReadOnly {
                        Image(systemName: "gearshape.fill")
                            .accessibilityHidden(true)
                    }
                    Text(detail)
                }
                .font(AlbumNameLinks.artistFont)
                .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .contentShape(.rect)
        .onTapGesture(perform: open)
        .pointerStyle(.link)
        .onHover { hovering in
            withAnimation(Motion.quick) { isHovering = hovering }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
    }

}

struct SmartPlaylistCard: View {
    let title: String
    let detail: String
    let systemImage: String

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: Spacing.m) {
            Image(systemName: systemImage)
                .symbolVariant(.fill)
                .font(.body.weight(.semibold))
                .frame(width: Self.iconSize, height: Self.iconSize)
                .background(.fill.tertiary, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.bold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(Spacing.m)
        .background(isHovering ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.fill.quaternary), in: .rect(cornerRadius: Radius.tile, style: .continuous))
        .contentShape(.rect(cornerRadius: Radius.tile, style: .continuous))
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .combine)
    }

    private static let iconSize: CGFloat = 36
}
#endif
