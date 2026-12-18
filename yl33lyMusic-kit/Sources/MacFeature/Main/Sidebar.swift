#if os(macOS)
import AppKit
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftData
import SwiftUI
import Tokens

struct Sidebar: View {
    let session: AppModel.Session
    let smartLists: SmartLists

    @Environment(AppModel.self) private var app
    @Query(sort: [SortDescriptor(\LibraryPlaylist.sortName), SortDescriptor(\LibraryPlaylist.id)])
    private var playlists: [LibraryPlaylist]
    @State private var deleting: PlaylistsModel.Summary?
    @State private var servers = ServerManagement()
    @State private var artworkInset: CGFloat = 0
    @AppStorage("sidebarShowsSmartPlaylists") private var showsSmartPlaylists = true
    @AppStorage("sidebarShowsPlaylists") private var showsPlaylists = true
    @Environment(\.undoManager) private var undoManager

    private var model: PlaylistsModel { session.playlists }

    private var summaries: [PlaylistsModel.Summary] {
        playlists.map {
            PlaylistsModel.Summary(id: $0.id, name: $0.name, isReadOnly: $0.isReadOnly, trackIDs: $0.trackIDs)
        }
    }

    var body: some View {
        @Bindable var model = session.playlists

        List(selection: $model.selection) {
            Section("Library") {
                SidebarRow(Text("Home"), systemImage: "house")
                    .sidebarItem(SidebarItem.home, selected: model.selection)
                    .background(OverlayScroller())
                SidebarRow(Text("Songs"), systemImage: "music.note")
                    .sidebarItem(SidebarItem.music, selected: model.selection)
                SidebarRow(Text("Artists"), systemImage: "music.mic")
                    .sidebarItem(SidebarItem.artists, selected: model.selection)
                SidebarRow(Text("Albums"), systemImage: "square.stack")
                    .sidebarItem(SidebarItem.albums, selected: model.selection)
                SidebarRow(Text("Compilations"), systemImage: "person.2.crop.square.stack")
                    .sidebarItem(SidebarItem.compilations, selected: model.selection)
                SidebarRow(Text("Genres"), systemImage: "music.quarternote.3")
                    .sidebarItem(SidebarItem.genres, selected: model.selection)
                SidebarRow(Text("Playlists"), systemImage: "music.note.list")
                    .sidebarItem(SidebarItem.playlists, selected: model.selection)
                SidebarRow(Text("Radio"), systemImage: "dot.radiowaves.left.and.right")
                    .sidebarItem(SidebarItem.radio, selected: model.selection)
            }

            Section {
                if showsSmartPlaylists {
                    ForEach(SmartList.allCases) { list in
                        SidebarRow(
                            Text(list.title), systemImage: list.systemImage, count: smartLists.count(list),
                            source: session.playback.isPlaying(fromAnyOrderOf: smartLists.trackIDs[list] ?? []) ? session.playback : nil
                        )
                            .sidebarItem(SidebarItem.smart(list), selected: model.selection)
                            .contextMenu { smartMenu(list) }
                    }
                    ForEach(session.smartPlaylists.definitions) { playlist in
                        SmartPlaylistSidebarRow(playlist: playlist, session: session)
                            .sidebarItem(SidebarItem.smartPlaylist(playlist.id), selected: model.selection)
                    }
                }
            } header: {
                SectionHeader(
                    title: "Smart Playlists", addTitle: String(localized: "New Smart Playlist"),
                    isExpanded: $showsSmartPlaylists
                ) {
                    session.smartPlaylists.createNew()
                }
            }

            Section {
                if showsPlaylists {
                    ForEach(model.all) { playlist in
                        PlaylistRow(playlist: playlist, session: session) { deleting = playlist }
                            .sidebarItem(SidebarItem.playlist(playlist.id), selected: model.selection)
                    }
                }
            } header: {
                SectionHeader(title: "Playlists", addTitle: String(localized: "New Playlist"), isExpanded: $showsPlaylists) {
                    model.create()
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear
                .frame(height: artworkInset + SidebarAccountBar.height)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                SidebarArtwork(session: session, smartLists: smartLists, reserved: $artworkInset)
                SidebarAccountBar(session: session, servers: servers)
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .contextMenu(forSelectionType: SidebarItem.self) { items in
            if items.isEmpty {
                Button("New Playlist") { model.create() }
                Button("New Smart Playlist…") { session.smartPlaylists.createNew() }
            }
        } primaryAction: { items in
            guard items.count == 1, let item = items.first else { return }
            play(item)
        }
        .smartPlaylistEditing(session: session)
        .serverManagement(servers)
        .onChange(of: summaries, initial: true) { _, new in
            model.all = new
            if case .playlist(let id) = model.selection, !new.contains(where: { $0.id == id }) {
                model.selection = .music
            }
        }
        .confirmationDialog(
            "Delete the playlist “\(deleting?.name ?? "")”?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { playlist in
            Button("Delete", role: .destructive) { model.delete(playlist.id, undoManager: undoManager) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The playlist is also deleted on the server. The songs stay in the library.")
        }
    }

    private func play(_ item: SidebarItem) {
        let ids: [String]
        switch item {
        case .smart(let list): ids = smartLists.trackIDs[list] ?? []
        case .smartPlaylist(let id): ids = session.smartPlaylists.trackIDs[id] ?? []
        case .playlist(let id): ids = session.content.rows(for: model.tracks(of: id)).map(\.id)
        default: return
        }
        guard !ids.isEmpty else { return }
        session.playback.play(trackIDs: ids, startAt: 0)
    }

    @ViewBuilder
    private func smartMenu(_ list: SmartList) -> some View {
        let ids = smartLists.trackIDs[list] ?? []
        Button("Play") { session.playback.play(trackIDs: ids, startAt: 0) }
            .disabled(ids.isEmpty)
        Button("Shuffle") { session.playback.playShuffled(ids) }
            .disabled(ids.isEmpty)
        Button("Play Next") { session.playback.playNext(ids) }
            .disabled(ids.isEmpty)
        Button("Add to Up Next") { session.playback.enqueue(ids) }
            .disabled(ids.isEmpty)
        Divider()
        Button("New Smart Playlist…") { session.smartPlaylists.createNew() }
    }

}

private struct SectionHeader: View {
    let title: LocalizedStringKey
    let addTitle: String
    @Binding var isExpanded: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Text(title)
            Spacer(minLength: 4)
            HeaderButton(systemImage: "chevron.right") {
                withAnimation(Motion.quick) { isExpanded.toggle() }
            }
            .rotationEffect(.degrees(isExpanded ? 90 : 0))
            .accessibilityLabel(isExpanded ? String(localized: "Collapse Section") : String(localized: "Expand Section"))
            HeaderButton(systemImage: "plus", action: action)
                .accessibilityLabel(addTitle)
                .help(addTitle)
        }
        .padding(.trailing, Spacing.l - Spacing.xxs)
    }
}

private struct HeaderButton: View {
    let systemImage: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isHovered ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                .frame(width: 18, height: 18)
                .background(.quaternary.opacity(isHovered ? 1 : 0), in: .rect(cornerRadius: 5))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
        }
    }
}

