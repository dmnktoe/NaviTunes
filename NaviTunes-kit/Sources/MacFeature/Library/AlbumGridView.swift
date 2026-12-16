#if os(macOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftData
import SwiftUI

/// All albums as a grid of covers.
struct AlbumGridView: View {
    let content: LibraryContent
    let covers: CoverArtCache
    let playback: Playback
    let filter: TrackFilter
    /// “Show Songs”: open the album in the song list.
    let onReveal: (BrowserSelection) -> Void

    /// A click opens the album's page; without pages the album opens in the song list.
    @Environment(\.openLibraryPage) private var openPage

    /// Side length of the covers; the slider in the status bar sets it.
    @AppStorage(SettingsKey.albumGridCoverSize, store: AppProfile.defaults) private var coverSize = CoverSizes.gridStandard

    /// Width of the grid; the number of columns follows from it.
    @State private var width: CGFloat = 0

    private static let spacing: CGFloat = 20
    private static let margin: CGFloat = 24

    /// How many covers of the requested size fit side by side. The columns always fill the whole width,
    /// so the slider picks steps, and between two steps the covers glide to their new place.
    private var columnCount: Int {
        max(1, Int((width - Self.margin * 2 + Self.spacing) / (coverSize + Self.spacing)))
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 40), spacing: Self.spacing, alignment: .top), count: columnCount)
    }

    var body: some View {
        let albums = filter.apply(to: content.albums)
        Group {
            if albums.isEmpty {
                LibraryEmptyState(search: filter.search, isFiltered: !filter.isEmpty)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: Self.spacing + 2) {
                        ForEach(albums) { album in
                            let isCurrent = playback.track?.albumID == album.id
                            AlbumCell(album: album, covers: covers, isCurrent: isCurrent, isPlaying: isCurrent && playback.isPlaying) {
                                // For the current album the button pauses and resumes, like the playback controls.
                                if isCurrent {
                                    playback.togglePlayPause()
                                } else {
                                    playback.play(trackIDs: playback.albumTrackIDs(album.id), startAt: 0)
                                }
                            }
                                .onTapGesture { show(.album(album.id), orReveal: album.selection) }
                                .contextMenu {
                                    Button("Play") {
                                        playback.play(trackIDs: playback.albumTrackIDs(album.id), startAt: 0)
                                    }
                                    Button("Play Next") { playback.playNext(playback.albumTrackIDs(album.id)) }
                                    Button("Add to Up Next") { playback.enqueue(playback.albumTrackIDs(album.id)) }
                                    Divider()
                                    Button("Show Songs") { onReveal(album.selection) }
                                    Button("Show Artist") {
                                        show(.artist(album.artistKey), orReveal: BrowserSelection(artistKey: album.artistKey))
                                    }
                                }
                        }
                    }
                    .padding(Self.margin)
                    // Only the slider moves the covers smoothly; on first layout and while resizing the window
                    // they are in place at once.
                    .animation(.snappy(duration: 0.34), value: coverSize)
                    .opacity(width > 0 ? 1 : 0)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusBar(text: status(albums.count), tools: .albumGrid)
        }
    }

    private func show(_ page: LibraryPage, orReveal selection: BrowserSelection) {
        if let openPage {
            openPage(page)
        } else {
            onReveal(selection)
        }
    }

    private func status(_ shown: Int) -> String {
        guard content.isLoaded else { return "" }
        let albums = shown == 1 ? String(localized: "1 album") : String(localized: "\(shown.formatted()) albums")
        guard filter.isEmpty else { return albums }
        return albums + ", " + Formats.summary(tracks: content.tracks.count, seconds: content.totalDuration, bytes: content.totalSize)
    }
}

extension AlbumRow {
    fileprivate var selection: BrowserSelection {
        BrowserSelection(artistKey: artistKey, albumID: id)
    }
}

