import AudioEngine
import LibraryStore
import NaviTunesUI
import SwiftUI

/// Einstellungen: Server und Abgleich, Wiedergabe, Speicher.
struct SettingsScreen: View {
    let session: AppModel.Session

    @Environment(AppModel.self) private var app

    @AppStorage(SettingsKey.syncOnActivate, store: AppProfile.defaults) private var syncOnActivate = true
    @AppStorage(SettingsKey.crossfade, store: AppProfile.defaults) private var crossfade = false
    @AppStorage(SettingsKey.crossfadeSeconds, store: AppProfile.defaults)
    private var crossfadeSeconds = SettingsKey.defaultCrossfadeSeconds
    @AppStorage(SettingsKey.volumeAdjustment, store: AppProfile.defaults)
    private var volumeAdjustment = VolumeAdjustment.Mode.off.rawValue
    @AppStorage(SettingsKey.coverCacheLimit, store: AppProfile.defaults)
    private var coverCacheLimit = SettingsKey.defaultCoverCacheLimit

    @AppStorage(SettingsKey.prefetchCovers, store: AppProfile.defaults) private var prefetchCovers = true

    @State private var coverBytes: Int?
    @State private var databaseBytes: Int?
    @State private var password = ""
    @State private var passwordError: String?
    @State private var isSigningIn = false
    @State private var isConfirmingSignOut = false

    private static let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "?"

    private var playback: Playback { session.playback }

    var body: some View {
        Form {
            serverSection
            if app.connection == .unauthorized { passwordSection }
            syncSection
            playbackSection
            equalizerSection
            storageSection
            coverPrefetchSection
            Section {
                Button("Abmelden …", role: .destructive) { isConfirmingSignOut = true }
            } footer: {
                Text("NaviTunes \(Self.version)")
                    .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Einstellungen")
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
        .confirmationDialog("Vom Server abmelden?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
            Button("Abmelden") {
                Task { await app.signOut(deletingData: false) }
            }
            Button("Abmelden und lokale Daten löschen", role: .destructive) {
                Task { await app.signOut(deletingData: true) }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Das Passwort wird aus dem Schlüsselbund entfernt. Die Musik auf dem Server bleibt unberührt.")
        }
    }

    // MARK: - Server

    private var serverSection: some View {
        Section("Server") {
            LabeledContent("Adresse", value: session.account.baseURL.absoluteString)
            LabeledContent("Benutzer", value: session.account.username)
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
            SecureField("Neues Passwort", text: $password)
                .textContentType(.password)
                .submitLabel(.go)
                .onSubmit(signInAgain)
            Button("Erneut anmelden", action: signInAgain)
                .disabled(password.isEmpty || isSigningIn)
        } header: {
            Text("Anmeldung")
        } footer: {
            Text(passwordError ?? "Der Server lehnt das gesicherte Passwort ab.")
                .foregroundStyle(passwordError == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
        }
    }

    private var syncSection: some View {
        Section {
            Toggle("Beim Öffnen nach Änderungen sehen", isOn: $syncOnActivate)
            Button("Jetzt abgleichen") { app.refresh() }
                .disabled(app.isSynchronizing)
            Button("Vollständig neu laden") { app.refresh(mode: .full) }
                .disabled(app.isSynchronizing)
        } header: {
            Text("Abgleich")
        } footer: {
            if let error = app.syncError {
                Text(error).foregroundStyle(.red)
            } else if let last = app.lastRefresh {
                Text("Zuletzt abgeglichen: \(last.formatted(date: .abbreviated, time: .shortened))")
            }
        }
    }

    private var status: String {
        if app.isSynchronizing { return "Gleicht ab …" }
        return switch app.connection {
        case .online: "Verbunden"
        case .offline: "Nicht erreichbar"
        case .unauthorized: "Anmeldung fehlgeschlagen"
        case .unknown: "Verbinde …"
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

    // MARK: - Wiedergabe

    private var playbackSection: some View {
        Section {
            Toggle("Titel überblenden", isOn: $crossfade)
            if crossfade {
                LabeledContent("Dauer") {
                    HStack {
                        Slider(value: $crossfadeSeconds, in: 1...12, step: 1)
                            .accessibilityLabel("Dauer der Überblendung")
                        Text("\(Int(crossfadeSeconds)) s")
                            .monospacedDigit()
                            .frame(width: 40, alignment: .trailing)
                    }
                }
            }
            Picker("Lautstärke anpassen", selection: $volumeAdjustment) {
                Text("Aus").tag(VolumeAdjustment.Mode.off.rawValue)
                Text("Je Titel").tag(VolumeAdjustment.Mode.track.rawValue)
                Text("Je Album").tag(VolumeAdjustment.Mode.album.rawValue)
            }
        } header: {
            Text("Wiedergabe")
        } footer: {
            Text("Aufeinanderfolgende Titel eines Albums werden nie überblendet, sondern ohne Pause gespielt. Die Lautstärkeanpassung nutzt die ReplayGain-Angaben der Dateien.")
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
            Picker("Voreinstellung", selection: Binding(
                get: { playback.equalizer.preset?.name ?? "" },
                set: { name in
                    guard let preset = Equalizer.Preset.all.first(where: { $0.name == name }) else { return }
                    var equalizer = playback.equalizer
                    equalizer.apply(preset)
                    playback.setEqualizer(equalizer)
                }
            )) {
                if playback.equalizer.preset == nil {
                    Text("Eigene").tag("")
                }
                ForEach(Equalizer.Preset.all) { preset in
                    Text(preset.name).tag(preset.name)
                }
            }
            .disabled(!playback.equalizer.isEnabled)
        }
    }

    // MARK: - Speicher

    private var storageSection: some View {
        Section {
            LabeledContent("Mediathek-Datenbank", value: databaseBytes.map(Formats.size) ?? "–")
            LabeledContent("Cover", value: coverBytes.map(Formats.size) ?? "–")
            Picker("Cover höchstens", selection: $coverCacheLimit) {
                Text("250 MB").tag(250)
                Text("500 MB").tag(500)
                Text("1 GB").tag(1000)
                Text("2 GB").tag(2000)
                Text("Unbegrenzt").tag(0)
            }
            Button("Cover-Cache leeren") {
                Task {
                    await session.covers.removeAll()
                    await measure()
                }
            }
            .disabled(coverBytes == 0)
        } header: {
            Text("Speicher")
        } footer: {
            Text("Beides sind Kopien vom Server und werden bei Bedarf neu geladen.")
        }
    }

    private var coverPrefetchSection: some View {
        Section {
            Toggle("Albumcover im Voraus laden", isOn: $prefetchCovers)
            if let progress = app.coverPrefetch {
                ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1))) {
                    Text("\(progress.done.formatted()) von \(progress.total.formatted()) Albumcovern")
                }
            } else {
                Button("Jetzt alle Albumcover laden") { app.prefetchCovers(manual: true) }
            }
        } footer: {
            Text(app.coverPrefetchNote ?? "Nach jedem Abgleich holt NaviTunes die Cover aller Alben, statt erst beim Blättern. Von selbst nur im WLAN; der Knopf lädt auch über Mobilfunk.")
        }
    }

    private func measure() async {
        coverBytes = await session.covers.diskUsage()
        databaseBytes = session.library.databaseSize()
    }
}
