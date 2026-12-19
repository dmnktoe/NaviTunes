#if os(macOS)
import AppKit
import LibraryStore
import yl33lyMusicCore
import SwiftUI

enum RowDensity: String, CaseIterable, Identifiable {
    case compact
    case standard
    case roomy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: String(localized: "Compact")
        case .standard: String(localized: "Standard")
        case .roomy: String(localized: "Roomy")
        }
    }

    var padding: CGFloat {
        switch self {
        case .compact: 4
        case .standard: 8
        case .roomy: 14
        }
    }
}

enum RowTextSize: String, CaseIterable, Identifiable {
    case small
    case standard
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: String(localized: "Small")
        case .standard: String(localized: "Standard")
        case .large: String(localized: "Large")
        }
    }

    var points: CGFloat {
        switch self {
        case .small: 11
        case .standard: 13
        case .large: 15
        }
    }
}

enum CoverSizes {
    static let grid = 90.0...220.0
    static let gridStandard = 150.0
    static let list = 48.0...200.0
    static let listStandard = 102.0
}

struct TrackListAppearance: Equatable {
    var rowHeight: CGFloat = 24
    var fontSize: CGFloat = 13
    var stripes = true
    var lines = false
    var coverSize: CGFloat = CoverSizes.listStandard

    init() {}

    init(density: RowDensity, textSize: RowTextSize, stripes: Bool, lines: Bool, coverSize: Double) {
        fontSize = textSize.points
        rowHeight = (fontSize * 1.25).rounded() + density.padding
        self.stripes = stripes
        self.lines = lines
        self.coverSize = min(max(coverSize, CoverSizes.list.lowerBound), CoverSizes.list.upperBound)
    }
}

@Observable
final class ViewOptionsPresenter {
    static let shared = ViewOptionsPresenter()

    var isShown = false
    var hasHost = false
    var columnsRevision = 0
    @ObservationIgnored weak var table: NSTableView?

    func toggle() {
        isShown = hasHost && !isShown
    }

    func column(_ field: TrackSortField) -> NSTableColumn? {
        table?.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(field.rawValue))
    }
}

enum TrackColumnGroup: CaseIterable, Identifiable {
    case music
    case activity
    case file

    var id: Self { self }

    var title: String {
        switch self {
        case .music: String(localized: "Library")
        case .activity: String(localized: "Activity")
        case .file: String(localized: "File")
        }
    }

    var fields: [TrackSortField] {
        switch self {
        case .music: [.artist, .album, .albumArtist, .genre, .year, .trackNumber, .duration]
        case .activity: [.rating, .playCount, .dateAdded, .lastPlayed]
        case .file: [.format, .bitRate, .size]
        }
    }

    static func symbol(for field: TrackSortField) -> String {
        switch field {
        case .artist: "music.mic"
        case .album: "square.stack"
        case .albumArtist: "person.crop.square"
        case .genre: "guitars"
        case .year: "calendar"
        case .trackNumber: "number"
        case .duration: "clock"
        case .rating: "star"
        case .playCount: "play.circle"
        case .dateAdded: "calendar.badge.plus"
        case .lastPlayed: "clock.arrow.circlepath"
        case .format: "waveform"
        case .bitRate: "speedometer"
        case .size: "internaldrive"
        case .title: "music.note"
        case .favorite: "heart"
        }
    }

    static func setVisible(_ visible: Bool, field: TrackSortField, in table: NSTableView?) {
        guard let table, let column = table.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(field.rawValue)),
              column.isHidden == visible else { return }
        column.isHidden = !visible
        (table as? TrackTableView)?.fitColumns()
        ViewOptionsPresenter.shared.columnsRevision += 1
    }
}

struct TrackDisplaySettings: DynamicProperty {
    let section: BrowseSection?
    @AppStorage var density: RowDensity
    @AppStorage var textSize: RowTextSize
    @AppStorage var stripes: Bool
    @AppStorage var lines: Bool

