#if os(macOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

/// The Get Info window (⌘I). Shows the songs `LibraryTools` was handed last.
struct TrackInfoWindow: View {
    @Environment(AppModel.self) private var app
    private let tools = LibraryTools.shared

    var body: some View {
        content
            .frame(minWidth: 440, idealWidth: 500, minHeight: 420, idealHeight: 600)
    }

    @ViewBuilder
    private var content: some View {
        if let session = app.session {
            let rows = session.content.rows(for: tools.infoIDs)
            if rows.isEmpty {
                ContentUnavailableView("No Songs Selected", systemImage: "info.circle")
            } else {
                TrackInfoView(rows: rows, content: session.content, covers: session.covers)
            }
        } else {
            ContentUnavailableView("No Library", systemImage: "music.note.list")
        }
    }
}

/// Everything the library knows about one or more songs. With several songs, values they share are shown,
/// “Mixed” where they differ, plus count and totals. Only rating and favorite can be changed.
struct TrackInfoView: View {
    let rows: [TrackRow]
    let content: LibraryContent
    let covers: CoverArtCache

    @Environment(\.undoManager) private var undoManager

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(Spacing.l)
            Divider()
            ScrollView {
                fieldList
                    .padding(Spacing.l)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            Text("Navidrome can’t change tags through its interface, so everything except rating and favorite is read-only.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(Spacing.m)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: Spacing.l) {
            CoverView(id: coverID, size: .thumbnail, covers: covers)
                .frame(width: 72, height: 72)
                .clipShape(.rect(cornerRadius: Radius.thumbnail))
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(verbatim: headline)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                Text(verbatim: subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                editing
                    .padding(.top, Spacing.xs)
            }
        }
    }

    private var editing: some View {
        HStack(spacing: Spacing.l) {
            RatingView(rating: commonRating ?? 0) { value in
                content.setRating(value, for: ids, undoManager: undoManager)
            }
            if commonRating == nil {
                Text(verbatim: mixed)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Toggle("Favorite", isOn: Binding(
                get: { allStarred },
                set: { content.setStarred($0, for: ids, undoManager: undoManager) }
            ))
        }
    }

    private var ids: [String] { rows.map(\.id) }
    private var allStarred: Bool { rows.allSatisfy(\.isStarred) }

    private var commonRating: Int? {
        let ratings = Set(rows.map(\.rating))
        return ratings.count == 1 ? ratings.first : nil
    }

    private var coverID: String? {
        let covers = Set(rows.compactMap(\.coverArt))
        return covers.count == 1 ? covers.first : nil
    }

    private var headline: String {
        rows.count == 1 ? rows[0].title : String(localized: "\(rows.count) songs")
    }

    private var subheadline: String {
        let artist = shared { $0.artist }
        let album = shared { $0.album }
        return [artist, album].filter { !$0.isEmpty }.joined(separator: " – ")
    }

    // MARK: - Fields

    private var fieldList: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            ForEach(sections) { section in
                InfoSection(section: section)
            }
        }
    }

    private var sections: [InfoSectionModel] {
        var result: [InfoSectionModel] = []
        if rows.count > 1 { result.append(InfoSectionModel(title: String(localized: "Selection"), fields: totals)) }
        result.append(InfoSectionModel(title: String(localized: "Details"), fields: details))
        result.append(InfoSectionModel(title: String(localized: "File"), fields: file))
        result.append(InfoSectionModel(title: String(localized: "Activity"), fields: activity))
        result.append(InfoSectionModel(title: String(localized: "ReplayGain"), fields: replayGain))
        result.append(InfoSectionModel(title: String(localized: "Identifiers"), fields: identifiers))
        // Fields that no song has are left out; a section without fields disappears.
        return result
            .map { section in InfoSectionModel(title: section.title, fields: section.fields.filter { !$0.value.isEmpty }) }
            .filter { !$0.fields.isEmpty }
    }

    private var totals: [InfoField] {
        let duration = rows.reduce(0) { $0 + $1.duration }
        let size = rows.reduce(0) { $0 + $1.size }
        return [
            InfoField(label: String(localized: "Songs"), value: rows.count.formatted()),
            InfoField(label: String(localized: "Total Time"), value: Formats.totalDuration(seconds: duration)),
            InfoField(label: String(localized: "Total Size"), value: Formats.size(bytes: size)),
        ]
    }

    private var details: [InfoField] {
        [
            column(.title), column(.artist), column(.album), column(.albumArtist),
            InfoField(label: String(localized: "Genres"), value: shared { $0.genreList.joined(separator: ", ") }),
            column(.year),
            InfoField(label: String(localized: "Disc Number"), value: shared { $0.discNumber > 0 ? String($0.discNumber) : "" }),
            column(.trackNumber), column(.duration),
        ]
    }

    private var file: [InfoField] {
        [
            column(.format), column(.bitRate),
            InfoField(label: TrackSortField.size.title, value: shared { $0.size > 0 ? Formats.size(bytes: $0.size) : "" }),
            InfoField(label: String(localized: "Path on Server"), value: shared { $0.path ?? "" }),
        ]
    }

    private var activity: [InfoField] {
        [
            InfoField(label: TrackSortField.playCount.title, value: shared { $0.playCount.formatted() }),
            column(.dateAdded), column(.lastPlayed),
        ]
    }

    private var replayGain: [InfoField] {
        [
            InfoField(label: String(localized: "Track Gain"), value: shared { Self.gain($0.trackGain) }),
            InfoField(label: String(localized: "Album Gain"), value: shared { Self.gain($0.albumGain) }),
            InfoField(label: String(localized: "Track Peak"), value: shared { Self.peak($0.trackPeak) }),
            InfoField(label: String(localized: "Album Peak"), value: shared { Self.peak($0.albumPeak) }),
        ]
    }

    private var identifiers: [InfoField] {
        [
            InfoField(label: String(localized: "Song ID"), value: shared { $0.id }),
            InfoField(label: String(localized: "Album ID"), value: shared { $0.albumID ?? "" }),
            InfoField(label: String(localized: "Album Artist ID"), value: shared { $0.albumArtistID ?? "" }),
            InfoField(label: String(localized: "Cover ID"), value: shared { $0.coverArt ?? "" }),
        ]
    }

    // MARK: - Values

    private var mixed: String { String(localized: "Mixed") }

    /// A field as the song list shows it.
    private func column(_ field: TrackSortField) -> InfoField {
        InfoField(label: field.title, value: shared { TrackColumn.text(field, $0) })
    }

    /// The value all songs share, or “Mixed”.
    private func shared(_ text: (TrackRow) -> String) -> String {
        guard let first = rows.first else { return "" }
        let value = text(first)
        for row in rows.dropFirst() where text(row) != value {
            return mixed
        }
        return value
    }

    private static func gain(_ value: Double?) -> String {
        guard let value else { return "" }
        return Formats.decibel(Float(value))
    }

    private static func peak(_ value: Double?) -> String {
        guard let value else { return "" }
        return value.formatted(.number.precision(.fractionLength(4)))
    }
}

private struct InfoField: Identifiable {
    let label: String
    let value: String
    var id: String { label }
}

private struct InfoSectionModel: Identifiable {
    let title: String
    let fields: [InfoField]
    var id: String { title }
}

private struct InfoSection: View {
    let section: InfoSectionModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(verbatim: section.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Spacing.m, verticalSpacing: Spacing.xs) {
                ForEach(section.fields) { field in
                    GridRow {
                        Text(verbatim: field.label)
                            .foregroundStyle(.secondary)
                            .gridColumnAlignment(.trailing)
                        Text(verbatim: field.value)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}
#endif
