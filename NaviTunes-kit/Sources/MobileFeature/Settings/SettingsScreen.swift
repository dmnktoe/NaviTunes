#if os(iOS)
import AudioEngine
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI

struct SettingsScreen: View {
    let session: AppModel.Session

    @Environment(AppModel.self) private var app

    @AppStorage(SettingsKey.syncOnActivate) private var syncOnActivate = true
    @AppStorage(SettingsKey.crossfade) private var crossfade = false
    @AppStorage(SettingsKey.crossfadeSeconds)
    private var crossfadeSeconds = SettingsKey.defaultCrossfadeSeconds
    @AppStorage(SettingsKey.volumeAdjustment)
    private var volumeAdjustment = VolumeAdjustment.Mode.off.rawValue
    @AppStorage(SettingsKey.coverCacheLimit)
    private var coverCacheLimit = SettingsKey.defaultCoverCacheLimit

    @AppStorage(SettingsKey.prefetchCovers) private var prefetchCovers = true

    @State private var coverBytes: Int?
    @State private var databaseBytes: Int?
    @State private var password = ""
    @State private var passwordError: String?
    @State private var isSigningIn = false
    @State private var isConfirmingSignOut = false
    @State private var servers = ServerManagement()
    @State private var serverName = ""

    private var playback: Playback { session.playback }

    var body: some View {
        Form {
            serverSection
            ServerListSection(management: servers)
            if app.connection == .unauthorized { passwordSection }
            syncSection
            playbackSection
            StreamingQualitySection()
            equalizerSection
            storageSection
            DownloadSettingsSection(downloads: session.downloads)
            coverPrefetchSection
            Section {
                LabeledContent("Version", value: AppProfile.version)
                Link("Release Notes", destination: AppProfile.releaseNotesURL)
            }
            Section {
                Button("Sign Out…", role: .destructive) { isConfirmingSignOut = true }
            }
        }
        .navigationTitle("Settings")
        .serverManagement(servers)
        .task { await measure() }
        .onChange(of: crossfade) { playback.playbackSettingsChanged() }
        .onChange(of: crossfadeSeconds) { playback.playbackSettingsChanged() }
        .onChange(of: volumeAdjustment) { playback.playbackSettingsChanged() }
        .onChange(of: prefetchCovers) { app.prefetchCovers() }
        .onChange(of: app.coverPrefetch == nil) {
            Task { await measure() }
        }
        .onChange(of: coverCacheLimit) {
            app.pruneCoverCache()
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                await measure()
            }
        }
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

    private var equalizerSection: some View {
        Section("Equalizer") {
            Toggle("Equalizer", isOn: Binding(
                get: { playback.equalizer.isEnabled },
                set: { isEnabled in
                    var equalizer = playback.equalizer
                    equalizer.isEnabled = isEnabled
                    playback.setEqualizer(equalizer)
                }
            ))
            Picker("Preset", selection: Binding(
                get: { playback.equalizer.preset?.name ?? "" },
                set: { name in
                    guard let preset = Equalizer.Preset.all.first(where: { $0.name == name }) else { return }
                    var equalizer = playback.equalizer
                    equalizer.apply(preset)
                    playback.setEqualizer(equalizer)
                }
            )) {
                if playback.equalizer.preset == nil {
                    Text("Custom").tag("")
                }
                ForEach(Equalizer.Preset.all) { preset in
                    Text(preset.name).tag(preset.name)
                }
            }
            .disabled(!playback.equalizer.isEnabled)
        }
    }

    // MARK: - Storage

    private var storageSection: some View {
        Section {
            LabeledContent("Library Database", value: databaseBytes.map(Formats.size) ?? "–")
            LabeledContent("Covers", value: coverBytes.map(Formats.size) ?? "–")
            Picker("Cover Cache Limit", selection: $coverCacheLimit) {
                Text("250 MB").tag(250)
                Text("500 MB").tag(500)
                Text("1 GB").tag(1000)
                Text("2 GB").tag(2000)
                Text("Unlimited").tag(0)
            }
            Button("Clear Cover Cache") {
                Task {
                    await session.covers.removeAll()
                    await measure()
                }
            }
            .disabled(coverBytes == 0)
        } header: {
            Text("Storage")
        } footer: {
            Text("Both are copies from the server and are downloaded again when needed.")
        }
    }

    private var coverPrefetchSection: some View {
        Section {
            Toggle("Preload Album Covers", isOn: $prefetchCovers)
            if let progress = app.coverPrefetch {
                ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1))) {
                    Text("\(progress.done.formatted()) of \(progress.total.formatted()) album covers")
                }
            } else {
                Button("Load All Album Covers Now") { app.prefetchCovers(manual: true) }
            }
        } footer: {
            Text(app.coverPrefetchNote ?? String(localized: "After every sync, NaviTunes downloads the covers of all albums instead of waiting until you scroll. Automatically only on Wi-Fi; the button also downloads over cellular."))
        }
    }

    private func measure() async {
        coverBytes = await session.covers.diskUsage()
        databaseBytes = session.library.databaseSize()
    }
}
#endif

