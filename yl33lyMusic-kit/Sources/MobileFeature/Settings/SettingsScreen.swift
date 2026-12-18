#if os(iOS)
import AudioEngine
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct SettingsScreen: View {
    let session: AppModel.Session

    @Environment(AppModel.self) private var app

    @AppStorage(SettingsKey.syncOnActivate) private var syncOnActivate = true
    @AppStorage(SettingsKey.crossfade) private var crossfade = false
    @AppStorage(SettingsKey.crossfadeSeconds)
    private var crossfadeSeconds = SettingsKey.defaultCrossfadeSeconds
    @AppStorage(SettingsKey.volumeAdjustment)
    private var volumeAdjustment = VolumeAdjustment.Mode.off.rawValue
    @State private var password = ""
    @State private var passwordError: String?
    @State private var isSigningIn = false
    @State private var isConfirmingSignOut = false
    @State private var isConfirmingClearHistory = false
    @State private var query = ""
    @State private var servers = ServerManagement()
    @State private var serverName = ""

    private var playback: Playback { session.playback }

    var body: some View {
        List {
            if query.isEmpty {
                accountSection
                statusSection
                if app.connection == .unauthorized { passwordSection }
                Section {
                    pageRow(.display)
                    pageRow(.playback)
                    pageRow(.equalizer, value: equalizerValue)
                }
                Section {
                    pageRow(.downloads, value: downloadsValue)
                    pageRow(.sync, value: syncValue)
                    pageRow(.storage)
                }
                aboutSection
                Section {
                    Button(role: .destructive) {
                        isConfirmingSignOut = true
                    } label: {
                        Text("Sign Out…")
                            .frame(maxWidth: .infinity)
                    }
                }
            } else {
                searchResults
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: Text("Search Settings"))
        .navigationTitle("More")
        .navigationBarTitleDisplayMode(.large)
        .onChange(of: crossfade) { playback.playbackSettingsChanged() }
        .onChange(of: crossfadeSeconds) { playback.playbackSettingsChanged() }
        .onChange(of: volumeAdjustment) { playback.playbackSettingsChanged() }
        .confirmationDialog("Sign Out of the Server?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
            Button("Sign Out") {
                Task { await app.signOut(deletingData: false) }
            }
            Button("Sign Out and Delete Local Data", role: .destructive) {
                Task { await app.signOut(deletingData: true) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The password is removed from the keychain. The music on the server isn’t affected.")
        }
    }

    // MARK: - Overview

    private var accountSection: some View {
        Section {
            NavigationLink {
                destination(.server)
            } label: {
                AccountCard(
                    title: app.accountList.title(for: session.account),
                    address: serverDetail,
                    status: status,
                    color: statusColor
                )
            }
            let others = app.accountList.accounts.filter { $0 != session.account }
            if !others.isEmpty {
                NavigationLink {
                    destination(.server)
                } label: {
                    HStack(spacing: Spacing.l) {
                        OtherServers(titles: others.map { app.accountList.title(for: $0) })
                            .frame(width: AccountCard.avatar, alignment: .leading)
                        Text("Other Servers")
                        Spacer(minLength: Spacing.s)
                        Text(others.count, format: .number)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var statusSection: some View {
        if app.isSynchronizing {
            Section {
                HStack(spacing: Spacing.m) {
                    Text(app.syncProgress?.label ?? String(localized: "Syncing…"))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Spacer(minLength: Spacing.s)
                    ProgressView()
                }
                .animation(Motion.quick, value: app.syncProgress?.label)
            }
        } else if case .offline = app.connection {
            Section {
                NavigationLink {
                    destination(.server)
                } label: {
                    HStack {
                        Text("Server Unreachable")
                        Spacer(minLength: Spacing.s)
                        StatusBadge(systemImage: "wifi.slash", color: Palette.warning)
                    }
                }
            }
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent {
                Text(verbatim: AppProfile.version)
            } label: {
                SettingsRowLabel(title: String(localized: "Version"), systemImage: "info", color: .gray)
            }
            Link(destination: AppProfile.releaseNotesURL) {
                HStack {
                    SettingsRowLabel(title: String(localized: "Release Notes"), systemImage: "doc.text.fill", color: .gray)
                        .foregroundStyle(.primary)
                    Spacer(minLength: Spacing.s)
                    Image(systemName: "arrow.up.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    @ViewBuilder
    private var searchResults: some View {
        let matches = SettingsPage.allCases.filter { $0.matches(query) }
        if matches.isEmpty {
            ContentUnavailableView.search(text: query)
                .listRowBackground(Color.clear)
        } else {
            Section {
                ForEach(matches) { page in
                    pageRow(page)
                }
            }
        }
    }

    private func pageRow(_ page: SettingsPage, value: String? = nil) -> some View {
        NavigationLink {
            destination(page)
        } label: {
            LabeledContent {
                if let value { Text(verbatim: value) }
            } label: {
                SettingsRowLabel(title: page.title, systemImage: page.systemImage, color: page.color)
            }
        }
    }

    @ViewBuilder
    private func destination(_ target: SettingsPage) -> some View {
        switch target {
        case .server:
            Form {
                serverSection
                ServerListSection(management: servers)
            }
            .navigationTitle("Server")
            .navigationBarTitleDisplayMode(.inline)
            .serverManagement(servers)
        case .display:
            DisplaySettingsScreen(session: session)
        case .playback:
            page("Playback") {
                playbackSection
                StreamingQualitySection()
                historySection
            }
        case .equalizer:
            EqualizerScreen(playback: playback)
        case .downloads:
            page("Downloads") {
                DownloadSettingsSection(downloads: session.downloads)
            }
        case .sync:
            page("Sync") { syncSection }
        case .storage:
            StorageScreen(session: session)
        }
    }

    private var equalizerValue: String {
        let equalizer = playback.equalizer
        guard equalizer.isEnabled else { return String(localized: "Off") }
        return equalizer.preset?.name ?? String(localized: "Custom")
    }

    private var downloadsValue: String? {
        let count = session.downloads.downloadedIDs.count
        return count > 0 ? count.formatted() : nil
    }

    private var syncValue: String? {
        app.lastRefresh?.formatted(.relative(presentation: .named))
    }

    private func page(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        Form { content() }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Server

    private var serverSection: some View {
        Section("Server") {
            LabeledContent("Name") {
                TextField("Name", text: $serverName, prompt: Text(verbatim: session.account.displayName))
                    .multilineTextAlignment(.trailing)
                    .submitLabel(.done)
            }
            .onChange(of: session.account, initial: true) {
                serverName = app.accountList.names[session.account] ?? ""
            }
            .onChange(of: serverName) { app.rename(session.account, to: serverName) }
            LabeledContent("Address", value: session.account.baseURL.absoluteString)
            LabeledContent("Username", value: session.account.username)
            LabeledContent("Status", value: status)
        }
    }

    private var passwordSection: some View {
        Section {
            SecureField("New Password", text: $password)
                .textContentType(.password)
                .submitLabel(.go)
                .onSubmit(signInAgain)
            Button("Sign In Again", action: signInAgain)
                .disabled(password.isEmpty || isSigningIn)
        } header: {
            Text("Sign-In")
        } footer: {
            Text(passwordError ?? String(localized: "The server rejected the saved password."))
                .foregroundStyle(passwordError == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Palette.error))
        }
    }

    private var syncSection: some View {
        Section {
            Toggle("Check for Changes When Opened", isOn: $syncOnActivate)
            Button("Sync Now") { app.refresh() }
                .disabled(app.isSynchronizing)
            Button("Reload Entire Library") { app.refresh(mode: .full) }
                .disabled(app.isSynchronizing)
        } header: {
            Text("Sync")
        } footer: {
            if let last = app.lastRefresh {
                Text("Last synced: \(last.formatted(date: .abbreviated, time: .shortened))")
            }
        }
    }

    private var serverDetail: String {
        let url = session.account.baseURL
        let host = url.host().map { host in url.port.map { "\(host):\($0)" } ?? host } ?? url.absoluteString
        return "\(session.account.username) · \(host)"
    }

    private var statusColor: Color {
        app.isSynchronizing ? .accentColor : app.connection.statusColor
    }

    private var status: String {
        if app.isSynchronizing { return String(localized: "Syncing…") }
        return switch app.connection {
        case .online: String(localized: "Connected")
        case .offline: String(localized: "Unreachable")
        case .unauthorized: String(localized: "Sign-In Failed")
        case .unknown: String(localized: "Connecting…")
        }
    }

    private func signInAgain() {
        guard !password.isEmpty, !isSigningIn else { return }
        isSigningIn = true
        passwordError = nil
        Task {
            do {
                try await app.updatePassword(password)
                password = ""
            } catch {
                passwordError = error.localizedDescription
            }
            isSigningIn = false
        }
    }

    // MARK: - Playback

    private var playbackSection: some View {
        Section {
            Toggle("Crossfade Songs", isOn: $crossfade)
            if crossfade {
                LabeledContent("Duration") {
                    HStack {
                        Slider(value: $crossfadeSeconds, in: 1...12, step: 1)
                            .accessibilityLabel("Crossfade Duration")
                        Text("\(Int(crossfadeSeconds)) s")
                            .monospacedDigit()
                            .frame(width: 40, alignment: .trailing)
                    }
                }
            }
            Picker("Volume Adjustment", selection: $volumeAdjustment) {
                Text("Off").tag(VolumeAdjustment.Mode.off.rawValue)
                Text("Per Song").tag(VolumeAdjustment.Mode.track.rawValue)
                Text("Per Album").tag(VolumeAdjustment.Mode.album.rawValue)
            }
        } header: {
            Text("Playback")
        } footer: {
            Text("Consecutive songs from an album are never crossfaded; they play without a gap. Volume adjustment uses the ReplayGain information in the files.")
        }
    }

    private var historySection: some View {
        Section {
            Button("Close Player") { session.endPlayback() }
                .disabled(!session.hasPlayer)
            Button("Clear Recently Played…", role: .destructive) { isConfirmingClearHistory = true }
                .disabled(!session.content.hasRecentlyPlayed)
        } header: {
            Text("History")
        } footer: {
            Text("Closing the player ends playback and empties the queue. Clearing Recently Played empties the list, Continue Listening and the widgets on this device; play counts on the server stay.")
        }
        .confirmationDialog("Clear Recently Played?", isPresented: $isConfirmingClearHistory, titleVisibility: .visible) {
            Button("Clear Recently Played", role: .destructive) { session.content.clearRecentlyPlayed() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Play counts and Most Played aren’t affected.")
        }
    }
}

private enum SettingsPage: CaseIterable, Identifiable {
    case server, display, playback, equalizer, downloads, sync, storage

    var id: Self { self }

    var title: String {
        switch self {
        case .server: String(localized: "Server")
        case .display: String(localized: "Display")
        case .playback: String(localized: "Playback")
        case .equalizer: String(localized: "Equalizer")
        case .downloads: String(localized: "Downloads")
        case .sync: String(localized: "Sync")
        case .storage: String(localized: "Storage")
        }
    }

    var systemImage: String {
        switch self {
        case .server: "server.rack"
        case .display: "sun.max.fill"
        case .playback: "play.fill"
        case .equalizer: "slider.vertical.3"
        case .downloads: "arrow.down.to.line"
        case .sync: "arrow.triangle.2.circlepath"
        case .storage: "internaldrive.fill"
        }
    }

    var color: Color {
        switch self {
        case .server: .indigo
        case .display: .blue
        case .playback: Palette.accent
        case .equalizer: .orange
        case .downloads: .teal
        case .sync: .green
        case .storage: .gray
        }
    }

    func matches(_ query: String) -> Bool {
        ([title] + keywords).contains { $0.localizedStandardContains(query.trimmingCharacters(in: .whitespaces)) }
    }

    private var keywords: [String] {
        switch self {
        case .server: [String(localized: "Address"), String(localized: "Username"), String(localized: "Password"), String(localized: "Name")]
        case .display: [
            String(localized: "Appearance"), String(localized: "Dark"), String(localized: "Light"), String(localized: "Song Lists"),
            String(localized: "Grids"), String(localized: "Columns"), String(localized: "Tabs"), String(localized: "Library Home"),
            String(localized: "Background"),
        ]
        case .playback: [
            String(localized: "Crossfade Songs"), String(localized: "Volume Adjustment"), String(localized: "Streaming Quality"),
            String(localized: "History"),
        ]
        case .equalizer: [String(localized: "Preamp")]
        case .downloads: [String(localized: "Cellular")]
        case .sync: [String(localized: "Reload Entire Library"), String(localized: "Check for Changes When Opened")]
        case .storage: [String(localized: "Covers")]
        }
    }
}

private struct SettingsRowLabel: View {
    let title: String
    let systemImage: String
    let color: Color

    var body: some View {
        Label {
            Text(verbatim: title)
        } icon: {
            SettingsIcon(systemImage: systemImage, color: color)
        }
    }
}

private struct SettingsIcon: View {
    let systemImage: String
    let color: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        Image(systemName: systemImage)
            .symbolVariant(.fill)
            .font(.system(size: Self.glyph, weight: .medium))
            .imageScale(.medium)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(Self.glyphShadowOpacity), radius: Self.glyphShadowRadius, y: Self.glyphShadowOffset)
            .frame(width: Self.side, height: Self.side)
            .background {
                shape.fill(
                    LinearGradient(
                        colors: [color.mix(with: .white, by: Self.lift), color, color.mix(with: .black, by: Self.sink)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(Self.rimTop), .white.opacity(Self.rimBottom)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: Stroke.hairline
                )
            }
            .compositingGroup()
            .accessibilityHidden(true)
    }

    private static let side: CGFloat = 29
    private static let glyph: CGFloat = 16
    private static let radius: CGFloat = 7
    private static let lift = 0.16
    private static let sink = 0.1
    private static let rimTop = 0.35
    private static let rimBottom = 0.06
    private static let glyphShadowOpacity = 0.18
    private static let glyphShadowRadius: CGFloat = 0.5
    private static let glyphShadowOffset: CGFloat = 0.5
}

private struct AccountCard: View {
    let title: String
    let address: String
    let status: String
    let color: Color

    var body: some View {
        HStack(spacing: Spacing.l) {
            Monogram(title: title, font: .title.weight(.semibold))
                .frame(width: Self.avatar, height: Self.avatar)
                .overlay(alignment: .bottomTrailing) {
                    Circle()
                        .fill(color)
                        .frame(width: Self.dot, height: Self.dot)
                        .overlay(Circle().strokeBorder(Color(.secondarySystemGroupedBackground), lineWidth: Self.ring))
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(verbatim: title)
                    .font(.title2.weight(.semibold))
                    .lineLimit(1)
                Text(verbatim: address)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.vertical, Spacing.s)
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(status))
    }

    static let avatar: CGFloat = 68
    private static let dot: CGFloat = 18
    private static let ring: CGFloat = 3
}

private struct OtherServers: View {
    let titles: [String]

    var body: some View {
        HStack(spacing: -Self.overlap) {
            ForEach(Array(titles.prefix(Self.limit).enumerated()), id: \.offset) { _, title in
                Monogram(title: title, font: .subheadline.weight(.semibold))
                    .frame(width: Self.side, height: Self.side)
                    .overlay(Circle().strokeBorder(Color(.secondarySystemGroupedBackground), lineWidth: Self.ring))
            }
        }
        .accessibilityHidden(true)
    }

    private static let side: CGFloat = 36
    private static let overlap: CGFloat = 10
    private static let ring: CGFloat = 2
    private static let limit = 3
}

private struct Monogram: View {
    let title: String
    let font: Font

    var body: some View {
        Text(verbatim: title.first.map { String($0).uppercased() } ?? "N")
            .font(font)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.accent.gradient, in: .circle)
    }
}

private struct StatusBadge: View {
    let systemImage: String
    let color: Color

    var body: some View {
        Image(systemName: systemImage)
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
            .frame(width: Self.side, height: Self.side)
            .background(color, in: .circle)
            .accessibilityHidden(true)
    }

    private static let side: CGFloat = 26
}
#endif

