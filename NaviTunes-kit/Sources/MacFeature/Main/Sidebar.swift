#if os(macOS)
import AppKit
import LibraryStore
import NaviTunesCore
import SwiftData
import SwiftUI

struct Sidebar: View {
    let session: AppModel.Session
    let smartLists: SmartLists

    @Environment(AppModel.self) private var app
    @Query(sort: [SortDescriptor(\LibraryPlaylist.sortName), SortDescriptor(\LibraryPlaylist.id)])
    private var playlists: [LibraryPlaylist]
    @State private var deleting: PlaylistsModel.Summary?
    @State private var servers = ServerManagement()
    @State private var artworkInset: CGFloat = 0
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
                Label("Songs", systemImage: "music.note")
                    .tag(SidebarItem.music)
                Label("Artists", systemImage: "music.mic")
                    .tag(SidebarItem.artists)
                Label("Albums", systemImage: "square.stack")
                    .tag(SidebarItem.albums)
                Label("Genres", systemImage: "guitars")
                    .tag(SidebarItem.genres)
                Label("Radio", systemImage: "dot.radiowaves.left.and.right")
                    .tag(SidebarItem.radio)
            }

            Section("Server") {
                HStack(spacing: 6) {
                    Label(session.account.displayName, systemImage: "server.rack")
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    serverStatus
                }
                .tag(SidebarItem.server)
                .contextMenu { ServerMenuItems(management: servers) }
            }

            Section {
                ForEach(SmartList.allCases) { list in
                    Label(list.title, systemImage: list.systemImage)
                        .badge(smartLists.count(list))
                        .tag(SidebarItem.smart(list))
                        .contextMenu { smartMenu(list) }
                }
                ForEach(session.smartPlaylists.definitions) { playlist in
                    SmartPlaylistSidebarRow(playlist: playlist, session: session)
                        .badge(session.smartPlaylists.count(playlist.id))
                        .tag(SidebarItem.smartPlaylist(playlist.id))
                }
                ForEach(model.all) { playlist in
                    PlaylistRow(playlist: playlist, session: session) { deleting = playlist }
                        .badge(session.content.isLoaded ? playlist.trackIDs.count : 0)
                        .tag(SidebarItem.playlist(playlist.id))
                }
            } header: {
                HStack {
                    Text("Playlists")
                    Spacer()
                    HeaderAddButton { model.create() }
                        .padding(.trailing, 14)
                        .accessibilityLabel("New Playlist")
                        .help("New Playlist")
                }
            }
        }
        .listStyle(.sidebar)
        .labelStyle(SidebarLabelStyle())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear
                .frame(height: artworkInset)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) {
            SidebarArtwork(session: session, reserved: $artworkInset)
                .ignoresSafeArea(.container, edges: [.horizontal, .bottom])
        }
        .contextMenu {
            Button("New Playlist") { model.create() }
            Button("New Smart Playlist…") { session.smartPlaylists.createNew() }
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
        .alert(
            "Change Not Saved",
            isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })
        ) {
            Button("OK") { model.error = nil }
        } message: {
            Text(model.error ?? "")
        }
    }

    @ViewBuilder
    private func smartMenu(_ list: SmartList) -> some View {
        let ids = smartLists.trackIDs[list] ?? []
        Button("Play") { session.playback.play(trackIDs: ids, startAt: 0) }
            .disabled(ids.isEmpty)
        Button("Play Next") { session.playback.playNext(ids) }
            .disabled(ids.isEmpty)
        Button("Add to Up Next") { session.playback.enqueue(ids) }
            .disabled(ids.isEmpty)
        Divider()
        Button("New Smart Playlist…") { session.smartPlaylists.createNew() }
    }

    @ViewBuilder
    private var serverStatus: some View {
        if app.isSynchronizing {
            SyncSpinner()
                .frame(width: 14, height: 14)
                .help("Syncing library")
                .accessibilityLabel("Syncing library")
        } else {
            switch app.connection {
            case .offline:
                Image(systemName: "wifi.slash")
                    .foregroundStyle(.secondary)
                    .help("Server unreachable")
            case .unauthorized:
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .help("Sign-in failed")
            case .online, .unknown:
                EmptyView()
            }
        }
    }
}

private struct HeaderAddButton: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isHovered ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .frame(width: 18, height: 18)
                .background(.quaternary.opacity(isHovered ? 1 : 0), in: .rect(cornerRadius: 5))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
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
        } icon: {
            Image(systemName: playlist.isReadOnly ? "gearshape" : "music.note.list")
        }
        .listRowBackground(
            isTargeted ? RoundedRectangle(cornerRadius: 6).fill(.tint.opacity(0.25)).padding(.horizontal, 4) : nil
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
            Button {
                isExpanded.toggle()
            } label: {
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
            }
            .buttonStyle(.plain)
            .background(.bar)
            .allowsWindowActivationEvents(true)
            .help(artworkToggleTitle)
            .accessibilityLabel(artworkToggleTitle)

            Button {
                session.playlists.reveal = BrowserSelection(albumID: track.albumID)
                session.playlists.selection = .music
            } label: {
                NowPlayingCover(id: track.coverArt, covers: session.covers)
                    .frame(width: width, height: width)
            }
            .buttonStyle(.plain)
            .allowsWindowActivationEvents(true)
            .help("Show \(track.album)")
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

private struct SidebarLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            configuration.icon.scaleEffect(0.86)
        }
    }
}
#endif

