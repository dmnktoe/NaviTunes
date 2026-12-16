#if os(macOS)
import NaviTunesCore
import SwiftUI

/// First setup: server address and credentials. The password goes into the keychain.
///
/// With `onDone` it adds another server instead (in a sheet): the open one stays in the list, and
/// `onDone` runs after connecting or cancelling.
struct ServerSetupView: View {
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
        VStack(spacing: 20) {
            Image(systemName: "music.note.house.fill")
                .font(.system(size: 56))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)

            heading

            Form {
                TextField("Server", text: $address, prompt: Text("music.example.com"))
                    .focused($focus, equals: .address)
                    .textContentType(.URL)
                    .autocorrectionDisabled()
                TextField("Username", text: $username)
                    .focused($focus, equals: .username)
                    .textContentType(.username)
                    .autocorrectionDisabled()
                SecureField("Password", text: $password)
                    .focused($focus, equals: .password)
                    .textContentType(.password)
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(width: 420)
            .fixedSize(horizontal: false, vertical: true)
            .onSubmit(connect)
            .disabled(isConnecting)

            if let message = error ?? (isAdding ? nil : app.launchError) {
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
                if let onDone {
                    Button("Cancel", action: onDone)
                        .keyboardShortcut(.cancelAction)
                        .controlSize(.large)
                }
                Button(isConnecting ? String(localized: "Connecting…") : String(localized: "Connect"), action: connect)
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
                    .disabled(!canConnect)
            }

            Text("Your password is stored in the keychain.")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear(perform: prefill)
    }

    private var isAdding: Bool { onDone != nil }

    @ViewBuilder
    private var heading: some View {
        VStack(spacing: 6) {
            if isAdding {
                Text("Add a Server")
                    .font(.title.weight(.semibold))
                Text("Sign in to another Navidrome server. You can switch between servers at any time.")
                    .foregroundStyle(.secondary)
            } else {
                Text("Welcome to NaviTunes")
                    .font(.title.weight(.semibold))
                Text("Sign in to your Navidrome server.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func prefill() {
        if isAdding {
            focus = .address
        } else if let account = app.pendingAccount {
            // Account known, password missing (for example, keychain access was denied).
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
                if isAdding {
                    try await app.addAccount(address: address, username: username, password: password)
                    onDone?()
                } else {
                    try await app.signIn(address: address, username: username, password: password)
                }
            } catch is CancellationError {
            } catch {
                self.error = error.localizedDescription
            }
            isConnecting = false
        }
    }
}
#endif
