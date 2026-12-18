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
    @AppStorage(SettingsKey.showColumnBrowser, store: AppProfile.defaults) private var showBrowser = false
    @AppStorage(SettingsKey.showPlaylistHeader, store: AppProfile.defaults) private var showHeader = true
    @Environment(\.offersColumnBrowser) private var offersColumnBrowser
    @Environment(\.offersPlaylistHeader) private var offersPlaylistHeader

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
                .padding(.horizontal, tools == .none && !offersPlaylistHeader ? 16 : 168)
                .padding(.vertical, 5)
                .overlay(alignment: .leading) {
                    HStack(spacing: Spacing.xxs) {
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
                            .onAppear { presenter.hasHost = true }
                            .onDisappear {
                                presenter.hasHost = false
                                presenter.isShown = false
                            }
                        }
                        if offersPlaylistHeader {
                            headerButton
                        }
                        if offersColumnBrowser {
                            browserButton
                        }
                    }
                    .padding(.leading, 10)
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

    private var headerButton: some View {
        let title = showHeader ? String(localized: "Hide Playlist Header") : String(localized: "Show Playlist Header")
        return Button {
            withAnimation(Motion.standard) { showHeader.toggle() }
        } label: {
            Image(systemName: "rectangle.topthird.inset.filled")
                .font(.system(size: 12, weight: .medium))
                .frame(width: 26, height: 20)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(showHeader ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(showHeader ? .isSelected : [])
    }

    private var browserButton: some View {
        let title = showBrowser ? String(localized: "Hide Column Browser") : String(localized: "Show Column Browser")
        return Button {
            withAnimation(Motion.standard) { showBrowser.toggle() }
        } label: {
            Image(systemName: "rectangle.split.3x1")
                .font(.system(size: 12, weight: .medium))
                .frame(width: 26, height: 20)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(showBrowser ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(showBrowser ? .isSelected : [])
    }
}

extension EnvironmentValues {
    @Entry var offersColumnBrowser = false
    @Entry var offersPlaylistHeader = false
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
            SlimSlider(value: $value, range: range)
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
private struct SlimSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>

    @State private var isHovered = false

    private static let height: CGFloat = 14
    private static let track: CGFloat = 3
    private static let knob: CGFloat = 8
    private static let hoveredKnob: CGFloat = 10

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let span = range.upperBound - range.lowerBound
            let fraction = span > 0 ? min(max((value - range.lowerBound) / span, 0), 1) : 0
            let knob = isHovered ? Self.hoveredKnob : Self.knob
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.quaternary)
                    .frame(height: Self.track)
                Capsule()
                    .fill(.secondary)
                    .frame(width: max(Self.track, width * fraction), height: Self.track)
                Circle()
                    .fill(.white)
                    .overlay { Circle().strokeBorder(.black.opacity(0.15), lineWidth: Stroke.hairline) }
                    .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
                    .frame(width: knob, height: knob)
                    .offset(x: (width - knob) * fraction)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    let picked = min(max(drag.location.x / max(width, 1), 0), 1)
                    value = range.lowerBound + picked * span
                }
            )
            .animation(Motion.standard, value: isHovered)
        }
        .frame(height: Self.height)
        .onHover { isHovered = $0 }
        .accessibilityRepresentation {
            Slider(value: $value, in: range)
        }
    }
}
#endif

