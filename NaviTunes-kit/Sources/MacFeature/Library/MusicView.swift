#if os(macOS)
import LibraryStore
import NaviTunesCore
import SwiftUI

/// How Music shows the library.
enum MusicViewMode: String, CaseIterable, Identifiable {
    case list
    case albumList
    case grid
    case coverFlow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .list: String(localized: "Song List")
        case .albumList: String(localized: "Album List")
        case .grid: String(localized: "Album Grid")
        case .coverFlow: String(localized: "Cover Flow")
        }
    }

    var systemImage: String {
        switch self {
        case .list: "list.bullet"
        case .albumList: "square.fill.text.grid.1x2"
        case .grid: "square.grid.2x2"
        case .coverFlow: "square.stack.3d.forward.dottedline"
        }
    }

    /// Width of the switch in the toolbar including spacing; the LCD takes it into account.
    static let pickerWidth: CGFloat = ViewModeSwitch.width + 20
}

/// The view switch in the toolbar: four equally wide symbols in a capsule, without dividers;
/// the selection is a pill that glides to the chosen symbol.
struct ViewModeSwitch: View {
    @Binding var mode: MusicViewMode

    @Namespace private var pill
    @State private var hovered: MusicViewMode?

    private static let segment = CGSize(width: 34, height: 26)
    private static let inset: CGFloat = 2
    static let width = segment.width * CGFloat(MusicViewMode.allCases.count) + inset * 2

    var body: some View {
        HStack(spacing: 0) {
            ForEach(MusicViewMode.allCases) { item in
                let isSelected = item == mode
                Button {
                    mode = item
                } label: {
                    Image(systemName: item.systemImage)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .frame(width: Self.segment.width, height: Self.segment.height)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(.tint.opacity(0.16))
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            } else if hovered == item {
                                Capsule().fill(.primary.opacity(0.06))
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? item : (hovered == item ? nil : hovered) }
                .help(item.title)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, Self.inset)
        // The setting reports its change late, so the animation is tied to the value itself.
        .animation(.snappy(duration: 0.28), value: mode)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("View")
    }
}

/// Music: the library as a song list, as an album list with covers (both with column browser), as an album grid
/// or as Cover Flow.
struct MusicView: View {
    let session: AppModel.Session
    @Binding var search: String

    @AppStorage(SettingsKey.musicViewMode, store: AppProfile.defaults) private var mode = MusicViewMode.grid
    @AppStorage(SettingsKey.showColumnBrowser, store: AppProfile.defaults) private var showBrowser = false
    @AppStorage(SettingsKey.columnBrowserHeight, store: AppProfile.defaults) private var browserHeight = BrowserHeight.standard
    @AppStorage(SettingsKey.trackSortField, store: AppProfile.defaults) private var sortField = TrackSortField.albumArtist
    @State private var browserSelection = BrowserSelection()
    /// Album Cover Flow should bring to the middle.
    @State private var flowTarget: String?

    private var content: LibraryContent { session.content }

    var body: some View {
        @Bindable var content = session.content

        Group {
            switch mode {
            case .list:
                list(artwork: false)
            case .albumList:
                list(artwork: true)
            case .grid:
                // The grid has no column browser; only the search applies there.
                AlbumGridView(
                    content: content, covers: session.covers, playback: session.playback,
                    filter: TrackFilter(search: search), onReveal: reveal
                )
            case .coverFlow:
                CoverFlowView(session: session, search: search, target: $flowTarget, onReveal: reveal)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ViewModeSwitch(mode: $mode)
            }
        }
        // The album list needs a sort order that keeps an album's songs together.
        .onChange(of: mode, initial: true) {
            if mode == .albumList, !TrackTable.Artwork.groupingFields.contains(sortField) {
                sortField = .albumArtist
            }
        }
        // “Show Album” from a playlist.
        .onChange(of: session.playlists.reveal, initial: true) { _, wanted in
            guard let wanted else { return }
            session.playlists.reveal = nil
            reveal(wanted)
        }
        .alert(
            "Change Not Saved",
            isPresented: Binding(get: { content.editError != nil }, set: { if !$0 { content.editError = nil } })
        ) {
            Button("OK") { content.editError = nil }
        } message: {
            Text(content.editError ?? "")
        }
    }

