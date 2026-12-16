import SwiftUI

/// Erste Einrichtung: Server-Adresse und Zugangsdaten. Das Passwort landet im Schlüsselbund.
struct SignInView: View {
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
        Form {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "opticaldisc.fill")
                        .font(.system(size: 52))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text("Willkommen bei NaviTunes")
                        .font(.title2.weight(.semibold))
                    Text("Melde dich bei deinem Navidrome-Server an.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .listRowBackground(Color.clear)
            }

            Section {
                TextField("Server", text: $address, prompt: Text("musik.example.com"))
                    .focused($focus, equals: .address)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                TextField("Benutzer", text: $username)
                    .focused($focus, equals: .username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                SecureField("Passwort", text: $password)
                    .focused($focus, equals: .password)
                    .textContentType(.password)
                    .submitLabel(.go)
            } footer: {
                Text("Das Passwort wird im Schlüsselbund gesichert.")
            }
            .disabled(isConnecting)

            if let message = error ?? app.launchError {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }

            Section {
                Button(action: connect) {
                    HStack {
                        Spacer()
                        if isConnecting { ProgressView().padding(.trailing, 6) }
                        Text(isConnecting ? "Verbinde …" : "Verbinden")
                            .fontWeight(.semibold)
                        Spacer()
                    }
                }
                .disabled(!canConnect)
            }
        }
        .onSubmit(advance)
        .onAppear(perform: prefill)
    }

    private func advance() {
        switch focus {
        case .address: focus = .username
        case .username: focus = .password
        default: connect()
        }
    }

    private func prefill() {
        if let account = app.pendingAccount {
            // Konto bekannt, Passwort fehlt (z. B. nach dem Wiederherstellen des Geräts).
            address = account.baseURL.absoluteString
            username = account.username
            focus = .password
        } else if let prefill = AppProfile.prefill {
            address = prefill.address
            username = prefill.username
            password = prefill.password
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
                // Abgebrochen: kein Fehler.
            } catch {
                self.error = error.localizedDescription
            }
            isConnecting = false
        }
    }
}
