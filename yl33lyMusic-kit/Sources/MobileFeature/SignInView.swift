#if os(iOS)
import yl33lyMusicCore
import SwiftUI
import Tokens

struct SignInView: View {
    var onDone: (() -> Void)? = nil

    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var name = ""
    @State private var isConnecting = false
    @State private var error: String?
    @FocusState private var focus: Field?

    private enum Field {
        case address, username, password, name
    }

    private var canConnect: Bool {
        !isConnecting && !address.isEmpty && !username.isEmpty && !password.isEmpty
    }

    private var isAdding: Bool { onDone != nil }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: Spacing.xl) {
                    header
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        fields
                        Label("The password is saved in the keychain.", systemImage: "key.fill")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, Spacing.l)
                        if let message = error ?? (isAdding ? nil : app.launchError) {
                            Label(message, systemImage: "exclamationmark.triangle.fill")
                                .font(.callout)
                                .foregroundStyle(Palette.error)
                                .padding(.horizontal, Spacing.l)
                        }
                    }
                    connectBar
                }
                .padding(.horizontal, Spacing.xl)
                .padding(.top, isAdding ? Spacing.xl : Self.topInset)
                .padding(.bottom, Spacing.xl)
                .frame(maxWidth: Self.contentWidth)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: sizeClass == .regular ? .center : .top)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .background { backdrop }
        .sensoryFeedback(.error, trigger: error) { _, new in new != nil }
        .onSubmit(advance)
        .onAppear(perform: prefill)
    }

    private var header: some View {
        VStack(spacing: Spacing.m) {
            BrandMark(size: isAdding ? Self.sheetMarkSize : Self.markSize)
                .padding(.bottom, Spacing.s)
            Text(isAdding ? "Add a Server" : "Welcome to\n**yl33ly Music**")
                .font(isAdding ? .title.weight(.semibold) : .largeTitle)
                .tracking(-0.4)
                .multilineTextAlignment(.center)
            Text(isAdding ? "Sign in to another Navidrome server. You can switch between servers at any time." : "Sign in to your Navidrome server.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private var fields: some View {
        VStack(spacing: 0) {
            field("server.rack", .address) {
                TextField("Server", text: $address, prompt: Text("music.example.com"))
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.next)
            }
            Divider().padding(.leading, Self.fieldDividerInset)
            field("person.fill", .username) {
                TextField("Username", text: $username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.next)
            }
            Divider().padding(.leading, Self.fieldDividerInset)
            field("lock.fill", .password) {
                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .submitLabel(.next)
            }
            Divider().padding(.leading, Self.fieldDividerInset)
            field("tag.fill", .name) {
                TextField("Name", text: $name, prompt: Text("Name (optional)"))
                    .submitLabel(.go)
            }
        }
        .autocorrectionDisabled()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: Self.fieldRadius, style: .continuous))
        .disabled(isConnecting)
    }

    private func field(_ symbol: String, _ field: Field, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: Spacing.m) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: Self.fieldSymbolWidth)
                .accessibilityHidden(true)
            content()
                .focused($focus, equals: field)
        }
        .padding(.horizontal, Spacing.l)
        .frame(height: Self.fieldHeight)
        .contentShape(.rect)
        .onTapGesture { focus = field }
    }

    private var connectBar: some View {
        Button(action: connect) {
            HStack(spacing: Spacing.s) {
                if isConnecting {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(isConnecting ? "Connecting…" : "Connect")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.extraLarge)
        .fontWeight(.semibold)
        .disabled(!canConnect)
    }

    private var backdrop: some View {
        Color(.systemGroupedBackground)
            .ignoresSafeArea()
    }

    private static let contentWidth: CGFloat = 480
    private static let topInset: CGFloat = 56
    private static let markSize: CGFloat = 112
    private static let sheetMarkSize: CGFloat = 72
    private static let fieldHeight: CGFloat = 54
    private static let fieldRadius: CGFloat = 26
    private static let fieldSymbolWidth: CGFloat = 24
    private static let fieldDividerInset: CGFloat = Spacing.l + fieldSymbolWidth + Spacing.m

    private func advance() {
        switch focus {
        case .address: focus = .username
        case .username: focus = .password
        case .password: focus = .name
        default: connect()
        }
    }

    private func prefill() {
        if isAdding {
            focus = .address
        } else if let account = app.pendingAccount {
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
                    try await app.addAccount(address: address, username: username, password: password, name: name)
                    onDone?()
                } else {
                    try await app.signIn(address: address, username: username, password: password, name: name)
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
