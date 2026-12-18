#if os(iOS)
import DesignSystem
import LibraryStore
import SwiftUI
import Tokens
import yl33lyMusicCore

struct SongInfoScreen: View {
    let session: AppModel.Session
    let trackID: String

    @Environment(\.dismiss) private var dismiss

    private var track: TrackRow? { session.content.row(for: trackID) }

    var body: some View {
        Group {
            if let track {
                List {
                    Section {
                        header(track)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: Spacing.s, leading: Spacing.l, bottom: Spacing.s, trailing: Spacing.l))
                    }
                    section("Details", details(track))
                    section("File", file(track))
                    section("Activity", activity(track))
                    section("ReplayGain", replayGain(track))
                    section("Identifiers", identifiers(track))
                }
                .listStyle(.insetGrouped)
            } else {
                ContentUnavailableView("Song Not Found", systemImage: "music.note")
            }
        }
        .navigationTitle("Song Info")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", role: .close) { dismiss() }
            }
        }
    }

    private func header(_ track: TrackRow) -> some View {
        HStack(spacing: Spacing.l) {
            CoverView(id: track.coverArt, size: .grid, covers: session.covers)
                .frame(width: Self.coverSide, height: Self.coverSide)
                .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
                .elevation(.tile)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(verbatim: track.title)
                    .font(.headline)
                    .lineLimit(2)
                Text(verbatim: track.creditedArtistNames)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(verbatim: track.album)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ fields: [SongInfoField]) -> some View {
        let shown = fields.filter { !$0.value.isEmpty }
        if !shown.isEmpty {
            Section(title) {
                ForEach(shown) { field in
                    SongInfoRow(field: field)
                }
            }
        }
    }

    private func details(_ track: TrackRow) -> [SongInfoField] {
        [
            SongInfoField(String(localized: "Album Artist"), track.albumArtist),
            SongInfoField(String(localized: "Genres"), track.genreList.joined(separator: ", ")),
            SongInfoField(String(localized: "Year"), track.year > 0 ? String(track.year) : ""),
            SongInfoField(String(localized: "Disc Number"), track.discNumber > 0 ? String(track.discNumber) : ""),
            SongInfoField(String(localized: "Track Number"), track.trackNumber > 0 ? String(track.trackNumber) : ""),
            SongInfoField(String(localized: "Duration"), track.duration > 0 ? Formats.trackTime(seconds: track.duration) : ""),
        ]
    }

    private func file(_ track: TrackRow) -> [SongInfoField] {
        [
            SongInfoField(String(localized: "Format"), track.suffix.uppercased()),
            SongInfoField(String(localized: "Bit Rate"), track.bitRate > 0 ? String(localized: "\(track.bitRate) kbps") : ""),
            SongInfoField(String(localized: "Size"), track.size > 0 ? Formats.size(bytes: track.size) : ""),
            SongInfoField(String(localized: "Path on Server"), track.path ?? ""),
        ]
    }

    private func activity(_ track: TrackRow) -> [SongInfoField] {
        [
            SongInfoField(String(localized: "Plays"), track.playCount.formatted()),
            SongInfoField(String(localized: "Date Added"), Self.date(track.dateAdded)),
            SongInfoField(String(localized: "Last Played"), Self.date(track.lastPlayed)),
        ]
    }

    private func replayGain(_ track: TrackRow) -> [SongInfoField] {
        [
            SongInfoField(String(localized: "Track Gain"), track.trackGain.map { Formats.decibel(Float($0)) } ?? ""),
            SongInfoField(String(localized: "Album Gain"), track.albumGain.map { Formats.decibel(Float($0)) } ?? ""),
        ]
    }

    private func identifiers(_ track: TrackRow) -> [SongInfoField] {
        [
            SongInfoField(String(localized: "ISRC"), track.isrc),
            SongInfoField(String(localized: "Song ID"), track.id),
        ]
    }

    private static func date(_ date: Date?) -> String {
        date?.formatted(date: .abbreviated, time: .omitted) ?? ""
    }

    private static let coverSide: CGFloat = 72
}

@Observable
final class SongInfoPresenter {
    struct Request: Identifiable, Hashable {
        let id: String
    }

    var request: Request?

    func show(_ trackID: String) {
        request = Request(id: trackID)
    }
}

extension View {
    func songInfoSheet(session: AppModel.Session, presenter: SongInfoPresenter) -> some View {
        modifier(SongInfoSheet(session: session, presenter: presenter))
    }
}

private struct SongInfoSheet: ViewModifier {
    let session: AppModel.Session
    @Bindable var presenter: SongInfoPresenter

    func body(content: Content) -> some View {
        content
            .sheet(item: $presenter.request) { request in
                NavigationStack {
                    SongInfoScreen(session: session, trackID: request.id)
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
    }
}

private struct SongInfoField: Identifiable {
    let label: String
    let value: String

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }

    var id: String { label }
}

private struct SongInfoRow: View {
    let field: SongInfoField

    var body: some View {
        LabeledContent {
            Text(verbatim: field.value)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        } label: {
            Text(verbatim: field.label)
        }
        .contextMenu {
            Button("Copy", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = field.value
            }
        }
    }
}
#endif
