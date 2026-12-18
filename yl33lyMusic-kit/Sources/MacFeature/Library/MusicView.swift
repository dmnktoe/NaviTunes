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

enum ViewModeSwitchMetric {
    static let segment: CGFloat = 32
    static let gap = Spacing.s
    static let edge = Spacing.xs
    static let disabledOpacity = 0.4
}

struct ViewModeSwitch<Mode: Hashable>: View {
    @Binding var mode: Mode
    let modes: [Mode]
    let title: (Mode) -> String
    let systemImage: (Mode) -> String

    @Environment(\.isEnabled) private var isEnabled
    @Namespace private var pill
    @State private var hovered: Mode?

    private typealias Metric = ViewModeSwitchMetric

    var body: some View {
        HStack(spacing: Metric.gap) {
            ForEach(modes, id: \.self) { item in
                let isSelected = item == mode
                Button {
                    mode = item
                } label: {
                    Image(systemName: systemImage(item))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                        .frame(width: Metric.segment, height: Metric.segment)
                        .background {
                            if isSelected {
                                Circle()
                                    .fill(.tint)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            } else if hovered == item {
                                Circle().fill(Palette.hoverFill)
                            }
                        }
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? item : (hovered == item ? nil : hovered) }
                .help(title(item))
                .accessibilityLabel(title(item))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, Metric.edge)
        .opacity(isEnabled ? 1 : Metric.disabledOpacity)
        .animation(.snappy(duration: 0.28), value: mode)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("View")
    }
}

struct MusicView: View {
    let session: AppModel.Session

    @AppStorage(SettingsKey.musicViewMode) private var mode = MusicViewMode.grid
    @AppStorage(SettingsKey.showColumnBrowser) private var showBrowser = false
    @AppStorage(SettingsKey.columnBrowserHeight) private var browserHeight = BrowserHeight.standard
    @AppStorage(SettingsKey.trackSortField) private var sortField = TrackSortField.albumArtist
    @State private var browserSelection = BrowserSelection()
    @State private var flowTarget: String?
    @State private var browserMounted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                    filter: TrackFilter(), onReveal: reveal
                )
            case .coverFlow:
                CoverFlowView(session: session, target: $flowTarget, onReveal: reveal)
            }
        }
        .onChange(of: mode, initial: true) {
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
    @AppStorage(SettingsKey.musicViewMode, store: AppProfile.defaults) private var mode = MusicViewMode.grid
    @AppStorage(SettingsKey.showColumnBrowser, store: AppProfile.defaults) private var showBrowser = false
    @AppStorage(SettingsKey.showPlaylistHeader, store: AppProfile.defaults) private var showHeader = true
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

            Button(showHeader ? String(localized: "Hide Playlist Header") : String(localized: "Show Playlist Header")) {
                withAnimation(Motion.standard) { showHeader.toggle() }
            }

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