private struct PlaylistRow: View {
    let playlist: PlaylistsModel.Summary
    let session: AppModel.Session
    let onDelete: () -> Void

    @State private var name = ""
    @State private var isTargeted = false
    @FocusState private var nameFocused: Bool
    @Environment(\.undoManager) private var undoManager

    private var model: PlaylistsModel { session.playlists }
    private var isRenaming: Bool { model.renaming == playlist.id }

    var body: some View {
        Label {
            HStack(spacing: Spacing.xs) {
                if isSource {
                    SourceSpeaker(isPlaying: session.playback.isPlaying)
                }
                title
            }
        } icon: {
            PlaylistThumbnail(coverIDs: coverIDs, covers: session.covers, isReadOnly: playlist.isReadOnly)
        }
        .badge(session.content.isLoaded ? playlist.trackIDs.count : 0)
        .listRowBackground(
            isTargeted ? DropHighlight() : nil
        )
        .dropDestination(for: TrackSelection.self) { selections, _ in
            let ids = selections.flatMap { $0.trackIDs }
            guard !playlist.isReadOnly, !ids.isEmpty else { return false }
            model.add(ids, to: playlist.id, undoManager: undoManager)
            return true
        } isTargeted: { targeted in
            isTargeted = targeted && !playlist.isReadOnly
        }
        .contextMenu {
            Button("Play") { session.playback.play(trackIDs: known(model.tracks(of: playlist.id)), startAt: 0) }
            Button("Shuffle") { session.playback.playShuffled(known(model.tracks(of: playlist.id))) }
            Button("Play Next") { session.playback.playNext(known(model.tracks(of: playlist.id))) }
            Button("Add to Up Next") { session.playback.enqueue(known(model.tracks(of: playlist.id))) }
            Divider()
            Button("Rename") { model.renaming = playlist.id }
                .disabled(playlist.isReadOnly)
            Button("Delete…", role: .destructive, action: onDelete)
                .disabled(playlist.isReadOnly)
            Divider()
            Button("New Playlist") { model.create() }
        }
        .onChange(of: isRenaming, initial: true) { _, renaming in
            guard renaming else { return }
            name = playlist.name
            nameFocused = true
        }
    }

