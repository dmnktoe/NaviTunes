import AppKit
import LibraryStore
import SwiftUI

/// Zeilenhöhe der Titellisten.
enum RowDensity: String, CaseIterable, Identifiable {
    case compact
    case standard
    case roomy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: "Kompakt"
        case .standard: "Normal"
        case .roomy: "Luftig"
        }
    }

    /// Luft über und unter der Schrift, zusammen.
    var padding: CGFloat {
        switch self {
        case .compact: 4
        case .standard: 8
        case .roomy: 14
        }
    }
}

/// Schriftgröße der Titellisten.
enum RowTextSize: String, CaseIterable, Identifiable {
    case small
    case standard
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: "Klein"
        case .standard: "Normal"
        case .large: "Groß"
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

/// Kantenlängen der Cover, die sich in der Statusleiste einstellen lassen.
enum CoverSizes {
    static let grid = 90.0...220.0
    static let gridStandard = 150.0
    static let list = 48.0...200.0
    static let listStandard = 102.0
}

/// Aussehen der Titellisten, wie es die Tabelle braucht.
struct TrackListAppearance: Equatable {
    var rowHeight: CGFloat = 24
    var fontSize: CGFloat = 13
    var stripes = true
    var lines = false
    /// Kantenlänge der Cover in der Albumliste.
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

/// Verbindet das Fenster „Darstellungsoptionen“ mit der Titelliste, die gerade zu sehen ist.
@Observable
final class ViewOptionsPresenter {
    static let shared = ViewOptionsPresenter()

    var isShown = false
    /// Eine Ansicht mit Titelliste ist zu sehen; nur dann gibt es etwas einzustellen.
    var hasHost = false
    /// Zählt hoch, wenn eine Spalte ein- oder ausgeblendet wurde.
    var columnsRevision = 0
    /// Die sichtbare Titelliste; ihre Spalten merkt sich die Tabelle selbst.
    @ObservationIgnored weak var table: NSTableView?

    func toggle() {
        isShown = hasHost && !isShown
    }

    func column(_ field: TrackSortField) -> NSTableColumn? {
        table?.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier(field.rawValue))
    }
}

/// „Darstellungsoptionen“ wie in iTunes (⌘J): Zeilen und Spalten der Titellisten.
struct ViewOptionsView: View {
    @AppStorage(SettingsKey.trackRowDensity, store: AppProfile.defaults) private var density = RowDensity.standard
    @AppStorage(SettingsKey.trackTextSize, store: AppProfile.defaults) private var textSize = RowTextSize.standard
    @AppStorage(SettingsKey.trackRowStripes, store: AppProfile.defaults) private var stripes = true
    @AppStorage(SettingsKey.trackRowLines, store: AppProfile.defaults) private var lines = false

    private let presenter = ViewOptionsPresenter.shared
    private let columns = TrackColumn.all.map(\.field).filter { $0 != .title }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Darstellungsoptionen")
                .font(.headline)

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("Zeilenhöhe")
                    Picker("Zeilenhöhe", selection: $density) {
                        ForEach(RowDensity.allCases) { Text($0.title).tag($0) }
                    }
                }
                GridRow {
                    Text("Schrift")
                    Picker("Schrift", selection: $textSize) {
                        ForEach(RowTextSize.allCases) { Text($0.title).tag($0) }
                    }
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Zeilen abwechselnd hinterlegen", isOn: $stripes)
                Toggle("Trennlinien zwischen den Zeilen", isOn: $lines)
            }

            Divider()

            Text("Spalten")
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
                Text("Reihenfolge: Spaltenkopf ziehen")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Zurücksetzen") { reset() }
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
