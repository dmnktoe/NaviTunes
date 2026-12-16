#if os(macOS)
import AppKit
import LibraryStore
import NaviTunesCore
import SwiftUI

/// Cover Flow as in iTunes: at the top the albums as a row of tilted covers on a dark stage, the middle one
/// facing front with a reflection; below it the songs of the album in the middle.
///
/// Flip through with a swipe or the scroll wheel over the stage, the arrow keys, the scrubber or a
/// click on a cover. A double-click (or Return) plays the album.
struct CoverFlowView: View {
    let session: AppModel.Session
    let search: String
    /// Album the stage should bring to the middle next (“Show Album”, ⌘L).
    @Binding var target: String?
    let onReveal: (BrowserSelection) -> Void

    @AppStorage(SettingsKey.coverFlowHeight, store: AppProfile.defaults) private var stageHeight = StageHeight.standard
    @AppStorage(SettingsKey.coverFlowAlbum, store: AppProfile.defaults) private var storedAlbum = ""

    /// Position in the row of albums; whole numbers are albums, in between is flipping.
    @State private var position = 0.0
    /// Album whose songs the list shows. Follows the middle with a short delay so the list does not
    /// recompute for every album while flipping quickly.
    @State private var listAlbum: String?
    @State private var settle: Task<Void, Never>?
    @State private var listUpdate: Task<Void, Never>?
    @State private var positionAtDragStart: Double?
    @State private var didSetUp = false
    @FocusState private var isFocused: Bool

    private var content: LibraryContent { session.content }
    private var playback: Playback { session.playback }

