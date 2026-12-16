#if os(macOS)
import NaviTunesCore
import SwiftUI

/// What the status bar offers next to the text.
enum StatusBarTools {
    case none
    /// Song lists: view options.
    case tracks
    /// Album list: view options and the artwork size slider.
    case albumList
    /// Album grid: the artwork size slider.
    case albumGrid

    var hasOptions: Bool { self == .tracks || self == .albumList }
}

/// The line at the bottom of the window: number of songs, duration and size; tools for the view on the left and right.
struct StatusBar: View {
    let text: String
    var tools = StatusBarTools.none

    @AppStorage(SettingsKey.albumGridCoverSize, store: AppProfile.defaults) private var gridCover = CoverSizes.gridStandard
    @AppStorage(SettingsKey.albumListCoverSize, store: AppProfile.defaults) private var listCover = CoverSizes.listStandard

    var body: some View {
        @Bindable var presenter = ViewOptionsPresenter.shared

        VStack(spacing: 0) {
            Divider()
            Text(text.isEmpty ? " " : text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityLabel(text)
                .frame(maxWidth: .infinity)
                // The text stays centered and makes room for the tools.
                .padding(.horizontal, tools == .none ? 16 : 168)
                .padding(.vertical, 5)
                .overlay(alignment: .leading) {
                    if tools.hasOptions {
                        Button {
                            presenter.isShown.toggle()
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 12, weight: .medium))
                                .frame(width: 26, height: 20)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.borderless)
                        .help("View Options (⌘J)")
                        .accessibilityLabel("View Options")
                        .popover(isPresented: $presenter.isShown, arrowEdge: .top) {
                            ViewOptionsView()
                        }
                        .padding(.leading, 10)
                        .onAppear { presenter.hasHost = true }
                        .onDisappear {
                            presenter.hasHost = false
                            presenter.isShown = false
                        }
                    }
                }
                .overlay(alignment: .trailing) {
                    Group {
                        switch tools {
                        case .albumGrid: CoverSizeSlider(value: $gridCover, range: CoverSizes.grid)
                        case .albumList: CoverSizeSlider(value: $listCover, range: CoverSizes.list)
                        case .none, .tracks: EmptyView()
                        }
                    }
                    .padding(.trailing, 14)
                }
        }
        .background(.bar)
    }
}

/// Slider for the artwork size, as in the bottom right corner of iTunes.
private struct CoverSizeSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>

    private var step: Double { (range.upperBound - range.lowerBound) / 6 }

    var body: some View {
        HStack(spacing: 5) {
            Button {
                value = max(range.lowerBound, value - step)
            } label: {
                Image(systemName: "square.grid.3x3.fill")
                    .font(.system(size: 9))
                    .frame(width: 16, height: 18)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Smaller Artwork")
            Slider(value: $value, in: range)
                .controlSize(.mini)
                .frame(width: 96)
                .accessibilityLabel("Artwork size")
            Button {
                value = min(range.upperBound, value + step)
            } label: {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 11))
                    .frame(width: 16, height: 18)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Larger Artwork")
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help("Artwork size")
    }
}
#endif