    @ViewBuilder
    private func list(artwork: Bool) -> some View {
        let tracks = TrackListView(
            content: content, playback: session.playback, playlists: session.playlists, filter: filter, onReveal: reveal,
            covers: artwork ? session.covers : nil
        )
        // Song list and album list are two tables with their own columns.
        .id(artwork)
        if showBrowser {
            GeometryReader { geometry in
                // The song list always keeps some room.
                let limit = max(BrowserHeight.minimum, geometry.size.height - 150)
                VStack(spacing: 0) {
                    ColumnBrowserView(browser: content.browser, selection: $browserSelection)
                        .frame(height: min(max(browserHeight, BrowserHeight.minimum), limit))
                    SplitHandle(height: $browserHeight, range: BrowserHeight.minimum...limit)
                    tracks
                }
            }
        } else {
            tracks
        }
    }

    /// Without a visible browser its selection does not apply; otherwise songs would be missing without any visible reason.
    private var filter: TrackFilter {
        let selection = showBrowser ? browserSelection : BrowserSelection()
        return TrackFilter(search: search, genre: selection.genre, artistKey: selection.artistKey, albumID: selection.albumID)
    }

    /// Shows an album or an artist in the song list, with the column browser.
    /// In Cover Flow the stage moves to the album instead.
    private func reveal(_ selection: BrowserSelection) {
        search = ""
        if mode == .coverFlow, let albumID = selection.albumID {
            flowTarget = albumID
            return
        }
        browserSelection = selection
        showBrowser = true
        if mode == .grid || mode == .coverFlow { mode = .list }
    }
}

private enum BrowserHeight {
    static let minimum = 96.0
    static let standard = 170.0
}

/// The divider between column browser and song list; dragging changes the browser's height.
struct SplitHandle: View {
    @Binding var height: Double
    let range: ClosedRange<Double>

    @State private var heightAtStart: Double?

    var body: some View {
        Divider()
            .overlay {
                Color.clear
                    .frame(height: 9)
                    .contentShape(.rect)
                    .pointerStyle(.rowResize)
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { drag in
                                let start = heightAtStart ?? min(max(height, range.lowerBound), range.upperBound)
                                heightAtStart = start
                                height = min(max(start + drag.translation.height, range.lowerBound), range.upperBound)
                            }
                            .onEnded { _ in heightAtStart = nil }
                    )
            }
            .accessibilityHidden(true)
    }
}

/// Commands in the View menu: the Music view and the column browser.
struct MusicViewCommands: Commands {
    @AppStorage(SettingsKey.musicViewMode, store: AppProfile.defaults) private var mode = MusicViewMode.grid
    @AppStorage(SettingsKey.showColumnBrowser, store: AppProfile.defaults) private var showBrowser = false
    @AppStorage(SettingsKey.trackSortField, store: AppProfile.defaults) private var sortField = TrackSortField.albumArtist
    @AppStorage(SettingsKey.trackSortAscending, store: AppProfile.defaults) private var sortAscending = true

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Picker("View", selection: $mode) {
                Text("as Song List").tag(MusicViewMode.list).keyboardShortcut("3", modifiers: [.command, .option])
                Text("as Album List").tag(MusicViewMode.albumList).keyboardShortcut("4", modifiers: [.command, .option])
                Text("as Album Grid").tag(MusicViewMode.grid).keyboardShortcut("5", modifiers: [.command, .option])
                Text("as Cover Flow").tag(MusicViewMode.coverFlow).keyboardShortcut("6", modifiers: [.command, .option])
            }
            .pickerStyle(.inline)
            .labelsHidden()

            Button(showBrowser ? String(localized: "Hide Column Browser") : String(localized: "Show Column Browser")) {
                showBrowser.toggle()
                // The browser belongs to the song list and the album list.
                if showBrowser, mode == .grid || mode == .coverFlow { mode = .list }
            }
            .keyboardShortcut("b")

            Button("Show View Options") { ViewOptionsPresenter.shared.toggle() }
                .keyboardShortcut("j")

            Menu("Sort By") {
                Picker("Column", selection: $sortField) {
                    ForEach(TrackSortField.menuOrder, id: \.self) { field in
                        Text(field.title).tag(field)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                Divider()
                Picker("Order", selection: $sortAscending) {
                    Text("Ascending").tag(true)
                    Text("Descending").tag(false)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }

            Divider()
        }
    }
}
#endif
