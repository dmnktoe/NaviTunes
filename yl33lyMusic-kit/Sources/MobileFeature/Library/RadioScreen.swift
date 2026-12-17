#if os(iOS)
import DesignSystem
import NavidromeKit
import yl33lyMusicCore
import SwiftUI
import Tokens

struct RadioScreen: View {
    let session: AppModel.Session

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var radio: RadioPlayer { session.radio }
    private var columnCount: Int { sizeClass == .regular || verticalSizeClass == .compact ? 5 : 3 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xl) {
                if let error = radio.error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
                if !radio.stations.isEmpty {
                    stations
                }
            }
            .padding(.horizontal, Spacing.l)
            .padding(.top, Spacing.s)
            .padding(.bottom, Spacing.xl)
        }
        .navigationTitle("Radio")
        .refreshable { await radio.loadStations() }
        .overlay { placeholder }
        .task {
            if !radio.hasLoadedStations { await radio.loadStations() }
        }
    }

    private var stations: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Stations")
                .font(.title2.weight(.semibold))
                .tracking(-0.4)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.l) {
                ForEach(radio.stations) { station in
                    RadioStationTile(station: station, radio: radio)
                }
            }
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Spacing.m, alignment: .top), count: columnCount)
    }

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

    private var isCurrent: Bool { radio.station?.id == station.id }

    var body: some View {
        Button {
            if isCurrent {
                radio.togglePlayPause()
            } else {
                radio.play(station)
            }
        } label: {
            label
        }
        .buttonStyle(PressStyle())
        .disabled(station.streamURL == nil)
        .contextMenu {
            if isCurrent {
                Button(radio.isPlaying ? "Pause" : "Play", systemImage: radio.isPlaying ? "pause.fill" : "play.fill") {
                    radio.togglePlayPause()
                }
                Button("Stop", systemImage: "stop.fill") { radio.stop() }
            } else if station.streamURL != nil {
                Button("Play", systemImage: "play.fill") { radio.play(station) }
            }
            if let homePage = station.homePageURL {
                Button("Open Homepage", systemImage: "safari") { openURL(homePage) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(station.name)
        .accessibilityValue(isCurrent ? radio.statusText : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: Spacing.s - Spacing.xxs) {
            StationArtwork(station: station)
                .clipShape(.rect(cornerRadius: Radius.tile))
                .overlay(alignment: .bottomLeading) {
                    if isCurrent {
                        LiveLevelIndicator(isAnimating: radio.status == .playing)
                            .frame(width: Self.indicatorWidth, height: Self.indicatorHeight)
                            .foregroundStyle(.white)
                            .padding(Spacing.s)
                            .glassEffect(.regular.tint(.accentColor), in: .circle)
                            .padding(Spacing.xs)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .elevation(.tile)
                .animation(Motion.quick, value: isCurrent)
            VStack(alignment: .leading, spacing: 1) {
                Text(station.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .contentShape(.rect)
    }

    private var detail: String {
        if isCurrent { return radio.streamTitle ?? radio.statusText }
        return station.homePageURL?.host() ?? String(localized: "Internet Radio")
    }

    private static let indicatorWidth: CGFloat = 14
    private static let indicatorHeight: CGFloat = 11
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
