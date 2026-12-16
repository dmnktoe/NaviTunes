#if os(iOS)
import NavidromeKit
import NaviTunesCore
import SwiftUI
import Tokens

/// The internet radio stations configured on the server. Tapping a station plays it; the station
/// playing can be paused and stopped at the top.
struct RadioScreen: View {
    let session: AppModel.Session

    private var radio: RadioPlayer { session.radio }

    var body: some View {
        List {
            nowPlaying
            if let error = radio.error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }
            if !radio.stations.isEmpty {
                Section("Stations") {
                    ForEach(radio.stations) { station in
                        RadioStationRow(station: station, radio: radio)
                    }
                }
            }
        }
        .navigationTitle("Radio")
        .refreshable { await radio.loadStations() }
        .overlay { placeholder }
        .task {
            if !radio.hasLoadedStations { await radio.loadStations() }
        }
    }

    @ViewBuilder
    private var nowPlaying: some View {
        if let station = radio.station {
            Section("Now Playing") {
                HStack(spacing: Spacing.m) {
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(station.name)
                            .font(.headline)
                        Text(radio.streamTitle ?? radio.statusText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(2)
                    Spacer()
                    Button(
                        radio.isPlaying ? "Pause" : "Play",
                        systemImage: radio.isPlaying ? "pause.fill" : "play.fill"
                    ) {
                        radio.togglePlayPause()
                    }
                    .font(.title2)
                    Button("Stop", systemImage: "stop.fill") { radio.stop() }
                        .font(.title2)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
            }
        }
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

/// A station: tapping plays it (or stops it if it is the one playing); the homepage opens from the menu.
private struct RadioStationRow: View {
    let station: InternetRadioStation
    let radio: RadioPlayer

    @Environment(\.openURL) private var openURL

    private var isCurrent: Bool { radio.station?.id == station.id }

    var body: some View {
        Button {
            if isCurrent {
                radio.stop()
            } else {
                radio.play(station)
            }
        } label: {
            label
        }
        .disabled(station.streamURL == nil)
        .contextMenu {
            if let homePage = station.homePageURL {
                Button("Open Homepage", systemImage: "safari") { openURL(homePage) }
            }
        }
    }

    private var label: some View {
        HStack(spacing: Spacing.m) {
            Image(systemName: isCurrent && radio.isPlaying ? "speaker.wave.2.fill" : "dot.radiowaves.left.and.right")
                .foregroundStyle(.tint)
                .frame(width: CoverMetric.accessory)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(station.name)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let homePage = station.homePageURL {
                    Text(homePage.host() ?? homePage.absoluteString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            if isCurrent {
                Image(systemName: "stop.circle")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Stop")
            }
        }
        .contentShape(.rect)
    }
}

extension RadioPlayer {
    /// What the radio is doing, for when the stream reports no title.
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
