#if os(macOS)
import NavidromeKit
import NaviTunesCore
import SwiftUI
import Tokens

/// The internet radio stations configured on the server: play, stop, and each station's homepage.
/// A double-click starts a station.
struct RadioView: View {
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
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer()
                    Button(
                        radio.isPlaying ? "Pause" : "Play",
                        systemImage: radio.isPlaying ? "pause.fill" : "play.fill"
                    ) {
                        radio.togglePlayPause()
                    }
                    .help(radio.isPlaying ? String(localized: "Pause") : String(localized: "Play"))
                    Button("Stop", systemImage: "stop.fill") { radio.stop() }
                        .help("Stop")
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .padding(.vertical, Spacing.xs)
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

/// A station: name and homepage, with play or stop on the right.
private struct RadioStationRow: View {
    let station: InternetRadioStation
    let radio: RadioPlayer

    @Environment(\.openURL) private var openURL

    private var isCurrent: Bool { radio.station?.id == station.id }

    var body: some View {
        HStack(spacing: Spacing.m) {
            Image(systemName: isCurrent && radio.isPlaying ? "speaker.wave.2.fill" : "dot.radiowaves.left.and.right")
                .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(station.name)
                    .lineLimit(1)
                if let homePage = station.homePageURL {
                    Link(homePage.host() ?? homePage.absoluteString, destination: homePage)
                        .font(.caption)
                        .help(homePage.absoluteString)
                }
            }
            Spacer()
            playButton
        }
        .padding(.vertical, Spacing.xxs)
        .contentShape(.rect)
        .onTapGesture(count: 2) { start() }
        .contextMenu {
            Button("Play") { start() }
                .disabled(station.streamURL == nil)
            if let homePage = station.homePageURL {
                Button("Open Homepage") { openURL(homePage) }
            }
        }
    }

    @ViewBuilder
    private var playButton: some View {
        if isCurrent {
            Button("Stop", systemImage: "stop.fill") { radio.stop() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Stop")
        } else {
            Button("Play", systemImage: "play.fill") { start() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .disabled(station.streamURL == nil)
                .help("Play")
        }
    }

    private func start() {
        guard station.streamURL != nil else { return }
        radio.play(station)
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
