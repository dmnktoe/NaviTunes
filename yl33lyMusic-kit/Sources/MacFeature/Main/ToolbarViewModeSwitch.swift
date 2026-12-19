#if os(macOS)
import SwiftUI
import yl33lyMusicCore

struct ToolbarViewModeSwitch: View {
    let selection: SidebarItem
    let layout: MainWindowLayout

    @AppStorage(SettingsKey.playlistCompactList, store: AppProfile.defaults) private var playlistCompactList = false
    @AppStorage(SettingsKey.musicViewMode) private var music = MusicViewMode.list
    @AppStorage(.artists) private var artists: BrowseViewMode
    @AppStorage(.genres) private var genres: BrowseViewMode
    @AppStorage(.albums) private var albums: BrowseViewMode
    @AppStorage(.compilations) private var compilations: BrowseViewMode

    var body: some View {
        switch selection {
        case .music:
            modeMenu($music, available: [.list, .albumList]) { $0.title }
        case .albums:
            browse($albums, section: .albums, list: .albumList, available: [.albumList, .grid, .coverFlow])
        case .compilations:
            browse($compilations, section: .compilations, list: .albumList, available: [.albumList, .grid, .coverFlow])
        case .artists:
            browse($artists, section: .artists, list: .list, available: [.list, .grid])
        case .genres:
            browse($genres, section: .genres, list: .list, available: [.list, .grid])
        case .home, .playlists, .radio:
            modeMenu(.constant(.grid), available: []) { $0.title }
        case .smart(.mostPlayed), .server:
            modeMenu(.constant(.list), available: []) { $0.title }
        case .playlist, .smartPlaylist, .smart:
            playlistMenu
        }
    }

    private var playlistMenu: some View {
        let mode = Binding<MusicViewMode>(
            get: { playlistCompactList ? .albumList : .list },
            set: { playlistCompactList = $0 == .albumList }
        )
        return modeMenu(mode, available: [.list, .albumList]) {
            $0 == .albumList ? String(localized: "Compact List") : $0.title
        }
    }

    private func modeMenu(
        _ mode: Binding<MusicViewMode>, available: Set<MusicViewMode>, title: @escaping (MusicViewMode) -> String
    ) -> some View {
        let metrics = layout.playerMetrics
        let blend = metrics.viewModeBlend
        return Color.clear
            .frame(width: metrics.viewModeWidth, height: NowPlayingDisplay.height)
            .overlay(alignment: .trailing) {
                Picker("View", selection: mode) {
                    ForEach(MusicViewMode.allCases) { item in
                        Label(title(item), systemImage: item.systemImage)
                            .help(title(item))
                            .tag(item)
                            .selectionDisabled(!available.contains(item))
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .frame(width: PlayerToolbarMetrics.expandedViewWidth)
                .opacity(blend)
                .allowsHitTesting(blend >= 0.5)
                .accessibilityHidden(blend < 0.5)
            }
            .clipped()
            .overlay(alignment: .trailing) {
                Menu {
                    Picker("View", selection: mode) {
                        ForEach(MusicViewMode.allCases.filter { available.contains($0) }) { item in
                            Label(title(item), systemImage: item.systemImage).tag(item)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("View", systemImage: mode.wrappedValue.systemImage).labelStyle(.iconOnly)
                }
                .menuIndicator(.hidden)
                .menuStyle(.borderlessButton)
                .tint(.primary)
                .frame(width: PlayerToolbarMetrics.compactViewWidth)
                .help("View")
                .opacity(1 - blend)
                .allowsHitTesting(blend < 0.5)
                .accessibilityHidden(blend >= 0.5)
            }
            .modifier(ToolbarHover())
            .disabled(available.isEmpty)
            .accessibilityValue(title(mode.wrappedValue))
            .animation(nil, value: metrics.viewModeWidth)
    }

    private func browse(
        _ mode: Binding<BrowseViewMode>, section: BrowseSection, list: MusicViewMode, available: Set<MusicViewMode>
    ) -> some View {
        let slot = Binding<MusicViewMode>(
            get: {
                switch mode.wrappedValue {
                case .grid: .grid
                case .coverFlow: available.contains(.coverFlow) ? .coverFlow : .grid
                case .list: list
                }
            },
            set: { slot in
                switch slot {
                case .grid: mode.wrappedValue = .grid
                case .coverFlow: mode.wrappedValue = .coverFlow
                case .list, .albumList: mode.wrappedValue = .list
                }
            }
        )
        return modeMenu(slot, available: available) { slot in
            switch slot {
            case .grid: return section.title(.grid)
            case .coverFlow: return section.title(.coverFlow)
            case .list, .albumList: return section.title(.list)
            }
        }
    }
}

#endif