private struct AlbumCell: View {
    let album: AlbumRow
    let covers: CoverArtCache
    /// The current song is from this album.
    let isCurrent: Bool
    let isPlaying: Bool
    let onPlay: () -> Void

    @State private var isHovered = false

    /// Dark-tinted glass: the white symbol stays legible on light covers too.
    private static let coverGlass = Glass.clear.tint(.black.opacity(0.55))

    private var buttonTitle: String {
        isCurrent && isPlaying ? String(localized: "Pause") : String(localized: "Play \(album.name)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverView(id: album.coverArt, size: .grid, covers: covers)
                .clipShape(.rect(cornerRadius: 6, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                // While the album plays, it carries a small glass badge with a speaker at the bottom left.
                .overlay(alignment: .bottomLeading) {
                    if isCurrent {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .symbolEffect(.variableColor.iterative, isActive: isPlaying)
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 24)
                            .glassEffect(Self.coverGlass, in: .capsule)
                            .padding(8)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                            .accessibilityLabel(isPlaying ? String(localized: "Now Playing") : String(localized: "Paused"))
                    }
                }
                // Under the pointer a glass button appears that plays the album.
                .overlay(alignment: .bottomTrailing) {
                    if isHovered {
                        Button(action: onPlay) {
                            Label(buttonTitle, systemImage: isCurrent && isPlaying ? "pause.fill" : "play.fill")
                                .labelStyle(.iconOnly)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 36, height: 36)
                                .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(Self.coverGlass.interactive(), in: .circle)
                        .allowsWindowActivationEvents(true)
                        .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
                        .padding(8)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                        .help(isCurrent && isPlaying ? String(localized: "Pause") : String(localized: "Play Album"))
                    }
                }
                .animation(.spring(duration: 0.25), value: isHovered)
                .animation(.spring(duration: 0.3), value: isCurrent)
                .onHover { isHovered = $0 }

            VStack(alignment: .leading, spacing: 1) {
                Text(album.name.isEmpty ? String(localized: "Unknown Album") : album.name)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                Text(album.artist.isEmpty ? String(localized: "Unknown Artist") : album.artist)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .contentShape(.rect)
        .help(Text(verbatim: "\(album.name) – \(album.artist)"))
        .accessibilityElement(children: .combine)
    }
}

/// What Music shows when there is nothing to show: a search without results, the server gone, still loading or really empty.
struct LibraryEmptyState: View {
    let search: String
    /// A search or a selection in the column browser narrows the view.
    let isFiltered: Bool

    @Environment(AppModel.self) private var app
    @Query private var states: [LibraryState]

    var body: some View {
        if !search.trimmingCharacters(in: .whitespaces).isEmpty {
            ContentUnavailableView.search(text: search)
        } else if isFiltered {
            ContentUnavailableView("No Songs", systemImage: "music.note", description: Text("There are no songs for this selection."))
        } else if app.session?.content.isLoaded == false, let error = app.session?.content.loadError {
            ContentUnavailableView("Can’t Read Library", systemImage: "externaldrive.badge.exclamationmark", description: Text(error))
        } else if app.session?.content.isLoaded == false {
            ProgressView("Loading Library…")
        } else if case .offline(let reason) = app.connection {
            ContentUnavailableView("Can’t Reach Server", systemImage: "wifi.slash", description: Text(reason))
        } else if app.connection == .unauthorized {
            ContentUnavailableView(
                "Sign-In Failed", systemImage: "lock",
                description: Text("Enter your password again under “Server” in the sidebar.")
            )
        } else if let error = app.syncError {
            ContentUnavailableView("Sync Failed", systemImage: "exclamationmark.triangle", description: Text(error))
        } else if app.isSynchronizing || (states.first?.lastFullSync == nil && AppProfile.demoTrackCount == nil) {
            ProgressView("Loading Library…")
        } else {
            ContentUnavailableView(
                "No Music", systemImage: "music.note",
                description: Text("No albums were found on the server.")
            )
        }
    }
}
#endif
