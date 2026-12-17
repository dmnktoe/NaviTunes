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
    @State private var servers = ServerManagement()
    @State private var serverName = ""

    private var playback: Playback { session.playback }

    var body: some View {
        Form {
            Section {
                NavigationLink {
                    Form {
                        serverSection
                        ServerListSection(management: servers)
                    }
                    .navigationTitle("Server")
                    .navigationBarTitleDisplayMode(.inline)
                    .serverManagement(servers)
                } label: {
                    ServerCard(
                        title: app.accountList.title(for: session.account),
                        address: serverDetail,
                        status: status,
                        color: statusColor
                    )
                }
            }
            if app.connection == .unauthorized { passwordSection }
            Section {
                NavigationLink {
                    page("Playback") {
                        playbackSection
                        StreamingQualitySection()
                    }
                } label: {
                    SettingsLabel(title: "Playback", systemImage: "play.fill", color: .red)
                }
                NavigationLink {
                    EqualizerScreen(playback: playback)
                } label: {
                    SettingsLabel(title: "Equalizer", systemImage: "slider.vertical.3", color: .pink)
                }
                NavigationLink {
                    page("Downloads") {
                        DownloadSettingsSection(downloads: session.downloads)
                    }
                } label: {
                    SettingsLabel(title: "Downloads", systemImage: "arrow.down", color: .green)
                }
            }
            Section {
                NavigationLink {
                    page("Sync") { syncSection }
                } label: {
                    SettingsLabel(title: "Sync", systemImage: "arrow.triangle.2.circlepath", color: .blue)
                }
                NavigationLink {
                    StorageScreen(session: session)
                } label: {
                    SettingsLabel(title: "Storage", systemImage: "internaldrive.fill", color: .gray)
                }
            }
            Section {
                LabeledContent("Version", value: AppProfile.version)
                Link("Release Notes", destination: AppProfile.releaseNotesURL)
            }
            Section {
                Button("Sign Out…", role: .destructive) { isConfirmingSignOut = true }
            }
        }
        .navigationTitle("More")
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
            if let warning = app.credentialWarning {
                Text(warning)
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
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
                .foregroundStyle(passwordError == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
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
            if let error = app.syncError {
                Text(error).foregroundStyle(.red)
            } else if let last = app.lastRefresh {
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
        if app.isSynchronizing { return .accentColor }
        return switch app.connection {
        case .online: .green
        case .offline: .orange
        case .unauthorized: .red
        case .unknown: .gray
        }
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
}

private struct ServerCard: View {
    let title: String
    let address: String
    let status: String
    let color: Color

    var body: some View {
        HStack(spacing: Spacing.l) {
            Text(verbatim: monogram)
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: Self.side, height: Self.side)
                .background(Color.accentColor.gradient, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(verbatim: title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                Text(verbatim: address)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: Spacing.xs + Spacing.xxs) {
                    Circle()
                        .fill(color)
                        .frame(width: Self.dot, height: Self.dot)
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, Spacing.xs)
        .accessibilityElement(children: .combine)
    }

    private var monogram: String {
        title.first.map { String($0).uppercased() } ?? "N"
    }

    private static let side: CGFloat = 60
    private static let dot: CGFloat = 8
}

private struct SettingsLabel: View {
    let title: LocalizedStringKey
    let systemImage: String
    let color: Color

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: systemImage)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: Self.side, height: Self.side)
                .background(color.gradient, in: .rect(cornerRadius: Self.radius, style: .continuous))
        }
    }

    private static let side: CGFloat = 29
    private static let radius: CGFloat = 7
}
#endif

