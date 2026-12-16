import AudioEngine
import LibraryStore
import NaviTunesUI
import SwiftUI

/// Das Einstellungsfenster (⌘,).
struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("Allgemein", systemImage: "gearshape") {
                GeneralSettings()
            }
            Tab("Wiedergabe", systemImage: "play.circle") {
                PlaybackSettings()
            }
            Tab("Server", systemImage: "server.rack") {
                ServerSettings()
            }
            Tab("Speicher", systemImage: "internaldrive") {
                StorageSettings()
            }
        }
        .scenePadding()
        .frame(width: 480)
    }
}

private struct GeneralSettings: View {
    @AppStorage(SettingsKey.syncOnActivate, store: AppProfile.defaults) private var syncOnActivate = true
    @State private var updater = AppUpdater.shared

    private static let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "?"

    var body: some View {
        Form {
            Section {
                Toggle("Beim Wechsel zu NaviTunes nach Änderungen sehen", isOn: $syncOnActivate)
            } footer: {
                Text("Höchstens alle fünf Minuten. Beim Start wird immer abgeglichen.")
            }
            Section("Updates") {
                if updater.isAvailable {
                    Toggle("Automatisch nach Updates suchen", isOn: $updater.checksAutomatically)
                    LabeledContent("Version \(Self.version)") {
                        Button("Jetzt suchen …") { updater.checkForUpdates() }
                            .disabled(!updater.canCheck)
                    }
                } else {
                    LabeledContent("Version \(Self.version)") {
                        Text("Dieser Build sucht nicht nach Updates.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct PlaybackSettings: View {
    @Environment(AppModel.self) private var app
    @AppStorage(SettingsKey.crossfade, store: AppProfile.defaults) private var crossfade = false
    @AppStorage(SettingsKey.crossfadeSeconds, store: AppProfile.defaults)
    private var crossfadeSeconds = SettingsKey.defaultCrossfadeSeconds
    @AppStorage(SettingsKey.volumeAdjustment, store: AppProfile.defaults)
    private var volumeAdjustment = VolumeAdjustment.Mode.off.rawValue

    var body: some View {
        Form {
            Section {
                Toggle("Titel überblenden", isOn: $crossfade)
                LabeledContent("Dauer") {
                    HStack {
                        Slider(value: $crossfadeSeconds, in: 1...12, step: 1)
                            .accessibilityLabel("Dauer der Überblendung")
                        Text("\(Int(crossfadeSeconds)) s")
                            .monospacedDigit()
                            .frame(width: 34, alignment: .trailing)
                    }
                }
                .disabled(!crossfade)
            } footer: {
                Text("Aufeinanderfolgende Titel eines Albums werden nie überblendet, sondern ohne Pause gespielt.")
            }
            Section {
                Picker("Lautstärke anpassen", selection: $volumeAdjustment) {
                    Text("Aus").tag(VolumeAdjustment.Mode.off.rawValue)
                    Text("Je Titel").tag(VolumeAdjustment.Mode.track.rawValue)
                    Text("Je Album").tag(VolumeAdjustment.Mode.album.rawValue)
                }
            } footer: {
                Text("Gleicht Unterschiede mit den ReplayGain-Angaben der Dateien aus. „Je Album“ lässt die Unterschiede innerhalb eines Albums bestehen. Titel ohne Angabe bleiben unverändert.")
            }
        }
        .formStyle(.grouped)
        .onChange(of: crossfade) { app.session?.playback.playbackSettingsChanged() }
        .onChange(of: crossfadeSeconds) { app.session?.playback.playbackSettingsChanged() }
        .onChange(of: volumeAdjustment) { app.session?.playback.playbackSettingsChanged() }
    }
}

private struct ServerSettings: View {
    @Environment(AppModel.self) private var app
    @State private var isConfirmingSignOut = false

    var body: some View {
        Form {
            if let account = app.session?.account {
                Section {
                    LabeledContent("Adresse", value: account.baseURL.absoluteString)
                    LabeledContent("Benutzer", value: account.username)
                    LabeledContent("Status", value: status)
                }
                Section {
                    HStack {
                        Button("Jetzt abgleichen") { app.refresh() }
                        Button("Vollständig neu laden") { app.refresh(mode: .full) }
                        Spacer()
                        Button("Abmelden …") { isConfirmingSignOut = true }
                    }
                    .disabled(app.isSynchronizing)
                }
            } else {
                Section {
                    Text("Kein Server eingerichtet. Melde dich im Hauptfenster an.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Vom Server abmelden?", isPresented: $isConfirmingSignOut) {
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

    private var status: String {
        if app.isSynchronizing { return "Gleicht ab …" }
        return switch app.connection {
        case .online: "Verbunden"
        case .offline: "Nicht erreichbar"
        case .unauthorized: "Anmeldung fehlgeschlagen"
        case .unknown: "Verbinde …"
        }
    }
}

private struct StorageSettings: View {
    @Environment(AppModel.self) private var app
    @AppStorage(SettingsKey.coverCacheLimit, store: AppProfile.defaults)
    private var coverCacheLimit = SettingsKey.defaultCoverCacheLimit

    @AppStorage(SettingsKey.prefetchCovers, store: AppProfile.defaults) private var prefetchCovers = true

    @State private var coverBytes: Int?
    @State private var databaseBytes: Int?

    var body: some View {
        Form {
            Section {
                LabeledContent("Mediathek-Datenbank", value: databaseBytes.map(Formats.size) ?? "–")
                LabeledContent("Cover", value: coverBytes.map(Formats.size) ?? "–")
            } footer: {
                Text("Beides sind Kopien vom Server und werden bei Bedarf neu geladen.")
            }
            Section {
                Toggle("Albumcover im Voraus laden", isOn: $prefetchCovers)
                LabeledContent {
                    Button("Jetzt laden") { app.prefetchCovers(manual: true) }
                        .disabled(app.session == nil || app.coverPrefetch != nil)
                } label: {
                    if let progress = app.coverPrefetch {
                        ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1))) {
                            Text("\(progress.done.formatted()) von \(progress.total.formatted()) Albumcovern")
                        }
                    } else {
                        Text("Alle Albumcover")
                    }
                }
            } footer: {
                Text(app.coverPrefetchNote ?? "Nach jedem Abgleich holt NaviTunes die Cover aller Alben, statt erst beim Blättern. So sind Albumraster und Cover Flow sofort vollständig, auch ohne Verbindung.")
            }
            Section {
                Picker("Cover höchstens", selection: $coverCacheLimit) {
                    Text("250 MB").tag(250)
                    Text("500 MB").tag(500)
                    Text("1 GB").tag(1000)
                    Text("2 GB").tag(2000)
                    Text("Unbegrenzt").tag(0)
                }
                Button("Cover-Cache leeren") {
                    Task {
                        await app.session?.covers.removeAll()
                        await measure()
                    }
                }
                .disabled(app.session == nil || coverBytes == 0)
            }
        }
        .formStyle(.grouped)
        .task(id: app.session?.library.location) { await measure() }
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
    }

    private func measure() async {
        guard let session = app.session else {
            coverBytes = nil
            databaseBytes = nil
            return
        }
        coverBytes = await session.covers.diskUsage()
        databaseBytes = session.library.databaseSize()
    }
}
