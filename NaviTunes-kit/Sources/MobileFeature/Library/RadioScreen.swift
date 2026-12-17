#if os(iOS)
import NavidromeKit
import NaviTunesCore
import SwiftUI
import Tokens

struct RadioScreen: View {
    let session: AppModel.Session

    private var radio: RadioPlayer { session.radio }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xl) {
                if let station = radio.station {
                    RadioHeroCard(station: station, radio: radio)
                        .transition(.opacity.combined(with: .scale(scale: Self.heroInsertionScale, anchor: .top)))
                }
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
            .animation(Motion.standard, value: radio.station?.id)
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
            LazyVGrid(columns: Self.columns, alignment: .leading, spacing: Spacing.xl) {
                ForEach(radio.stations) { station in
                    RadioStationTile(station: station, radio: radio)
                }
            }
        }
    }

    private static let columns = [
        GridItem(.adaptive(minimum: CoverMetric.tileMinimum, maximum: CoverMetric.tileMaximum), spacing: Spacing.l, alignment: .top)
    ]
    private static let heroInsertionScale: CGFloat = 0.96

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

private struct RadioHeroCard: View {
    let station: InternetRadioStation
    let radio: RadioPlayer

    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            HStack(alignment: .center, spacing: Spacing.l) {
                StationArtwork(station: station)
                    .frame(width: Self.artworkSide, height: Self.artworkSide)
                    .clipShape(.rect(cornerRadius: Radius.tile))
                    .elevation(.tile)
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    LiveBadge(radio: radio)
                    Text(station.name)
                        .font(.title3.weight(.semibold))
                        .tracking(-0.4)
                        .lineLimit(2)
                    if let title = radio.streamTitle ?? station.homePageURL?.host() {
                        Text(title)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .contentTransition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(Motion.standard, value: radio.streamTitle)
            }
            controls
        }
        .padding(Spacing.l)
        .background(.fill.quaternary, in: .rect(cornerRadius: Radius.artwork))
        .contextMenu {
            if let homePage = station.homePageURL {
                Button("Open Homepage", systemImage: "safari") { openURL(homePage) }
            }
        }
    }

    private var controls: some View {
        HStack(spacing: Spacing.m) {
            Button {
                radio.togglePlayPause()
            } label: {
                Label(radio.isPlaying ? "Pause" : "Play", systemImage: radio.isPlaying ? "pause.fill" : "play.fill")
                    .labelStyle(.titleAndIcon)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            Button {
                radio.stop()
            } label: {
                Label("Stop", systemImage: "stop.fill")
                    .labelStyle(.titleAndIcon)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .controlSize(.large)
        .fontWeight(.semibold)
    }

    private static let artworkSide: CGFloat = 112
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
                            .padding(Spacing.s + Spacing.xxs)
                            .glassEffect(.regular.tint(.accentColor), in: .circle)
                            .padding(Spacing.s)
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