    init(section: BrowseSection? = nil) {
        self.section = section
        _density = AppStorage(wrappedValue: .standard, section?.displayKey(SettingsKey.trackRowDensity) ?? SettingsKey.trackRowDensity)
        _textSize = AppStorage(wrappedValue: .standard, section?.displayKey(SettingsKey.trackTextSize) ?? SettingsKey.trackTextSize)
        _stripes = AppStorage(wrappedValue: true, section?.displayKey(SettingsKey.trackRowStripes) ?? SettingsKey.trackRowStripes)
        _lines = AppStorage(wrappedValue: false, section?.displayKey(SettingsKey.trackRowLines) ?? SettingsKey.trackRowLines)
    }
}

struct ViewOptionsView: View {
    private var settings: TrackDisplaySettings

    init(section: BrowseSection? = nil) {
        settings = TrackDisplaySettings(section: section)
    }

    private let presenter = ViewOptionsPresenter.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            appearance
            columns
        }
        .padding(18)
        .frame(width: 432)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.tint)
                .frame(width: 32, height: 32)
                .background(.tint.opacity(0.13), in: .rect(cornerRadius: 9))
                .accessibilityHidden(true)
            Text("View Options")
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Reset", systemImage: "arrow.counterclockwise", action: reset)
                .controlSize(.small)
        }
    }

    private var appearance: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Appearance")
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 10) {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    GridRow {
                        Label("Row Height", systemImage: "arrow.up.and.down.text.horizontal")
                        Picker("Row Height", selection: settings.$density) {
                            ForEach(RowDensity.allCases) { Text($0.title).tag($0) }
                        }
                    }
                    GridRow {
                        Label("Text Size", systemImage: "textformat.size")
                        Picker("Text Size", selection: settings.$textSize) {
                            ForEach(RowTextSize.allCases) { Text($0.title).tag($0) }
                        }
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)

                Divider()
                Toggle(isOn: settings.$stripes) {
                    Label("Alternate row colors", systemImage: "rectangle.split.1x2")
                }
                Toggle(isOn: settings.$lines) {
                    Label("Show lines between rows", systemImage: "line.3.horizontal")
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .padding(12)
            .background(.fill.quaternary, in: .rect(cornerRadius: 12))
        }
    }

    private var columns: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Columns")
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: 10) {
                columnGroup(.music)
                    .frame(maxWidth: .infinity)
                VStack(spacing: 10) {
                    columnGroup(.activity)
                    columnGroup(.file)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func columnGroup(_ group: TrackColumnGroup) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(group.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            if group == .music, presenter.table?.tableColumn(withIdentifier: TrackTable.positionColumn) != nil {
                Toggle(isOn: .constant(true)) {
                    Label("Position", systemImage: "list.number")
                }
                .toggleStyle(.checkbox)
                .disabled(true)
            }
            ForEach(group.fields, id: \.self) { field in
                Toggle(isOn: isVisible(field)) {
                    Label(field.title, systemImage: TrackColumnGroup.symbol(for: field))
                        .labelStyle(.titleAndIcon)
                        .lineLimit(1)
                }
                .disabled(presenter.column(field) == nil)
                .toggleStyle(.checkbox)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quaternary, in: .rect(cornerRadius: 10))
    }

    private func isVisible(_ field: TrackSortField) -> Binding<Bool> {
        Binding(
            get: {
                _ = presenter.columnsRevision
                return presenter.column(field).map { !$0.isHidden } ?? false
            },
            set: { TrackColumnGroup.setVisible($0, field: field, in: presenter.table) }
        )
    }

    private func reset() {
        settings.density = .standard
        settings.textSize = .standard
        settings.stripes = true
        settings.lines = false
        for spec in TrackColumn.all {
            guard let column = presenter.column(spec.field) else { continue }
            column.isHidden = spec.isHiddenByDefault
            column.width = spec.width
        }
        presenter.table?.tableColumn(withIdentifier: TrackTable.positionColumn)?.width = TrackColumn.numberingWidth
        (presenter.table as? TrackTableView)?.fitColumns()
        presenter.columnsRevision += 1
    }
}
#endif
