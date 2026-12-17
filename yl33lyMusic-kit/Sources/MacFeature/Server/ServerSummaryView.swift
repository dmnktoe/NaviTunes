#if os(macOS)
import LibraryStore
import yl33lyMusicCore
import SwiftData
import SwiftUI

struct ServerSummaryView: View {
    let session: AppModel.Session

    @Environment(AppModel.self) private var app
    @Query private var states: [LibraryState]
    @Query private var playlists: [LibraryPlaylist]

    @State private var isConfirmingSignOut = false
    @State private var newPassword = ""
    @State private var isSigningIn = false
    @State private var signInError: String?
    @State private var servers = ServerManagement()
    @State private var name = ""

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
        .serverManagement(servers)
        .onChange(of: session.account, initial: true) {
            name = app.accountList.names[session.account] ?? ""
        }
        .onChange(of: name) { app.rename(session.account, to: name) }
        .confirmationDialog("Sign out of \(title)?", isPresented: $isConfirmingSignOut) {
            Button("Sign Out") {
                Task { await app.signOut(deletingData: false) }
            }
            Button("Sign Out and Delete Local Data", role: .destructive) {
                Task { await app.signOut(deletingData: true) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The password is removed from the keychain. The music on the server is not affected.")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 20) {
            Image(systemName: "server.rack")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
                .frame(width: 96, height: 96)
                .background(.quaternary, in: .rect(cornerRadius: 18))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: title)
                    .font(.title2.weight(.semibold))
                    .textSelection(.enabled)
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
                    GridRow {
                        Text("Name").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                        TextField("Name", text: $name, prompt: Text(verbatim: session.account.displayName))
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 260)
                    }
                    row("Address", session.account.baseURL.absoluteString)
                    row("Username", session.account.username)
                    row("Software", state?.serverVersion.map { "Navidrome \($0)" } ?? "–")
                    GridRow {
                        Text("Status").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                        connectionLabel
                    }
                }
                .font(.callout)
            }
            Spacer(minLength: 0)
            Menu("Servers") {
                ServerMenuItems(management: servers)
            }
            .fixedSize()
            .help("Switch to another server, add one or remove one")
        }
    }

    private var title: String { app.accountList.title(for: session.account) }

    private func row(_ label: LocalizedStringKey, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            Text(value).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
        }
    }

    @ViewBuilder
    private var connectionLabel: some View {
        switch app.connection {
        case .online:
            Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .offline(let reason):
            Label("Unreachable", systemImage: "wifi.slash").foregroundStyle(.orange).help(reason)
        case .unauthorized:
            Label("Sign-in failed", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .unknown:
            Label("Connecting…", systemImage: "ellipsis.circle").foregroundStyle(.secondary)
        }
    }

    // MARK: - Renew password

    private var passwordBox: some View {
        GroupBox("Sign-In") {
            VStack(alignment: .leading, spacing: 10) {
                Text("The server rejected the saved password. Enter your current password.")
                    .foregroundStyle(.secondary)
                HStack {
                    SecureField("Password", text: $newPassword)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                        .onSubmit(signInAgain)
                    Button("Sign In", action: signInAgain)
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

    // MARK: - Sync

    private var syncBox: some View {
        GroupBox("Sync") {
            VStack(alignment: .leading, spacing: 12) {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
                    row("Last synced", state?.lastSync.map(Self.relative) ?? String(localized: "Never"))
                    row("Last server scan", state?.lastScan.map(Self.relative) ?? String(localized: "Unknown"))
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
                    Button("Sync Now") { app.refresh() }
                        .help("Downloads changes if the server has scanned since the last sync")
                    Button("Reload Entire Library") { app.refresh(mode: .full) }
                        .help("Downloads the entire library again, including ratings and play counts from other devices")
                    Spacer()
                    Button("Sign Out…") { isConfirmingSignOut = true }
                }
                .disabled(app.isSynchronizing)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
    }

    private static func relative(_ date: Date) -> String {
        abs(date.timeIntervalSinceNow) < 60
            ? String(localized: "Just now")
            : date.formatted(.relative(presentation: .named)) + " (" + date.formatted(date: .abbreviated, time: .shortened) + ")"
    }

    // MARK: - Library

    private var libraryBox: some View {
        GroupBox("Library") {
            HStack(spacing: 0) {
                figure(state?.trackCount, "Songs")
                Divider()
                figure(state?.albumCount, "Albums")
                Divider()
                figure(state?.artistCount, "Artists")
                Divider()
                figure(playlists.count, "Playlists")
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
    }

    private func figure(_ value: Int?, _ label: LocalizedStringKey) -> some View {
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
#endif

