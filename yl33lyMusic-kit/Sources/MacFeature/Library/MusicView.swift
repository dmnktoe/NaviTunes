#if os(macOS)
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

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
}

struct MusicView: View {
    let session: AppModel.Session

    @AppStorage(SettingsKey.musicViewMode) private var mode = MusicViewMode.list
    @AppStorage(SettingsKey.showColumnBrowser) private var showBrowser = false
    @AppStorage(SettingsKey.columnBrowserHeight) private var browserHeight = BrowserHeight.standard
    @AppStorage(SettingsKey.trackSortField) private var sortField = TrackSortField.albumArtist
    @State private var browserSelection = BrowserSelection()
    @State private var browserMounted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var content: LibraryContent { session.content }

    var body: some View {
        @Bindable var content = session.content

        Group {
            switch mode {
            case .albumList:
                list(artwork: true)
            case .list, .grid, .coverFlow:
                list(artwork: false)
            }
        }
        .onChange(of: mode, initial: true) {
            if mode == .grid || mode == .coverFlow { mode = .list }
            if mode == .albumList, !TrackTable.Artwork.groupingFields.contains(sortField) {
                sortField = .albumArtist
            }
        }
        .onChange(of: showBrowser, initial: true) {
            if showBrowser { browserMounted = true }
        }
        .onChange(of: session.playlists.reveal, initial: true) { _, wanted in
            guard let wanted else { return }
            session.playlists.reveal = nil
            reveal(wanted)
        }
    }

    private func list(artwork: Bool) -> some View {
        GeometryReader { geometry in
            let limit = max(BrowserHeight.minimum, geometry.size.height - 150)
            VStack(spacing: 0) {
                BrowserDrawer(progress: showBrowser ? 1 : 0, keepsContent: browserMounted) {
                    ColumnBrowserView(browser: content.browser, selection: $browserSelection)
                        .frame(height: min(max(browserHeight, BrowserHeight.minimum), limit))
                    SplitHandle(height: $browserHeight, range: BrowserHeight.minimum...limit)
                }
                .animation(reduceMotion ? nil : Motion.standard, value: showBrowser)
                TrackListView(
                    content: content, playback: session.playback, playlists: session.playlists, filter: filter,
                    onReveal: reveal, covers: artwork ? session.covers : nil
                )
                .id(artwork)
                .environment(\.offersColumnBrowser, true)
            }
        }
    }

    private var filter: TrackFilter {
        let selection = showBrowser ? browserSelection : BrowserSelection()
        return TrackFilter(genre: selection.genre, artistKey: selection.artistKey, albumID: selection.albumID)
    }

    private func reveal(_ selection: BrowserSelection) {
        browserSelection = selection
        showBrowser = true
        if mode == .grid || mode == .coverFlow { mode = .list }
    }
}

private enum BrowserHeight {
    static let minimum = 96.0
    static let standard = 170.0
}

private struct BrowserDrawer<Content: View>: View, Animatable {
    var progress: Double
    let keepsContent: Bool
    @ViewBuilder let content: Content

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let collapsed = progress <= 0
        DrawerLayout(progress: progress) {
            if !collapsed || keepsContent {
                VStack(spacing: 0) { content }
                    .disabled(collapsed)
                    .accessibilityHidden(collapsed)
            }
        }
        .clipped()
    }
}

private struct DrawerLayout: Layout {
    let progress: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let natural = naturalSize(of: subviews, width: proposal.width)
        return CGSize(width: proposal.width ?? natural.width, height: natural.height * min(max(progress, 0), 1))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let natural = naturalSize(of: subviews, width: bounds.width)
        for subview in subviews {
            subview.place(
                at: CGPoint(x: bounds.minX, y: bounds.maxY), anchor: .bottomLeading,
                proposal: ProposedViewSize(width: bounds.width, height: natural.height)
            )
        }
    }

    private func naturalSize(of subviews: Subviews, width: CGFloat?) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: nil)) ?? .zero
    }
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
    @AppStorage(SettingsKey.musicViewMode, store: AppProfile.defaults) private var mode = MusicViewMode.list
    @AppStorage(SettingsKey.showColumnBrowser, store: AppProfile.defaults) private var showBrowser = false
    @AppStorage(SettingsKey.showPlaylistHeader, store: AppProfile.defaults) private var showHeader = true
    @AppStorage(SettingsKey.showsMenuBarPlayer, store: AppProfile.defaults) private var showsMenuBarPlayer = true
    @AppStorage(SettingsKey.trackSortField, store: AppProfile.defaults) private var sortField = TrackSortField.albumArtist
    @AppStorage(SettingsKey.trackSortAscending, store: AppProfile.defaults) private var sortAscending = true

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            viewItems.labelStyle(.titleAndIcon)
        }
    }

    @ViewBuilder
    private var viewItems: some View {
        Picker("View", selection: $mode) {
            Label("as Song List", systemImage: MusicViewMode.list.systemImage)
                .tag(MusicViewMode.list)
                .keyboardShortcut("3", modifiers: [.command, .option])
            Label("as Album List", systemImage: MusicViewMode.albumList.systemImage)
                .tag(MusicViewMode.albumList)
                .keyboardShortcut("4", modifiers: [.command, .option])
        }
        .pickerStyle(.inline)
        .labelsHidden()

        Button(
            showBrowser ? String(localized: "Hide Column Browser") : String(localized: "Show Column Browser"),
            systemImage: "rectangle.split.3x1"
        ) {
            showBrowser.toggle()
        }
        .keyboardShortcut("b")

        Button(
            showHeader ? String(localized: "Hide Playlist Header") : String(localized: "Show Playlist Header"),
            systemImage: "rectangle.topthird.inset.filled"
        ) {
            showHeader.toggle()
        }

        Toggle("Show in menu bar", systemImage: "music.note", isOn: $showsMenuBarPlayer)

        Button("Show View Options", systemImage: "slider.horizontal.3") { ViewOptionsPresenter.shared.toggle() }
            .keyboardShortcut("j")

        Menu("Sort By", systemImage: "arrow.up.arrow.down") {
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
#endif