    var body: some View {
        let albums = TrackFilter(search: search).apply(to: content.albums)
        Group {
            if albums.isEmpty {
                LibraryEmptyState(search: search, isFiltered: false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .safeAreaInset(edge: .bottom, spacing: 0) { StatusBar(text: "") }
            } else {
                let index = Self.index(for: position, count: albums.count)
                GeometryReader { geometry in
                    // The song list always keeps some room.
                    let limit = max(StageHeight.minimum, geometry.size.height - 150)
                    VStack(spacing: 0) {
                        stage(albums, index: index)
                            .frame(height: min(max(stageHeight, StageHeight.minimum), limit))
                        SplitHandle(height: $stageHeight, range: StageHeight.minimum...limit)
                        TrackListView(
                            content: content, playback: playback, playlists: session.playlists,
                            filter: TrackFilter(albumID: listAlbum ?? albums[index].id), onReveal: onReveal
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
                // A faint spotlight sets the middle apart from the edges.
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
                    onPlay: { play(albums[$0]) }
                )
                .frame(maxHeight: .infinity, alignment: .top)

                caption(album, count: albums.count)
            }
            .contentShape(.rect)
            // Dragging flips like swiping.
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
        // Even in a background window the first click flips.
        .allowsWindowActivationEvents(true)
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        // The arrow keys flip right away, without having to click the stage first.
        .onAppear { isFocused = true }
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
            Button("Play") { play(album) }
            Button("Play Next") { playback.playNext(playback.albumTrackIDs(album.id)) }
            Button("Add to Up Next") { playback.enqueue(playback.albumTrackIDs(album.id)) }
            Divider()
            Button("Show Artist") { onReveal(BrowserSelection(artistKey: album.artistKey)) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cover Flow")
        .accessibilityValue("\(album.name), \(album.artist), album \(index + 1) of \(albums.count)")
        .accessibilityAdjustableAction { direction in
            move(to: index + (direction == .increment ? 1 : -1), count: albums.count)
        }
    }

    /// Height of the album caption and scrubber below the covers.
    private static let captionHeight: CGFloat = 70
    /// How far to swipe or drag to flip by one album.
    private static let pointsPerAlbum: CGFloat = 70

    private func caption(_ album: AlbumRow, count: Int) -> some View {
        VStack(spacing: 1) {
            Text(album.name.isEmpty ? String(localized: "Unknown Album") : album.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .transaction(value: album.id) { $0.animation = nil }
            Text(album.artist.isEmpty ? String(localized: "Unknown Artist") : album.artist)
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.62))
                // The text switches without a transition; cross-fading would overlap two names while flipping.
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

    /// Moves smoothly to an album; long jumps take a little longer.
    private func move(to index: Int, count: Int) {
        isFocused = true
        settle?.cancel()
        let goal = Self.clamp(Double(index), count: count)
        let distance = abs(goal - position)
        guard distance > 0 else { return }
        withAnimation(.smooth(duration: min(0.9, 0.34 + 0.035 * distance))) { position = goal }
    }

    /// Snaps to the nearest album once flipping has come to rest.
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
            // A scroll wheel reports detents: each flips smoothly by one album, fast spinning by up to three.
            let steps = Int(max(-3, min(3, (-delta).rounded(.awayFromZero))))
            move(to: Self.index(for: position, count: count) + steps, count: count)
            return
        }
        // A trackpad reports points; the covers follow the finger.
        position = Self.clamp(position - delta / Self.pointsPerAlbum, count: count)
        // The momentum after lifting the fingers arrives as events too; snapping happens only afterwards.
        snap(after: .milliseconds(140))
    }

    private func play(_ album: AlbumRow) {
        playback.play(trackIDs: playback.albumTrackIDs(album.id), startAt: 0)
    }

    // MARK: - State

    /// The album in the middle changed.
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

    /// The row of albums is new (first appearance, search, sync): the stage stays on the same album.
    private func arrange(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        settle?.cancel()
        if !didSetUp {
            didSetUp = true
            // First a requested album, otherwise the playing one, otherwise the one from last time.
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

/// The scrubber below the covers: a thin track whose thumb shows where in the collection you are.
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
            // The thumb is as wide as the share of visible albums, but never tiny.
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

/// The covers themselves. The position is animatable: on a jump SwiftUI computes every intermediate
/// position, and the covers travel through the middle instead of just gliding from start to end.
private struct CoverFlowStage: View, Animatable {
    var position: Double
    let albums: [AlbumRow]
    let covers: CoverArtCache
    let size: CGSize
    /// Album the stage rests on; it gets the high-resolution cover.
    let settledIndex: Int?
    let onSelect: (Int) -> Void
    let onPlay: (Int) -> Void

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    private struct Item: Identifiable {
        let index: Int
        let album: AlbumRow
        var id: String { album.id }
    }

    /// Height of the reflection as a share of the cover height.
    private static let reflection: CGFloat = 0.42
    /// Angle of the side covers.
    private static let tilt = 64.0
    /// Side covers are a little smaller, so even their front edge never overlaps the middle one.
    private static let sideScale = 0.84

    var body: some View {
        // The cover fills the height except for a margin and part of the reflection.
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
                // Between the middle and the first neighbor the cover turns; further out it only shifts.
                let turn = max(-1, min(1, distance))
                let beyond = distance - turn
                FlowCover(
                    id: item.album.coverArt, covers: covers, side: side, reflection: Self.reflection,
                    shade: 0.42 * abs(turn), isSharp: settledIndex == item.index
                )
                .rotation3DEffect(
                    // The covers face the middle: the outer edge is in front, the inner edge recedes.
                    .degrees(-turn * Self.tilt), axis: (x: 0, y: 1, z: 0),
                    anchor: UnitPoint(x: 0.5, y: 0.5 / (1 + Self.reflection)), perspective: 0.4
                )
                .scaleEffect(1 - (1 - Self.sideScale) * abs(turn), anchor: UnitPoint(x: 0.5, y: 1 / (1 + Self.reflection)))
                .offset(x: turn * gap + beyond * spacing)
                // A single click acts at once and does not wait for a possible second click.
                .onTapGesture { onSelect(item.index) }
                .simultaneousGesture(TapGesture(count: 2).onEnded { onPlay(item.index) })
                // Last, so the stack sees it: covers closer to the middle lie on top.
                .zIndex(-abs(distance))
            }
        }
        .padding(.top, top)
        .frame(width: size.width, height: size.height, alignment: .top)
    }
}

/// A cover with its reflection on the floor.
private struct FlowCover: View {
    let id: String?
    let covers: CoverArtCache
    let side: CGFloat
    let reflection: CGFloat
    /// Darkening from 0 to 1; side covers recede.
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
            // What is already in memory appears at once; the grid image is usually there already.
            image = covers.cachedImage(id: id, size: .large) ?? covers.cachedImage(id: id, size: .grid)
            if image == nil {
                image = try? await covers.image(id: id, size: .grid)
            }
            // When the stage rests on this album, the large image follows.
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

/// Catches swipes and the scroll wheel over the stage. SwiftUI only passes these events to scroll views,
/// so the view listens to its window's events itself.
private struct ScrollCatcher: NSViewRepresentable {
    let onScroll: (NSEvent) -> Void

    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ probe: Probe, context: Context) { probe.onScroll = onScroll }

    static func dismantleNSView(_ probe: Probe, coordinator: ()) { probe.stop() }

    final class Probe: NSView {
        var onScroll: ((NSEvent) -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, let window = self.window, event.window === window else { return event }
                // Only over the stage, and not when something else lies on top (popover, sheet).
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
