#if os(iOS)
import NaviTunesCore
import SwiftUI

/// First-time setup: server address and credentials. The password goes into the keychain.
///
/// With `onDone` it adds another server instead (in a sheet): the open one stays in the list, and
/// `onDone` runs after connecting.
struct SignInView: View {
    var onDone: (() -> Void)? = nil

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
                    Text(isAdding ? "Add a Server" : "Welcome to NaviTunes")
                        .font(.title2.weight(.semibold))
                    Text(isAdding ? "Sign in to another Navidrome server. You can switch between servers at any time." : "Sign in to your Navidrome server.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .listRowBackground(Color.clear)
            }

            Section {
                TextField("Server", text: $address, prompt: Text("music.example.com"))
                    .focused($focus, equals: .address)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                TextField("Username", text: $username)
                    .focused($focus, equals: .username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                SecureField("Password", text: $password)
                    .focused($focus, equals: .password)
                    .textContentType(.password)
                    .submitLabel(.go)
            } footer: {
                Text("The password is saved in the keychain.")
            }
            .disabled(isConnecting)

            if let message = error ?? (isAdding ? nil : app.launchError) {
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
                        Text(isConnecting ? "Connecting…" : "Connect")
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

    private var isAdding: Bool { onDone != nil }

    private func advance() {
        switch focus {
        case .address: focus = .username
        case .username: focus = .password
        default: connect()
        }
    }

    private func prefill() {
        if isAdding {
            focus = .address
        } else if let account = app.pendingAccount {
            // Account known, password missing (e.g. after restoring the device).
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
                if isAdding {
                    try await app.addAccount(address: address, username: username, password: password)
                    onDone?()
                } else {
                    try await app.signIn(address: address, username: username, password: password)
                }
            } catch is CancellationError {
                // Cancelled: not an error.
            } catch {
                self.error = error.localizedDescription
            }
            isConnecting = false
        }
    }
}
#endif
