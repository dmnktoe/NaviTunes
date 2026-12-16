#if os(macOS)
import NaviTunesCore
import SwiftUI

/// What a server menu has asked for: the sheet to add a server, or the question before removing one.
/// The view that shows the menu keeps it; `serverManagement(_:)` presents both.
@Observable
final class ServerManagement {
    var isAdding = false
    var removing: Account?
}

/// Switching, adding and removing servers: in the context menu of the sidebar's server item, on the
/// server page and in Settings.
struct ServerMenuItems: View {
    let management: ServerManagement

    @Environment(AppModel.self) private var app

    var body: some View {
        ForEach(app.accounts, id: \.self) { account in
            Toggle(app.accountList.title(for: account), isOn: activeBinding(for: account))
        }
        Divider()
        Button("Add Server…") { management.isAdding = true }
        Menu("Remove Server") {
            ForEach(app.accounts, id: \.self) { account in
                Button(app.accountList.title(for: account)) { management.removing = account }
            }
        }
        .disabled(app.accounts.isEmpty)
    }

    private func activeBinding(for account: Account) -> Binding<Bool> {
        Binding(
            get: { app.activeAccount == account },
            set: { isOn in
                guard isOn else { return }
                Task { await app.switchTo(account) }
            }
        )
    }
}

/// A list of the servers for Settings: the open one has a checkmark, the others can be opened.
struct ServerListSection: View {
    let management: ServerManagement

    @Environment(AppModel.self) private var app

    var body: some View {
        Section("Servers") {
            ForEach(app.accounts, id: \.self) { account in
                ServerListRow(account: account, management: management)
            }
            HStack {
                Spacer()
                Button("Add Server…") { management.isAdding = true }
            }
        }
    }
}

private struct ServerListRow: View {
    let account: Account
    let management: ServerManagement

    @Environment(AppModel.self) private var app

    private var isActive: Bool { app.activeAccount == account }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark")
                .foregroundStyle(.tint)
                .opacity(isActive ? 1 : 0)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: app.accountList.title(for: account))
                Text(verbatim: account.baseURL.absoluteString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
            if !isActive {
                Button("Switch") { Task { await app.switchTo(account) } }
            }
            Button("Remove…") { management.removing = account }
        }
        .accessibilityValue(isActive ? String(localized: "Current server") : "")
    }
}

/// Presents what the server menus ask for: the sheet to add a server and the question before removing one.
private struct ServerManagementPresenter: ViewModifier {
    let management: ServerManagement

    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        @Bindable var state = management
        content
            .sheet(isPresented: $state.isAdding) {
                ServerSetupView(onDone: { management.isAdding = false })
                    .frame(width: 520)
            }
            .confirmationDialog(
                "Remove the server “\(removingTitle)”?",
                isPresented: Binding(get: { management.removing != nil }, set: { if !$0 { management.removing = nil } }),
                presenting: management.removing
            ) { account in
                Button("Remove") {
                    Task { await app.remove(account, deletingData: false) }
                }
                Button("Remove and Delete Local Data", role: .destructive) {
                    Task { await app.remove(account, deletingData: true) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("The password is removed from the keychain. The music on the server is not affected.")
            }
    }

    private var removingTitle: String {
        management.removing.map { app.accountList.title(for: $0) } ?? ""
    }
}

extension View {
    /// Presents the sheet and the question the server menus ask for.
    func serverManagement(_ management: ServerManagement) -> some View {
        modifier(ServerManagementPresenter(management: management))
    }
}
#endif