    @ViewBuilder
    private var title: some View {
        if isRenaming {
            TextField("Name", text: $name)
                .textFieldStyle(.plain)
                .focused($nameFocused)
                .onSubmit { commit() }
                .onExitCommand { model.renaming = nil }
                .onChange(of: nameFocused) { _, focused in
                    if !focused, isRenaming { commit() }
                }
        } else {
            Text(playlist.name)
                .lineLimit(1)
        }
    }

    private var isSource: Bool {
        let playback = session.playback
        guard playback.sourceCount > 0, playback.sourceCount <= playlist.trackIDs.count else { return false }
        return playback.isPlaying(fromAnyOrderOf: known(playlist.trackIDs))
    }

    private var coverIDs: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for row in session.content.rows(for: Array(playlist.trackIDs.prefix(40))) {
            guard let id = row.coverArt, seen.insert(id).inserted else { continue }
            result.append(id)
            if result.count == 4 { break }
        }
        return result
    }

    private func commit() {
        model.rename(playlist.id, to: name, undoManager: undoManager)
        model.renaming = nil
    }

    private func known(_ ids: [String]) -> [String] {
        session.content.rows(for: ids).map(\.id)
    }
}

private struct SidebarArtwork: View {
    let session: AppModel.Session
    let smartLists: SmartLists
    @Binding var reserved: CGFloat

    @AppStorage("sidebarArtworkExpanded") private var isExpanded = true
    @State private var width: CGFloat = 266

    private static let headerHeight: CGFloat = 24
    private static let travel = 0.38

    var body: some View {
        let track = session.playback.track
        ZStack(alignment: .bottom) {
            if let track {
                drawer(track)
            }
        }
        .task(id: restingHeight(hasTrack: track != nil)) {
            let height = restingHeight(hasTrack: track != nil)
            if reserved > 0 {
                try? await Task.sleep(for: .seconds(Self.travel + 0.06))
                guard !Task.isCancelled else { return }
            }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { reserved = height }
        }
    }

    private func restingHeight(hasTrack: Bool) -> CGFloat {
        guard hasTrack else { return 0 }
        return Self.headerHeight + 1 + (isExpanded ? width : 0)
    }

    private func drawer(_ track: TrackRow) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .foregroundStyle(.secondary)
                Text("Now Playing")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: Self.headerHeight)
            .contentShape(.rect)
            .onTapGesture { isExpanded.toggle() }
            .background(.bar, ignoresSafeAreaEdges: .bottom)
            .help(artworkToggleTitle)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(artworkToggleTitle)
            .accessibilityAction { isExpanded.toggle() }

            Button {
                PlayingContext.open(in: session, smartLists: smartLists)
            } label: {
                NowPlayingCover(id: track.coverArt, covers: session.covers)
                    .frame(maxWidth: .infinity)
                    .frame(height: width)
                    .clipped()
            }
            .buttonStyle(.plain)
            .pointerStyle(.link)
            .help("Show \(PlayingContext.current(in: session, smartLists: smartLists)?.title ?? track.album)")
            .accessibilityLabel("Artwork of \(track.album). Show album")
            .frame(height: isExpanded ? width : 0, alignment: .top)
            .clipped()
            .allowsHitTesting(isExpanded)
            .accessibilityHidden(!isExpanded)
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .animation(.smooth(duration: Self.travel), value: isExpanded)
        .transition(.opacity)
    }

    private var artworkToggleTitle: String {
        isExpanded ? String(localized: "Hide Artwork") : String(localized: "Show Artwork")
    }
}

