import LibraryStore
import SwiftUI

/// Wie „Musik“ die Mediathek zeigt.
enum MusicViewMode: String, CaseIterable, Identifiable {
    case list
    case albumList
    case grid
    case coverFlow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .list: "Titelliste"
        case .albumList: "Albumliste"
        case .grid: "Albumraster"
        case .coverFlow: "Cover Flow"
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

    /// Breite des Umschalters in der Toolbar samt Abstand; das LCD rechnet damit.
    static let pickerWidth: CGFloat = ViewModeSwitch.width + 20
}

/// Der Umschalter der Ansichten in der Toolbar: vier gleich breite Symbole in einer Kapsel, ohne
/// Trennstriche; die Auswahl ist ein Kissen, das zum gewählten Symbol gleitet.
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
        // Die Einstellung meldet ihren Wechsel verzögert; darum hängt die Bewegung am Wert selbst.
        .animation(.snappy(duration: 0.28), value: mode)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Darstellung")
    }
}

/// „Musik“: die Mediathek als Titelliste, als Albumliste mit Covern (beide mit Spaltenbrowser), als Albumraster
/// oder als Cover Flow.
struct MusicView: View {
    let session: AppModel.Session
    @Binding var search: String

    @AppStorage(SettingsKey.musicViewMode, store: AppProfile.defaults) private var mode = MusicViewMode.grid
    @AppStorage(SettingsKey.showColumnBrowser, store: AppProfile.defaults) private var showBrowser = false
    @AppStorage(SettingsKey.columnBrowserHeight, store: AppProfile.defaults) private var browserHeight = BrowserHeight.standard
    @AppStorage(SettingsKey.trackSortField, store: AppProfile.defaults) private var sortField = TrackSortField.albumArtist
    @State private var browserSelection = BrowserSelection()
    /// Album, das Cover Flow in die Mitte holen soll.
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
                // Das Raster kennt keinen Spaltenbrowser; dort zählt nur die Suche.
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
        // Die Albumliste braucht eine Sortierung, bei der die Titel eines Albums beisammenstehen.
        .onChange(of: mode, initial: true) {
            if mode == .albumList, !TrackTable.Artwork.groupingFields.contains(sortField) {
                sortField = .albumArtist
            }
        }
        // „Album anzeigen“ aus einer Wiedergabeliste.
        .onChange(of: session.playlists.reveal, initial: true) { _, wanted in
            guard let wanted else { return }
            session.playlists.reveal = nil
            reveal(wanted)
        }
        .alert(
            "Änderung nicht gespeichert",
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
        // Titelliste und Albumliste sind zwei Tabellen mit eigenen Spalten.
        .id(artwork)
        if showBrowser {
            GeometryReader { geometry in
                // Der Titelliste bleibt immer ein Rest.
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

    /// Ohne sichtbaren Browser gilt dessen Auswahl nicht: Sonst fehlten Titel, ohne dass man sähe, warum.
    private var filter: TrackFilter {
        let selection = showBrowser ? browserSelection : BrowserSelection()
        return TrackFilter(search: search, genre: selection.genre, artistKey: selection.artistKey, albumID: selection.albumID)
    }

    /// Zeigt ein Album oder einen Interpreten in der Titelliste, mit Spaltenbrowser.
    /// In Cover Flow fährt die Bühne stattdessen zum Album.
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

/// Die Trennlinie zwischen Spaltenbrowser und Titelliste; Ziehen ändert die Höhe des Browsers.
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

/// Befehle im Menü „Darstellung“: Ansicht von „Musik“ und Spaltenbrowser.
struct MusicViewCommands: Commands {
    @AppStorage(SettingsKey.musicViewMode, store: AppProfile.defaults) private var mode = MusicViewMode.grid
    @AppStorage(SettingsKey.showColumnBrowser, store: AppProfile.defaults) private var showBrowser = false
    @AppStorage(SettingsKey.trackSortField, store: AppProfile.defaults) private var sortField = TrackSortField.albumArtist
    @AppStorage(SettingsKey.trackSortAscending, store: AppProfile.defaults) private var sortAscending = true

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Picker("Darstellung", selection: $mode) {
                Text("Als Titelliste").tag(MusicViewMode.list).keyboardShortcut("3", modifiers: [.command, .option])
                Text("Als Albumliste").tag(MusicViewMode.albumList).keyboardShortcut("4", modifiers: [.command, .option])
                Text("Als Albumraster").tag(MusicViewMode.grid).keyboardShortcut("5", modifiers: [.command, .option])
                Text("Als Cover Flow").tag(MusicViewMode.coverFlow).keyboardShortcut("6", modifiers: [.command, .option])
            }
            .pickerStyle(.inline)
            .labelsHidden()

            Button(showBrowser ? "Spaltenbrowser ausblenden" : "Spaltenbrowser einblenden") {
                showBrowser.toggle()
                // Der Browser gehört zu Titel- und Albumliste.
                if showBrowser, mode == .grid || mode == .coverFlow { mode = .list }
            }
            .keyboardShortcut("b")

            Button("Darstellungsoptionen …") { ViewOptionsPresenter.shared.toggle() }
                .keyboardShortcut("j")

            Menu("Titelliste sortieren nach") {
                Picker("Spalte", selection: $sortField) {
                    ForEach(TrackSortField.menuOrder, id: \.self) { field in
                        Text(field.title).tag(field)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                Divider()
                Picker("Richtung", selection: $sortAscending) {
                    Text("Aufsteigend").tag(true)
                    Text("Absteigend").tag(false)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }

            Divider()
        }
    }
}
