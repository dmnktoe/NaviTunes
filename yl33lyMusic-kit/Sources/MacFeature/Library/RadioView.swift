#if os(macOS)
import DesignSystem
import NavidromeKit
import yl33lyMusicCore
import SwiftUI
import Tokens

struct RadioView: View {
    let session: AppModel.Session

    private var radio: RadioPlayer { session.radio }

    var body: some View {
        VStack(spacing: 0) {
            stationGrid
            StatusBar(text: status)
        }
        .task {
            if !radio.hasLoadedStations { await radio.loadStations() }
        }
    }

    private var stationGrid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xl) {
                Text("Radio")
                    .font(.largeTitle.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                if !radio.stations.isEmpty {
                    LazyVGrid(columns: Self.columns, alignment: .leading, spacing: Spacing.xl) {
                        ForEach(radio.stations) { station in
                            RadioStationTile(station: station, radio: radio)
                        }
                    }
                }
            }
            .padding(Spacing.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OverlayScroller())
        }
        .overlay { placeholder }
    }

    private var status: String {
        guard radio.hasLoadedStations, radio.stationsError == nil else { return String(localized: "Radio") }
        let count = radio.stations.count
        return count == 1 ? String(localized: "1 station") : String(localized: "\(count.formatted()) stations")
    }

    private static let columns = [
        GridItem(.adaptive(minimum: CoverMetric.tileMinimum, maximum: CoverMetric.tileMaximum), spacing: Spacing.xl, alignment: .top)
    ]

    @ViewBuilder
    private var placeholder: some View {
        if radio.stations.isEmpty {
            if radio.isLoadingStations || !radio.hasLoadedStations {
                ProgressView()
            } else if let error = radio.stationsError {
                ContentUnavailableView {
                    Label("Stations Unavailable", systemImage: "wifi.slash")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") {
                        Task { await radio.loadStations() }
                    }
                }
            } else {
                ContentUnavailableView(
                    "No Radio Stations", systemImage: "dot.radiowaves.left.and.right",
                    description: Text("An administrator can add internet radio stations in Navidrome’s web interface.")
                )
            }
        }
    }
}

private struct RadioStationTile: View {
    let station: InternetRadioStation
    let radio: RadioPlayer

    @Environment(\.openURL) private var openURL
    @State private var icon: CGImage?
    @State private var isHovered = false

    private var isCurrent: Bool { radio.station?.id == station.id }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            StationArtworkImage(name: station.name, image: icon)
                .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
                .overlay(alignment: .bottomLeading) {
                    if isCurrent {
                        LiveLevelIndicator(isAnimating: radio.status == .playing)
                            .frame(width: Self.indicatorWidth, height: Self.indicatorHeight)
                            .foregroundStyle(.white)
                            .padding(Spacing.s)
                            .glassEffect(CoverPlayButton.glass, in: .circle)
                            .padding(Spacing.s)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if isHovered, station.streamURL != nil {
                        CoverPlayButton(
                            isCurrent && radio.isPlaying ? String(localized: "Pause") : String(localized: "Play"),
                            isPlaying: isCurrent && radio.isPlaying,
                            action: toggle
                        )
                        .allowsWindowActivationEvents(true)
                        .padding(Spacing.s)
                        .transition(.scale(scale: Self.buttonScale).combined(with: .opacity))
                    }
                }
                .elevation(.tile)
                .animation(Motion.quick, value: isCurrent)
                .animation(Motion.quick, value: isHovered)
                .onHover { isHovered = $0 }
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(station.name)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .contentShape(.rect)
        .onTapGesture(perform: toggle)
        .opacity(station.streamURL == nil ? Self.unavailableOpacity : 1)
        .help(station.homePageURL?.absoluteString ?? station.name)
        .symbolContextMenu {
            if isCurrent {
                Button(radio.isPlaying ? "Pause" : "Play", systemImage: radio.isPlaying ? "pause.fill" : TrackMenuIcon.play) { radio.togglePlayPause() }
                Button("Stop", systemImage: "stop.fill") { radio.stop() }
            } else {
                Button("Play", systemImage: TrackMenuIcon.play) { toggle() }
                    .disabled(station.streamURL == nil)
            }
            if let homePage = station.homePageURL {
                Divider()
                Button("Open Homepage", systemImage: "globe") { openURL(homePage) }
            }
        }
        .task(id: station.homePageURL) {
            icon = StationIcons.shared.cachedImage(for: station)
            if icon == nil {
                icon = await StationIcons.shared.image(for: station)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(station.name)
        .accessibilityValue(isCurrent ? radio.statusText : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, toggle)
    }

    private var detail: String {
        if isCurrent { return radio.streamTitle ?? radio.statusText }
        return station.homePageURL?.host() ?? String(localized: "Internet Radio")
    }

    private func toggle() {
        guard station.streamURL != nil else { return }
        if isCurrent {
            radio.togglePlayPause()
        } else {
            radio.play(station)
        }
    }

    private static let indicatorWidth: CGFloat = 16
    private static let indicatorHeight: CGFloat = 12
    private static let unavailableOpacity = 0.5
    private static let buttonScale = 0.7
}

extension RadioPlayer {
    var statusText: String {
        switch status {
        case .loading: String(localized: "Connecting…")
        case .playing: String(localized: "Live")
        case .paused: String(localized: "Paused")
        case .stopped: ""
        }
    }
}
#endif