private struct SyncSpinner: NSViewRepresentable {
    func makeNSView(context: Context) -> SpinnerView { SpinnerView() }
    func updateNSView(_ view: SpinnerView, context: Context) {}

    final class SpinnerView: NSView {
        private let arc = CAShapeLayer()
        private static let lineWidth: CGFloat = 1.75

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            arc.fillColor = nil
            arc.lineWidth = Self.lineWidth
            arc.lineCap = .round
            arc.strokeEnd = 0.72
            layer?.addSublayer(arc)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override var wantsUpdateLayer: Bool { true }

        override func updateLayer() {
            arc.strokeColor = NSColor.secondaryLabelColor.cgColor
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            arc.bounds = bounds
            arc.position = CGPoint(x: bounds.midX, y: bounds.midY)
            arc.path = CGPath(ellipseIn: bounds.insetBy(dx: Self.lineWidth / 2, dy: Self.lineWidth / 2), transform: nil)
            CATransaction.commit()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            arc.removeAnimation(forKey: "spin")
            guard window != nil else { return }
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = -2 * Double.pi
            spin.duration = 0.85
            spin.repeatCount = .infinity
            spin.isRemovedOnCompletion = false
            arc.add(spin, forKey: "spin")
        }
    }
}

struct NowPlayingCover: View {
    let id: String?
    let covers: CoverArtCache

    private struct Shown: Equatable {
        let id: String
        let image: CGImage
        let order: Int
    }

    @State private var shown: Shown?
    @State private var order = 0

    private static let blend = 0.55

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
                .background(.background)
                .overlay {
                    Image(systemName: "music.note")
                        .font(.largeTitle)
                        .foregroundStyle(.tertiary)
                }
            if let shown {
                Image(decorative: shown.image, scale: 1)
                    .resizable()
                    .aspectRatio(1, contentMode: .fill)
                    .id(shown.id)
                    .zIndex(Double(shown.order))
                    .transition(.asymmetric(
                        insertion: CoverArrival.transition,
                        removal: .opacity.animation(.linear(duration: 0.01).delay(Self.blend))
                    ))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .task(id: id) {
            guard let id else {
                withAnimation(.smooth(duration: 0.4)) { shown = nil }
                return
            }
            guard shown?.id != id else { return }
            let image: CGImage?
            if let cached = covers.cachedImage(id: id, size: .large) {
                image = cached
            } else {
                image = try? await covers.image(id: id, size: .large)
            }
            guard !Task.isCancelled else { return }
            order += 1
            withAnimation(.smooth(duration: Self.blend)) {
                shown = image.map { Shown(id: id, image: $0, order: order) }
            }
        }
    }
}

struct CoverArrival: ViewModifier {
    let progress: Double

    func body(content: Content) -> some View {
        content
            .opacity(progress)
            .scaleEffect(1.12 - 0.12 * progress)
            .blur(radius: 14 * (1 - progress))
    }

    static var transition: AnyTransition {
        .modifier(active: CoverArrival(progress: 0), identity: CoverArrival(progress: 1))
    }
}

extension Playback {
    func playShuffled(_ trackIDs: [String]) {
        setShuffled(true)
        play(trackIDs: trackIDs)
    }
}

struct SidebarRow: View {
    let title: Text
    let systemImage: String
    var count = 0
    var source: Playback?

    init(_ title: Text, systemImage: String, count: Int = 0, source: Playback? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.count = count
        self.source = source
    }

    var body: some View {
        Label {
            HStack(spacing: Spacing.xs) {
                if let source {
                    SourceSpeaker(isPlaying: source.isPlaying)
                }
                title.lineLimit(1)
            }
        } icon: {
            Image(systemName: systemImage)
        }
        .badge(count)
    }
}

struct SourceSpeaker: View {
    let isPlaying: Bool

