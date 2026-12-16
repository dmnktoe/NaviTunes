import SwiftUI

/// Erste Einrichtung: Server-Adresse und Zugangsdaten. Das Passwort landet im Schlüsselbund.
struct ServerSetupView: View {
    @Environment(AppModel.self) private var app

    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var isConnecting = false
    @State private var error: String?
    @FocusState private var focus: Field?

    private enum Field {
        case address, username, password
    }

    private var canConnect: Bool {
        !isConnecting && !address.isEmpty && !username.isEmpty && !password.isEmpty
    }

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "music.note.house.fill")
                .font(.system(size: 56))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text("Willkommen bei NaviTunes")
                    .font(.title.weight(.semibold))
                Text("Melde dich bei deinem Navidrome-Server an.")
                    .foregroundStyle(.secondary)
            }

            Form {
                TextField("Server", text: $address, prompt: Text("musik.example.com"))
                    .focused($focus, equals: .address)
                    .textContentType(.URL)
                    .autocorrectionDisabled()
                TextField("Benutzer", text: $username)
                    .focused($focus, equals: .username)
                    .textContentType(.username)
                    .autocorrectionDisabled()
                SecureField("Passwort", text: $password)
                    .focused($focus, equals: .password)
                    .textContentType(.password)
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(width: 420)
            .fixedSize(horizontal: false, vertical: true)
            .onSubmit(connect)
            .disabled(isConnecting)

            if let message = error ?? app.launchError {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }

            HStack(spacing: 10) {
                if isConnecting {
                    ProgressView().controlSize(.small)
                }
                Button(isConnecting ? "Verbinde …" : "Verbinden", action: connect)
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
                    .disabled(!canConnect)
            }

            Text("Das Passwort wird im Schlüsselbund gesichert.")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear(perform: prefill)
    }

    private func prefill() {
        if let account = app.pendingAccount {
            // Konto bekannt, Passwort fehlt (z. B. Schlüsselbund-Zugriff abgelehnt).
            address = account.baseURL.absoluteString
            username = account.username
            focus = .password
        } else if let prefill = AppProfile.prefill {
            address = prefill.address
            username = prefill.username
            password = prefill.password
        } else {
            focus = .address
        }
    }

    private func connect() {
        guard canConnect else { return }
        isConnecting = true
        error = nil
        Task {
            do {
                try await app.signIn(address: address, username: username, password: password)
            } catch is CancellationError {
            } catch {
                self.error = error.localizedDescription
            }
            isConnecting = false
        }
    }
}
