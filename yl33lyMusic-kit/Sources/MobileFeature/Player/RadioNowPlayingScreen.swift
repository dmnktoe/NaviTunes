#if os(iOS)
import DesignSystem
import NavidromeKit
import yl33lyMusicCore
import SwiftUI
import Tokens

struct RadioNowPlayingScreen: View {
    let session: AppModel.Session

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.openURL) private var openURL

    private var radio: RadioPlayer { session.radio }

    private static let controlsWidth = CoverMetric.heroMaximum + 2 * Spacing.xxl

    var body: some View {
        Group {
            if sizeClass == .regular || verticalSizeClass == .compact {
                wideLayout
            } else {
                narrowLayout
            }
        }
        .presentationDragIndicator(.visible)
        .onChange(of: radio.isActive) { _, isActive in
            if !isActive { dismiss() }
        }
    }

    private var narrowLayout: some View {
        VStack(spacing: Spacing.xl) {
            artwork
                .frame(maxWidth: CoverMetric.heroMaximum, maxHeight: .infinity)
            controls
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.top, Spacing.xxl)
        .padding(.bottom, Spacing.l)
    }

    private var wideLayout: some View {
        HStack(spacing: Spacing.xxl) {
            artwork
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: Spacing.xl) {
                Spacer(minLength: 0)
                controls
                Spacer(minLength: 0)
            }
            .frame(maxWidth: Self.controlsWidth)
        }
        .padding(Spacing.xxl)
    }

    private var artwork: some View {
        StationArtwork(station: radio.station)
            .clipShape(.rect(cornerRadius: Radius.artwork))
            .elevation(.artwork)
            .scaleEffect(radio.isPlaying ? 1 : Self.pausedScale)
            .animation(Motion.standard, value: radio.isPlaying)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var controls: some View {
        titleRow
        liveTimeline
        transport
        VolumeSlider()
        bottomRow
    }

    private var titleRow: some View {
        HStack(spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                MarqueeText(
                    text: radio.station?.name ?? String(localized: "Not Playing"),
                    style: .title3, weight: .semibold
                )
                MarqueeText(
                    text: radio.streamTitle ?? String(localized: "Internet Radio"),
                    style: .body, color: .secondaryLabel
                )
                if let error = radio.error {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(Palette.warning)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(Motion.standard, value: radio.streamTitle)

            if let homePage = radio.station?.homePageURL {
                Menu("More", systemImage: "ellipsis.circle") {
                    Button("Open Homepage", systemImage: "safari") { openURL(homePage) }
                }
                .labelStyle(.iconOnly)
                .font(.title3)
            }
        }
    }

    private var liveTimeline: some View {
        VStack(spacing: Spacing.xs) {
            Capsule()
                .fill(.fill.tertiary)
                .overlay {
                    Capsule()
                        .fill(.tint)
                        .opacity(radio.status == .playing ? 1 : Self.idleTimelineOpacity)
                }
                .frame(height: Self.timelineHeight)
                .padding(.vertical, Self.timelinePadding)
                .animation(Motion.standard, value: radio.status)
            HStack {
                LiveBadge(radio: radio)
                Spacer()
                if let host = radio.station?.homePageURL?.host() {
                    Text(host)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var transport: some View {
        HStack {
            Spacer()
            Button("Previous Station", systemImage: "backward.fill") { radio.playAdjacentStation(by: -1) }
                .font(.title)
                .disabled(!radio.canSwitchStations)
            Spacer()
            Button(
                radio.isPlaying ? "Pause" : "Play",
                systemImage: radio.isPlaying ? "pause.fill" : "play.fill"
            ) {
                radio.togglePlayPause()
            }
            .font(.system(size: Self.playSymbolSize))
            .frame(width: Self.playButtonSide, height: Self.playButtonSide)
            .contentTransition(.symbolEffect(.replace))
            Spacer()
            Button("Next Station", systemImage: "forward.fill") { radio.playAdjacentStation(by: 1) }
                .font(.title)
                .disabled(!radio.canSwitchStations)
            Spacer()
        }
        .labelStyle(.iconOnly)
        .foregroundStyle(.primary)
        .disabled(!radio.isActive)
    }

    private var bottomRow: some View {
        HStack {
            Button("Stop", systemImage: "stop.fill") { radio.stop() }
                .foregroundStyle(.secondary)
            Spacer()
            RoutePickerButton()
                .frame(width: Self.routeButtonSide, height: Self.routeButtonSide)
                .accessibilityLabel("Output Device")
            Spacer()
            Menu("Stations", systemImage: "list.bullet") {
                Picker("Stations", selection: stationSelection) {
                    ForEach(radio.stations.filter { $0.streamURL != nil }) { station in
                        Text(station.name).tag(station.id)
                    }
                }
            }
            .foregroundStyle(.secondary)
            .disabled(!radio.canSwitchStations)
        }
        .labelStyle(.iconOnly)
        .font(.title3)
    }

    private var stationSelection: Binding<String> {
        Binding {
            radio.station?.id ?? ""
        } set: { id in
            guard id != radio.station?.id, let station = radio.stations.first(where: { $0.id == id }) else { return }
            radio.play(station)
        }
    }

    private static let pausedScale: CGFloat = 0.86
    private static let playSymbolSize: CGFloat = 48
    private static let playButtonSide: CGFloat = 64
    private static let routeButtonSide: CGFloat = 28
    private static let timelineHeight: CGFloat = 4
    private static let timelinePadding: CGFloat = 10
    private static let idleTimelineOpacity: Double = 0.35
}
#endif