    @Environment(\.backgroundProminence) private var backgroundProminence

    var body: some View {
        Image(systemName: isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
            .font(.caption)
            .foregroundStyle(backgroundProminence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(Palette.accent))
            .symbolEffect(.variableColor.iterative, options: .repeating, isActive: isPlaying)
            .accessibilityLabel(isPlaying ? Text("Now Playing") : Text("Paused"))
    }
}

private struct PlaylistThumbnail: View {
    let coverIDs: [String]
    let covers: CoverArtCache
    let isReadOnly: Bool

    var body: some View {
        Group {
            if coverIDs.count == 4 {
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        CoverView(id: coverIDs[0], size: .thumbnail, covers: covers)
                        CoverView(id: coverIDs[1], size: .thumbnail, covers: covers)
                    }
                    GridRow {
                        CoverView(id: coverIDs[2], size: .thumbnail, covers: covers)
                        CoverView(id: coverIDs[3], size: .thumbnail, covers: covers)
                    }
                }
            } else if let first = coverIDs.first {
                CoverView(id: first, size: .thumbnail, covers: covers)
            } else {
                Image(systemName: isReadOnly ? "gearshape" : "music.note.list")
            }
        }
        .frame(width: Self.side, height: Self.side)
        .clipShape(.rect(cornerRadius: Self.radius, style: .continuous))
    }

    private static let side: CGFloat = 20
    private static let radius: CGFloat = 4
}

private struct DropHighlight: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(.tint.opacity(0.16))
            .strokeBorder(.tint, lineWidth: 1.5)
            .padding(.horizontal, 4)
    }
}

private struct SidebarAccountBar: View {
    let session: AppModel.Session
    let servers: ServerManagement

    @Environment(AppModel.self) private var app
    @State private var isHovered = false

    static let height: CGFloat = 54

    private var isSelected: Bool { session.playlists.selection == .server }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                Button {
                    session.playlists.selection = .server
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "server.rack")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(.tint, in: .rect(cornerRadius: 7, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: app.accountList.title(for: session.account))
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(app.connection.statusColor)
                                    .frame(width: 6, height: 6)
                                Text(statusText)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Server Details"))

                if app.isSynchronizing {
                    SyncSpinner()
                        .frame(width: 12, height: 12)
                        .accessibilityLabel("Syncing library")
                }

                Menu {
                    ServerMenuItems(management: servers)
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .contentShape(.rect)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(String(localized: "Server Options"))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.quaternary.opacity(isSelected ? 1 : isHovered ? 0.6 : 0))
            )
            .padding(.horizontal, 8)
            .frame(maxHeight: .infinity)
            .onHover { isHovered = $0 }
            .contextMenu { ServerMenuItems(management: servers) }
        }
        .frame(height: Self.height)
        .background(.bar, ignoresSafeAreaEdges: .bottom)
        .allowsWindowActivationEvents(true)
    }

    private var statusText: String {
        if app.isSynchronizing { return String(localized: "Syncing library") }
        return switch app.connection {
        case .online: String(localized: "Connected")
        case .offline: String(localized: "Server unreachable")
        case .unauthorized: String(localized: "Sign-in failed")
        case .unknown: String(localized: "Connecting…")
        }
    }
}

private struct OverlayScroller: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ probe: Probe, context: Context) {}

    final class Probe: NSView {
        private static let holds = NSMapTable<NSScrollView, NSKeyValueObservation>.weakToStrongObjects()

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, let scrollView = enclosingScrollView,
                  Self.holds.object(forKey: scrollView) == nil else { return }
            scrollView.scrollerStyle = .overlay
            let observation = scrollView.observe(\.scrollerStyle) { scrollView, _ in
                MainActor.assumeIsolated {
                    if scrollView.scrollerStyle != .overlay { scrollView.scrollerStyle = .overlay }
                }
            }
            Self.holds.setObject(observation, forKey: scrollView)
        }
    }
}
private extension View {
    func sidebarItem(_ item: SidebarItem, selected: SidebarItem?) -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .tag(item)
            .simultaneousGesture(TapGesture().onEnded {
                if selected == item { WindowState.shared.rootRequests += 1 }
            })
    }
}
#endif
