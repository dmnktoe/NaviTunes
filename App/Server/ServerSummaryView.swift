import LibraryStore
import SwiftData
import SwiftUI

/// Übersicht des Servers, angelehnt an die Geräte-Übersicht von iTunes:
/// oben Angaben und Abgleich, unten die Belegung nach Dateiformat.
struct ServerSummaryView: View {
    let session: AppModel.Session

    @Environment(AppModel.self) private var app
    @Query private var states: [LibraryState]
    @Query private var playlists: [LibraryPlaylist]

    @State private var isConfirmingSignOut = false
    @State private var newPassword = ""
    @State private var isSigningIn = false
    @State private var signInError: String?

    private var state: LibraryState? { states.first }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if app.connection == .unauthorized {
                    passwordBox
                }
                syncBox
                libraryBox
            }
            .padding(24)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                CapacityBar(formats: state?.formats ?? [])
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
            }
            .background(.bar)
        }
        .confirmationDialog("Von \(session.account.displayName) abmelden?", isPresented: $isConfirmingSignOut) {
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

    // MARK: - Kopf

    private var header: some View {
        HStack(alignment: .top, spacing: 20) {
            Image(systemName: "server.rack")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
                .frame(width: 96, height: 96)
                .background(.quaternary, in: .rect(cornerRadius: 18))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 10) {
                Text(session.account.displayName)
                    .font(.title2.weight(.semibold))
                    .textSelection(.enabled)
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
                    row("Adresse", session.account.baseURL.absoluteString)
                    row("Benutzer", session.account.username)
                    row("Software", state?.serverVersion.map { "Navidrome \($0)" } ?? "–")
                    GridRow {
                        Text("Status").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                        connectionLabel
                    }
                }
                .font(.callout)
            }
            Spacer(minLength: 0)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            Text(value).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
        }
    }

    @ViewBuilder
    private var connectionLabel: some View {
        switch app.connection {
        case .online:
            Label("Verbunden", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .offline(let reason):
            Label("Nicht erreichbar", systemImage: "wifi.slash").foregroundStyle(.orange).help(reason)
        case .unauthorized:
            Label("Anmeldung fehlgeschlagen", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .unknown:
            Label("Verbinde …", systemImage: "ellipsis.circle").foregroundStyle(.secondary)
        }
    }

    // MARK: - Passwort erneuern

    private var passwordBox: some View {
        GroupBox("Anmeldung") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Der Server hat das gespeicherte Passwort abgelehnt. Gib das aktuelle Passwort ein.")
                    .foregroundStyle(.secondary)
                HStack {
                    SecureField("Passwort", text: $newPassword)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                        .onSubmit(signInAgain)
                    Button("Anmelden", action: signInAgain)
                        .disabled(newPassword.isEmpty || isSigningIn)
                    if isSigningIn { ProgressView().controlSize(.small) }
                }
                if let signInError {
                    Text(signInError).foregroundStyle(.red).font(.callout)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
    }

    private func signInAgain() {
        guard !newPassword.isEmpty, !isSigningIn else { return }
        isSigningIn = true
        signInError = nil
        Task {
            do {
                try await app.updatePassword(newPassword)
                newPassword = ""
            } catch {
                signInError = error.localizedDescription
            }
            isSigningIn = false
        }
    }

    // MARK: - Abgleich

    private var syncBox: some View {
        GroupBox("Abgleich") {
            VStack(alignment: .leading, spacing: 12) {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
                    row("Zuletzt abgeglichen", state?.lastSync.map(Self.relative) ?? "Noch nie")
                    row("Letzter Scan des Servers", state?.lastScan.map(Self.relative) ?? "Unbekannt")
                }
                .font(.callout)

                if let progress = app.syncProgress {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(progress.label).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .font(.callout)
                } else if let error = app.syncError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.callout)
                }
                if let warning = app.credentialWarning {
                    Label(warning, systemImage: "key.slash")
                        .foregroundStyle(.orange)
                        .font(.callout)
                }

                HStack {
                    Button("Jetzt abgleichen") { app.refresh() }
                        .help("Lädt Änderungen, wenn der Server seit dem letzten Mal gescannt hat")
                    Button("Vollständig neu laden") { app.refresh(mode: .full) }
                        .help("Lädt die ganze Mediathek neu, auch Bewertungen und Zähler anderer Geräte")
                    Spacer()
                    Button("Abmelden …") { isConfirmingSignOut = true }
                }
                .disabled(app.isSynchronizing)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
    }

    private static func relative(_ date: Date) -> String {
        abs(date.timeIntervalSinceNow) < 60
            ? "Gerade eben"
            : date.formatted(.relative(presentation: .named)) + " (" + date.formatted(date: .abbreviated, time: .shortened) + ")"
    }

    // MARK: - Mediathek

    private var libraryBox: some View {
        GroupBox("Mediathek") {
            HStack(spacing: 0) {
                figure(state?.trackCount, "Titel")
                Divider()
                figure(state?.albumCount, "Alben")
                Divider()
                figure(state?.artistCount, "Interpreten")
                Divider()
                figure(playlists.count, "Wiedergabelisten")
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
    }

    private func figure(_ value: Int?, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value.map { $0.formatted() } ?? "–")
                .font(.title2.weight(.medium))
                .monospacedDigit()
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
