#if os(macOS)
import yl33lyMusicCore
import SwiftUI
import Tokens

enum StatusBarTools {
    case none
    case tracks
    case albumList
    case albumGrid

    var hasOptions: Bool { self == .tracks || self == .albumList }
}

struct StatusBar: View {
    let text: String
    var tools = StatusBarTools.none
    var filter: Binding<String>?

    @AppStorage(SettingsKey.albumGridCoverSize) private var gridCover = CoverSizes.gridStandard
    @AppStorage(SettingsKey.albumListCoverSize) private var listCover = CoverSizes.listStandard
    @Environment(\.playerBarClearance) private var playerBarClearance

    var body: some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(height: playerBarClearance)
                .allowsHitTesting(false)
            bar
                .anchorPreference(key: StatusBarAnchorKey.self, value: .bounds) { $0 }
                .background {
                    GeometryReader { Color.clear.preference(key: StatusBarHeightKey.self, value: $0.size.height) }
                }
        }
        .preference(key: StatusBarPresenceKey.self, value: true)
    }

    private var bar: some View {
        @Bindable var presenter = ViewOptionsPresenter.shared

        return VStack(spacing: 0) {
            Divider()
            Text(text.isEmpty ? " " : text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityLabel(text)
                .frame(maxWidth: .infinity)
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
                        case .none, .tracks:
                            if let filter { FilterField(text: filter) }
                        }
                    }
                    .padding(.trailing, 14)
                }
        }
        .background(.bar)
    }
}

private struct FilterField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Image(systemName: "line.3.horizontal.decrease")
                .foregroundStyle(text.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                .accessibilityHidden(true)
            TextField("Filter", text: $text)
                .textFieldStyle(.plain)
                .onExitCommand { text = "" }
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Clear")
            }
        }
        .font(.callout)
        .padding(.horizontal, Spacing.s)
        .frame(width: Self.width, height: Self.height)
        .background(.quaternary, in: .capsule)
        .help("Filter this list")
    }

    private static let width: CGFloat = 150
    private static let height: CGFloat = 20
}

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

