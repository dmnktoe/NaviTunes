#if os(macOS)
import AppKit
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct CoverFlowView: View {
    let session: AppModel.Session
    @Binding var target: String?
    let filter: TrackFilter
    let section: BrowseSection
    let onReveal: (BrowserSelection) -> Void

    @AppStorage private var stageHeight: Double
    @AppStorage private var storedAlbum: String

    @State private var position = 0.0
    @State private var listAlbum: String?
    @State private var settle: Task<Void, Never>?
    @State private var listUpdate: Task<Void, Never>?
    @State private var positionAtDragStart: Double?
    @State private var didSetUp = false
    @FocusState private var isFocused: Bool
    @Environment(\.openLibraryPage) private var openPage
    @Environment(\.isEnabled) private var isEnabled

    init(
        session: AppModel.Session, target: Binding<String?>, filter: TrackFilter,
        section: BrowseSection, onReveal: @escaping (BrowserSelection) -> Void
    ) {
        self.session = session
        _target = target
        self.filter = filter
        self.section = section
        self.onReveal = onReveal
        let heightKey = section == .albums ? SettingsKey.coverFlowHeight : section.displayKey(SettingsKey.coverFlowHeight)
        let albumKey = section == .albums ? SettingsKey.coverFlowAlbum : section.displayKey(SettingsKey.coverFlowAlbum)
        _stageHeight = AppStorage(wrappedValue: StageHeight.standard, heightKey)
        _storedAlbum = AppStorage(wrappedValue: "", albumKey)
    }

    private var content: LibraryContent { session.content }
    private var playback: Playback { session.playback }

    var body: some View {
        let albums = filter.apply(to: content.albums)
        Group {
            if albums.isEmpty {
                LibraryEmptyState(search: "", isFiltered: false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .safeAreaInset(edge: .bottom, spacing: 0) { StatusBar(text: "") }
            } else {
                let index = Self.index(for: position, count: albums.count)
                GeometryReader { geometry in
                    let limit = max(StageHeight.minimum, geometry.size.height - 150)
                    VStack(spacing: 0) {
                        stage(albums, index: index)
                            .frame(height: min(max(stageHeight, StageHeight.minimum), limit))
                        SplitHandle(height: $stageHeight, range: StageHeight.minimum...limit)
                        TrackListView(
                            content: content, playback: playback, playlists: session.playlists,
                            filter: TrackFilter(albumID: listAlbum ?? albums[index].id), section: section, onReveal: onReveal
                        )
                    }
                }
                .onChange(of: index, initial: true) { centered(albums[index]) }
            }
        }
        .onChange(of: albums.map(\.id), initial: true) { _, ids in arrange(ids) }
        .onChange(of: target) { show(target, in: albums.map(\.id)) }
        .onDisappear {
            settle?.cancel()
            listUpdate?.cancel()
        }
    }

    // MARK: - Stage

    private func stage(_ albums: [AlbumRow], index: Int) -> some View {
        let album = albums[index]
        return GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                LinearGradient(
                    colors: [.black, Color(white: 0.03), Color(white: 0.11)],
                    startPoint: .top, endPoint: .bottom
                )
                RadialGradient(
                    colors: [.white.opacity(0.1), .clear], center: UnitPoint(x: 0.5, y: 0.42),
                    startRadius: 0, endRadius: max(geometry.size.width * 0.42, 200)
                )
                .allowsHitTesting(false)

                CoverFlowStage(
                    position: position, albums: albums, covers: session.covers,
                    size: CGSize(width: geometry.size.width, height: max(geometry.size.height - Self.captionHeight, 60)),
                    settledIndex: position == position.rounded() ? index : nil,
                    onSelect: { move(to: $0, count: albums.count) },
                    onOpen: { album in
                        if let openPage {
                            openPage(.album(album.id))
                        } else {
                            onReveal(BrowserSelection(artistKey: album.artistKey, albumID: album.id))
                        }
                    }
                )
                .frame(maxHeight: .infinity, alignment: .top)

                caption(album, count: albums.count)
            }
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { drag in
                        let start = positionAtDragStart ?? position
                        positionAtDragStart = start
                        settle?.cancel()
                        position = Self.clamp(start - drag.translation.width / Self.pointsPerAlbum, count: albums.count)
                    }
                    .onEnded { _ in
                        positionAtDragStart = nil
                        snap(after: .zero)
                    }
            )
            .background(ScrollCatcher { event in scrolled(event, count: albums.count) })
        }
        .clipped()
        .environment(\.colorScheme, .dark)
        .allowsWindowActivationEvents(true)
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear { isFocused = true }
        .onChange(of: isEnabled) { isFocused = isEnabled }
        .onKeyPress(.leftArrow) {
            move(to: index - 1, count: albums.count)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            move(to: index + 1, count: albums.count)
            return .handled
        }
        .onKeyPress(.return) {
            play(album)
            return .handled
        }
        .contextMenu {
            Group {
                Button("Play", systemImage: TrackMenuIcon.play) { play(album) }
                Button("Play Next", systemImage: TrackMenuIcon.playNext) { playback.playNext(playback.albumTrackIDs(album.id)) }
                Button("Add to Up Next", systemImage: TrackMenuIcon.enqueue) { playback.enqueue(playback.albumTrackIDs(album.id)) }
                Divider()
                Button("Show Artist", systemImage: TrackMenuIcon.artist) { onReveal(BrowserSelection(artistKey: album.artistKey)) }
            }
            .labelStyle(.titleAndIcon)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cover Flow")
        .accessibilityValue("\(album.name), \(album.artist), album \(index + 1) of \(albums.count)")
        .accessibilityAdjustableAction { direction in
            move(to: index + (direction == .increment ? 1 : -1), count: albums.count)
        }
    }

    private static let captionHeight: CGFloat = 70
    private static let pointsPerAlbum: CGFloat = 70

    private func caption(_ album: AlbumRow, count: Int) -> some View {
        VStack(spacing: 1) {
            Text(album.name.isEmpty ? String(localized: "Unknown Album") : album.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .transaction(value: album.id) { $0.animation = nil }
            Text(album.artist.isEmpty ? String(localized: "Unknown Artist") : album.artist)
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(Emphasis.secondaryOnArtwork))
                .transaction(value: album.id) { $0.animation = nil }
            if count > 1 {
                FlowScrubber(
                    position: position, count: count,
                    onScrub: {
                        settle?.cancel()
                        position = Self.clamp($0, count: count)
                    },
                    onEnd: { snap(after: .zero) }
                )
                .frame(width: 280, height: 14)
                .padding(.top, 5)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .frame(height: Self.captionHeight, alignment: .bottom)
    }

    // MARK: - Flipping

    private static func clamp(_ value: Double, count: Int) -> Double {
        min(max(value, 0), Double(max(count - 1, 0)))
    }

    private static func index(for position: Double, count: Int) -> Int {
        min(max(Int(position.rounded()), 0), max(count - 1, 0))
    }

    private func move(to index: Int, count: Int) {
        isFocused = true
        settle?.cancel()
        let goal = Self.clamp(Double(index), count: count)
        let distance = abs(goal - position)
        guard distance > 0 else { return }
        withAnimation(.smooth(duration: min(0.9, 0.34 + 0.035 * distance))) { position = goal }
    }

    private func snap(after delay: Duration) {
        settle?.cancel()
        settle = Task {
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.3)) { position = position.rounded() }
        }
    }

    private func scrolled(_ event: NSEvent, count: Int) {
        let (dx, dy) = (event.scrollingDeltaX, event.scrollingDeltaY)
        let delta = abs(dx) >= abs(dy) ? dx : dy
        guard delta != 0 else { return }
        guard event.hasPreciseScrollingDeltas else {
            let steps = Int(max(-3, min(3, (-delta).rounded(.awayFromZero))))
            move(to: Self.index(for: position, count: count) + steps, count: count)
            return
        }
        position = Self.clamp(position - delta / Self.pointsPerAlbum, count: count)
        snap(after: .milliseconds(140))
    }

    private func play(_ album: AlbumRow) {
        playback.play(trackIDs: playback.albumTrackIDs(album.id), startAt: 0)
    }

    // MARK: - State

    private func centered(_ album: AlbumRow) {
        guard didSetUp else { return }
        storedAlbum = album.id
        listUpdate?.cancel()
        guard listAlbum != nil else {
            listAlbum = album.id
            return
        }
        listUpdate = Task {
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }
            listAlbum = album.id
        }
    }

    private func arrange(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        settle?.cancel()
        if !didSetUp {
            didSetUp = true
            let wanted = [target, playback.track?.albumID, storedAlbum].compactMap(\.self)
            target = nil
            position = Double(wanted.lazy.compactMap { ids.firstIndex(of: $0) }.first ?? 0)
        } else if let index = ids.firstIndex(of: storedAlbum) {
            position = Double(index)
        } else {
            position = Self.clamp(position.rounded(), count: ids.count)
        }
        let index = Self.index(for: position, count: ids.count)
        storedAlbum = ids[index]
        listUpdate?.cancel()
        listAlbum = ids[index]
    }

    private func show(_ albumID: String?, in ids: [String]) {
        guard let albumID else { return }
        target = nil
        guard let index = ids.firstIndex(of: albumID) else { return }
        move(to: index, count: ids.count)
    }
}

