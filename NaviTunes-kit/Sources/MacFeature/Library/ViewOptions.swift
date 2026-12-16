#if os(macOS)
import AppKit
import LibraryStore
import NaviTunesCore
import SwiftUI

/// Row height of the song lists.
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

    /// Space above and below the text, combined.
    var padding: CGFloat {
        switch self {
        case .compact: 4
        case .standard: 8
        case .roomy: 14
        }
    }
}

/// Text size of the song lists.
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

/// Cover side lengths that can be set in the status bar.
enum CoverSizes {
    static let grid = 90.0...220.0
    static let gridStandard = 150.0
    static let list = 48.0...200.0
    static let listStandard = 102.0
}

/// Appearance of the song lists, as the table needs it.
struct TrackListAppearance: Equatable {
    var rowHeight: CGFloat = 24
    var fontSize: CGFloat = 13
    var stripes = true
    var lines = false
    /// Cover side length in the album list.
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

/// Connects the View Options window to the song list currently on screen.
@Observable
final class ViewOptionsPresenter {
    static let shared = ViewOptionsPresenter()

    var isShown = false
    /// A view with a song list is on screen; only then is there anything to set.
    var hasHost = false
    /// Increments when a column was shown or hidden.
    var columnsRevision = 0
    /// The visible song list; the table remembers its columns itself.
    @ObservationIgnored weak var table: NSTableView?

    func toggle() {
        isShown = hasHost && !isShown
    }

    func column(_ field: TrackSortField) -> NSTableColumn? {
        table?.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(field.rawValue))
    }
}

/// View Options as in iTunes (⌘J): rows and columns of the song lists.
struct ViewOptionsView: View {
    @AppStorage(SettingsKey.trackRowDensity, store: AppProfile.defaults) private var density = RowDensity.standard
    @AppStorage(SettingsKey.trackTextSize, store: AppProfile.defaults) private var textSize = RowTextSize.standard
    @AppStorage(SettingsKey.trackRowStripes, store: AppProfile.defaults) private var stripes = true
    @AppStorage(SettingsKey.trackRowLines, store: AppProfile.defaults) private var lines = false

    private let presenter = ViewOptionsPresenter.shared
    private let columns = TrackColumn.all.map(\.field).filter { $0 != .title }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("View Options")
                .font(.headline)

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("Row Height")
                    Picker("Row Height", selection: $density) {
                        ForEach(RowDensity.allCases) { Text($0.title).tag($0) }
                    }
                }
                GridRow {
                    Text("Text Size")
                    Picker("Text Size", selection: $textSize) {
                        ForEach(RowTextSize.allCases) { Text($0.title).tag($0) }
                    }
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Alternate row colors", isOn: $stripes)
                Toggle("Show lines between rows", isOn: $lines)
            }

            Divider()

            Text("Columns")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            LazyVGrid(
                columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                alignment: .leading, spacing: 6
            ) {
                ForEach(columns, id: \.self) { field in
                    Toggle(field.title, isOn: isVisible(field))
                }
            }

            Divider()

            HStack {
                Text("To reorder, drag a column header.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reset") { reset() }
            }
        }
        .toggleStyle(.checkbox)
        .padding(16)
        .frame(width: 360)
    }

    private func isVisible(_ field: TrackSortField) -> Binding<Bool> {
        Binding(
            get: {
                _ = presenter.columnsRevision
                return presenter.column(field).map { !$0.isHidden } ?? false
            },
            set: { visible in
                guard let column = presenter.column(field) else { return }
                column.isHidden = !visible
                (presenter.table as? TrackTableView)?.fitColumns()
                presenter.columnsRevision += 1
            }
        )
    }

    private func reset() {
        density = .standard
        textSize = .standard
        stripes = true
        lines = false
        for spec in TrackColumn.all {
            guard let column = presenter.column(spec.field) else { continue }
            column.isHidden = spec.isHiddenByDefault
            column.width = spec.width
        }
        (presenter.table as? TrackTableView)?.fitColumns()
        presenter.columnsRevision += 1
    }
}
#endif
