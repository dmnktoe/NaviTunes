#if os(macOS)
import SwiftUI
import Tokens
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
        let showsModes = layout.playerMetrics.showsExpandedViewModes
        let width = showsModes ? PlayerToolbarMetrics.expandedViewWidth : PlayerToolbarMetrics.compactViewWidth
        return Color.clear
            .frame(width: width, height: NowPlayingDisplay.height)
            .overlay {
                HStack(spacing: 0) {
                    ForEach(MusicViewMode.allCases) { item in
                        Button {
                            mode.wrappedValue = item
                        } label: {
                            Label(title(item), systemImage: item.systemImage)
                                .labelStyle(.iconOnly)
                        }
                        .buttonStyle(ViewModeButtonStyle(selected: mode.wrappedValue == item))
                        .help(title(item))
                        .disabled(!available.contains(item))
                        .accessibilityAddTraits(mode.wrappedValue == item ? .isSelected : [])
                    }
                }
                .opacity(showsModes ? 1 : 0)
                .allowsHitTesting(showsModes)
                .accessibilityHidden(!showsModes)
            }
            .overlay(alignment: .leading) {
                compactModeMenu(mode, available: available, title: title)
                    .opacity(showsModes ? 0 : 1)
                    .allowsHitTesting(!showsModes)
                    .accessibilityHidden(showsModes)
            }
            .clipped()
            .animation(nil, value: width)
    }

    @ViewBuilder
    private func compactModeMenu(
        _ mode: Binding<MusicViewMode>, available: Set<MusicViewMode>, title: @escaping (MusicViewMode) -> String
    ) -> some View {
        let symbol = Image(systemName: mode.wrappedValue.systemImage)
            .font(.system(size: 16, weight: .semibold))
            .frame(width: PlayerToolbarMetrics.compactViewWidth, height: NowPlayingDisplay.height)
        if available.isEmpty {
            symbol
                .foregroundStyle(.secondary)
                .opacity(0.55)
                .accessibilityLabel(Text(title(mode.wrappedValue)))
        } else {
            Menu {
                Picker("View", selection: mode) {
                    ForEach(MusicViewMode.allCases.filter { available.contains($0) }) { item in
                        Label(title(item), systemImage: item.systemImage).tag(item)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                symbol
            }
            .menuIndicator(.hidden)
            .menuStyle(.borderlessButton)
            .tint(.primary)
            .modifier(ToolbarHover())
            .accessibilityLabel(Text("View"))
            .help("View")
        }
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


private struct ViewModeButtonStyle: ButtonStyle {
    let selected: Bool

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .frame(maxWidth: .infinity)
            .frame(height: NowPlayingDisplay.height - 2 * Spacing.xs)
            .background {
                Capsule().fill(.primary.opacity(configuration.isPressed ? 0.16 : selected ? 0.09 : 0))
            }
            .modifier(ToolbarHover())
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(.rect)
    }
}

#endif