private struct FlowScrubber: View {
    let position: Double
    let count: Int
    let onScrub: (Double) -> Void
    let onEnd: () -> Void

    @State private var isHovered = false
    @State private var isDragging = false

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let thumb = min(width * 0.3, max(36, width * 9 / Double(max(count, 1))))
            let travel = max(width - thumb, 1)
            let fraction = count > 1 ? position / Double(count - 1) : 0
            let isActive = isHovered || isDragging
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(isActive ? 0.16 : 0.1))
                    .frame(height: 4)
                Capsule()
                    .fill(.white.opacity(isActive ? 0.85 : 0.5))
                    .frame(width: thumb, height: isActive ? 6 : 4)
                    .offset(x: fraction * travel)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        isDragging = true
                        onScrub(Double((drag.location.x - thumb / 2) / travel) * Double(count - 1))
                    }
                    .onEnded { _ in
                        isDragging = false
                        onEnd()
                    }
            )
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.15), value: isActive)
        }
        .accessibilityHidden(true)
    }
}

private enum StageHeight {
    static let minimum = 220.0
    static let standard = 320.0
}

private struct CoverFlowStage: View, Animatable {
    var position: Double
    let albums: [AlbumRow]
    let covers: CoverArtCache
    let size: CGSize
    let settledIndex: Int?
    let onSelect: (Int) -> Void
    let onOpen: (AlbumRow) -> Void

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    private struct Item: Identifiable {
        let index: Int
        let album: AlbumRow
        var id: String { album.id }
    }

