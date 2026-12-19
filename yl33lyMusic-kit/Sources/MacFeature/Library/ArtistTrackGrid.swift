#if os(macOS)
import DesignSystem
import LibraryStore
import SwiftUI
import Tokens
import yl33lyMusicCore

struct ArtistTrackGrid: View {
    let title: Text
    let tracks: [TrackRow]
    let columns: [GridItem]
    let session: AppModel.Session
    let pages: LibraryPageStack

    @Environment(\.undoManager) private var undoManager
    @State private var selection: TrackRow.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            title
                .font(.title3.weight(.semibold))
            LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.xs) {
                ForEach(tracks) { track in
                    row(track)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: tracks.map(\.id)) { _, ids in
            if let selection, !ids.contains(selection) { self.selection = nil }
        }
    }

    private func row(_ track: TrackRow) -> some View {
        let selected = selection == track.id
        return TrackLabel(
            track: track, covers: session.covers, isCurrent: session.playback.track?.id == track.id,
            openArtist: { pages.open(.artist($0.key)) }
        )
        .albumNavigation { pages.open(.album($0)) }
        .padding(.horizontal, Spacing.xs)
        .padding(.vertical, Spacing.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Radius.tile)
                .fill(selected ? Color.accentColor.opacity(0.20) : .clear)
        }
        .contentShape(.rect)
        .onTapGesture(count: 2) {
            selection = track.id
            play(track)
        }
        .onTapGesture { selection = track.id }
        .focusable()
        .onKeyPress(.return) {
            selection = track.id
            play(track)
            return .handled
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction(named: Text("Play")) { play(track) }
        .overlay {
            FramedContextMenu(radius: Radius.tile) {
                selection = track.id
                return NSHostingMenu(rootView:
                    PageTrackMenu(rows: [track], session: session, pages: pages, providedUndoManager: undoManager) {
                        play(track)
                    }
                )
            }
        }
    }

    private func play(_ track: TrackRow) {
        let ids = tracks.map(\.id)
        guard let index = ids.firstIndex(of: track.id) else { return }
        session.playback.play(trackIDs: ids, startAt: index)
    }
}
#endif
