#if os(macOS)
import LibraryStore
import NaviTunesCore
import SwiftUI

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

    static let pickerWidth: CGFloat = ViewModeSwitch.width + 20
}

struct ViewModeSwitch: View {
    @Binding var mode: MusicViewMode

    @Namespace private var pill
    @State private var hovered: MusicViewMode?

    private static let segment: CGFloat = 32
    private static let inset: CGFloat = 2
    private static let selectedFill = 0.2
    private static let hoverFill = 0.08
    static let width = (segment + inset) * CGFloat(MusicViewMode.allCases.count) + inset

    var body: some View {
        HStack(spacing: Self.inset) {
            ForEach(MusicViewMode.allCases) { item in
                let isSelected = item == mode
                Button {
                    mode = item
                } label: {
                    Image(systemName: item.systemImage)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(isSelected ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                        .frame(width: Self.segment, height: Self.segment)
                        .background {
                            if isSelected {
                                Circle()
                                    .fill(.primary.opacity(Self.selectedFill))
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            } else if hovered == item {
                                Circle().fill(.primary.opacity(Self.hoverFill))
                            }
                        }
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? item : (hovered == item ? nil : hovered) }
                .help(item.title)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, Self.inset)
        .animation(.snappy(duration: 0.28), value: mode)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("View")
    }
}

struct MusicView: View {
    let session: AppModel.Session
    @Binding var search: String

    @AppStorage(SettingsKey.musicViewMode) private var mode = MusicViewMode.grid
    @AppStorage(SettingsKey.showColumnBrowser) private var showBrowser = false
    @AppStorage(SettingsKey.columnBrowserHeight) private var browserHeight = BrowserHeight.standard
    @AppStorage(SettingsKey.trackSortField) private var sortField = TrackSortField.albumArtist
    @State private var browserSelection = BrowserSelection()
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
        .onChange(of: mode, initial: true) {
            if mode == .albumList, !TrackTable.Artwork.groupingFields.contains(sortField) {
                sortField = .albumArtist
            }
        }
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
        .id(artwork)
        if showBrowser {
            GeometryReader { geometry in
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

    private var filter: TrackFilter {
        let selection = showBrowser ? browserSelection : BrowserSelection()
        return TrackFilter(search: search, genre: selection.genre, artistKey: selection.artistKey, albumID: selection.albumID)
    }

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