    private static let reflection: CGFloat = 0.42
    private static let tilt = 64.0
    private static let sideScale = 0.84

    var body: some View {
        let side = max(60, min(size.height * 0.74, size.width * 0.36, 360))
        let gap = side * 0.75
        let spacing = side * 0.2
        let reach = min(16, Int((size.width / 2 / spacing).rounded(.up)) + 1)
        let first = max(0, Int(position.rounded(.down)) - reach)
        let last = min(albums.count - 1, Int(position.rounded(.up)) + reach)
        let items = first <= last ? (first...last).map { Item(index: $0, album: albums[$0]) } : []
        let top = max(8, (size.height - side * 1.1) / 2)

        ZStack(alignment: .top) {
            ForEach(items) { item in
                let distance = Double(item.index) - position
                let turn = max(-1, min(1, distance))
                let beyond = distance - turn
                FlowCover(
                    id: item.album.coverArt, covers: covers, side: side, reflection: Self.reflection,
                    shade: 0.42 * abs(turn), isSharp: settledIndex == item.index
                )
                .rotation3DEffect(
                    .degrees(-turn * Self.tilt), axis: (x: 0, y: 1, z: 0),
                    anchor: UnitPoint(x: 0.5, y: 0.5 / (1 + Self.reflection)), perspective: 0.4
                )
                .scaleEffect(1 - (1 - Self.sideScale) * abs(turn), anchor: UnitPoint(x: 0.5, y: 1 / (1 + Self.reflection)))
                .offset(x: turn * gap + beyond * spacing)
                .onTapGesture { onSelect(item.index) }
                .simultaneousGesture(TapGesture(count: 2).onEnded { onOpen(item.album) })
                .zIndex(-abs(distance))
            }
        }
        .padding(.top, top)
        .frame(width: size.width, height: size.height, alignment: .top)
    }
}

private struct FlowCover: View {
    let id: String?
    let covers: CoverArtCache
    let side: CGFloat
    let reflection: CGFloat
    let shade: Double
    let isSharp: Bool

    @State private var image: CGImage?

    private struct Request: Hashable {
        let id: String?
        let isSharp: Bool
    }

    var body: some View {
        VStack(spacing: 1) {
            face
                .frame(width: side, height: side)
                .overlay(Color.black.opacity(shade))
            face
                .frame(width: side, height: side)
                .scaleEffect(x: 1, y: -1)
                .overlay(Color.black.opacity(shade))
                .mask {
                    LinearGradient(
                        colors: [.white.opacity(0.34), .white.opacity(0.08), .clear],
                        startPoint: .top, endPoint: UnitPoint(x: 0.5, y: reflection)
                    )
                }
                .frame(height: side * reflection, alignment: .top)
                .clipped()
        }
        .task(id: Request(id: id, isSharp: isSharp)) {
            guard let id else {
                image = nil
                return
            }
            image = covers.cachedImage(id: id, size: .large) ?? covers.cachedImage(id: id, size: .grid)
            if image == nil {
                image = try? await covers.image(id: id, size: .grid)
            }
            guard isSharp, covers.cachedImage(id: id, size: .large) == nil else { return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let large = try? await covers.image(id: id, size: .large) else { return }
            image = large
        }
    }

    @ViewBuilder
    private var face: some View {
        if let image {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
                .aspectRatio(1, contentMode: .fill)
        } else {
            Rectangle().fill(Color(white: 0.2))
                .overlay {
                    Image(systemName: "music.note")
                        .font(.system(size: side * 0.3))
                        .foregroundStyle(.white.opacity(0.25))
                }
        }
    }
}

private struct ScrollCatcher: NSViewRepresentable {
    let onScroll: (NSEvent) -> Void

    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ probe: Probe, context: Context) {
        probe.onScroll = onScroll
        probe.isActive = context.environment.isEnabled
    }

    static func dismantleNSView(_ probe: Probe, coordinator: ()) { probe.stop() }

    final class Probe: NSView {
        var onScroll: ((NSEvent) -> Void)?
        var isActive = true
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, self.isActive, let window = self.window, event.window === window else { return event }
                guard window.attachedSheet == nil, self.bounds.contains(self.convert(event.locationInWindow, from: nil)) else {
                    return event
                }
                self.onScroll?(event)
                return nil
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
#endif

