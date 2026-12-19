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
    var showFeaturedOnlyArtists: Binding<Bool>?
    var albumGridSize: Binding<Double>?
    var trackDisplaySection: BrowseSection?

    @AppStorage(SettingsKey.albumGridCoverSize) private var gridCover = CoverSizes.gridStandard
    @AppStorage(SettingsKey.albumListCoverSize) private var listCover = CoverSizes.listStandard
    @AppStorage(SettingsKey.showColumnBrowser, store: AppProfile.defaults) private var showBrowser = false
    @AppStorage(SettingsKey.showPlaylistHeader, store: AppProfile.defaults) private var showHeader = true
    @Environment(\.offersColumnBrowser) private var offersColumnBrowser
    @Environment(\.offersPlaylistHeader) private var offersPlaylistHeader
    @FocusState private var isFilterFocused: Bool

    private static let inset = Spacing.s
    private static let height = FilterField.height + 2 * Spacing.xs

    static func artistCount(_ count: Int, isLoaded: Bool) -> String {
        guard isLoaded else { return String(localized: "Loading Library…") }
        return count == 1 ? String(localized: "1 artist") : String(localized: "\(count.formatted()) artists")
    }

    private var textInset: CGFloat {
        if showFeaturedOnlyArtists != nil { return tools == .albumGrid ? 184 : 36 }
        if let filter {
            let width = FilterField.width(isActive: isFilterFocused || !filter.wrappedValue.isEmpty)
            return width + 2 * Self.inset
        }
        return tools == .none && !offersPlaylistHeader ? 16 : 168
    }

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
                .padding(.horizontal, textInset)
                .frame(height: Self.height)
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
                                ViewOptionsView(section: trackDisplaySection)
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
                    HStack(spacing: Spacing.xs) {
                        if let showFeaturedOnlyArtists {
                            artistFilterButton(showFeaturedOnlyArtists)
                        }
                        switch tools {
                        case .albumGrid: CoverSizeSlider(value: albumGridSize ?? $gridCover, range: CoverSizes.grid)
                        case .albumList: CoverSizeSlider(value: $listCover, range: CoverSizes.list)
                        case .none, .tracks:
                            if let filter { FilterField(text: filter, isFocused: $isFilterFocused) }
                        }
                    }
                    .padding(.trailing, Self.inset)
                }
        }
        .background(.bar)
    }

    private func artistFilterButton(_ showGuests: Binding<Bool>) -> some View {
        let active = !showGuests.wrappedValue
        let title = active ? String(localized: "Show Guest Artists") : String(localized: "Hide Guest Artists")
        return Button {
            showGuests.wrappedValue.toggle()
        } label: {
            Image(systemName: active ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                .font(.system(size: 14, weight: .medium))
                .frame(width: 26, height: 22)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(active ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var headerButton: some View {
        let title = showHeader ? String(localized: "Hide Playlist Header") : String(localized: "Show Playlist Header")
        return Button {
            showHeader.toggle()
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

    var isFocused: FocusState<Bool>.Binding

    static let height: CGFloat = 22
    private static let width: CGFloat = 170
    private static let activeWidth: CGFloat = 220
    private static let restingStroke = 0.08
    private static let focusStroke = 0.55
    private static let focusLineWidth: CGFloat = 1.5

    static func width(isActive: Bool) -> CGFloat { isActive ? activeWidth : width }

    var body: some View {
        let isActive = isFocused.wrappedValue || !text.isEmpty
        HStack(spacing: Spacing.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .accessibilityHidden(true)
            TextField("Search in List", text: $text)
                .textFieldStyle(.plain)
                .focused(isFocused)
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
        .frame(width: Self.width(isActive: isActive), height: Self.height)
        .background(.fill.tertiary, in: .capsule)
        .overlay {
            Capsule()
                .strokeBorder(
                    isFocused.wrappedValue ? Color.accentColor.opacity(Self.focusStroke) : Color.primary.opacity(Self.restingStroke),
                    lineWidth: isFocused.wrappedValue ? Self.focusLineWidth : Stroke.hairline
                )
        }
        .contentShape(.capsule)
        .onTapGesture { isFocused.wrappedValue = true }
        .animation(Motion.quick, value: isActive)
        .animation(Motion.quick, value: isFocused.wrappedValue)
        .help("Search this list")
    }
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

