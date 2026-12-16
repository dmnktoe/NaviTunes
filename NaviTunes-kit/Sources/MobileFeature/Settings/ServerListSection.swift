#if os(iOS)
import NaviTunesCore
import SwiftUI

/// What the server list has asked for: the sheet to add a server, or the question before removing one.
/// The screen that shows the list keeps it; `serverManagement(_:)` presents both.
@Observable
final class ServerManagement {
    var isAdding = false
    var removing: Account?
}

/// The servers in Settings: the open one has a checkmark, a tap opens another, swiping removes one.
struct ServerListSection: View {
    let management: ServerManagement

    @Environment(AppModel.self) private var app

    var body: some View {
        Section {
            ForEach(app.accounts, id: \.self) { account in
                ServerListRow(account: account)
            }
            .onDelete(perform: remove)
            Button("Add Server") { management.isAdding = true }
        } header: {
            Text("Servers")
        } footer: {
            Text("Each server keeps its own library, downloads and covers on this device.")
        }
    }

    private func remove(_ offsets: IndexSet) {
        let accounts = app.accounts
        guard let index = offsets.first, accounts.indices.contains(index) else { return }
        management.removing = accounts[index]
    }
}

private struct ServerListRow: View {
    let account: Account

    @Environment(AppModel.self) private var app

    private var isActive: Bool { app.activeAccount == account }

    var body: some View {
        Button {
            guard !isActive else { return }
            Task { await app.switchTo(account) }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: app.accountList.title(for: account))
                        .foregroundStyle(.primary)
                    Text(verbatim: account.baseURL.absoluteString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
                if isActive {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

/// Presents what the server list asks for: the sheet to add a server and the question before removing one.
private struct ServerManagementPresenter: ViewModifier {
    let management: ServerManagement

    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        @Bindable var state = management
        content
            .sheet(isPresented: $state.isAdding) {
                AddServerSheet { management.isAdding = false }
            }
            .confirmationDialog(
                "Remove the server “\(removingTitle)”?",
                isPresented: Binding(get: { management.removing != nil }, set: { if !$0 { management.removing = nil } }),
                titleVisibility: .visible,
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
                Text("The password is removed from the keychain. The music on the server isn’t affected.")
            }
    }

    private var removingTitle: String {
        management.removing.map { app.accountList.title(for: $0) } ?? ""
    }
}

/// The sign-in form in a sheet, for one more server.
private struct AddServerSheet: View {
    let onDone: () -> Void

    var body: some View {
        NavigationStack {
            SignInView(onDone: onDone)
                .navigationTitle("Add Server")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", action: onDone)
                    }
                }
        }
    }
}

extension View {
    /// Presents the sheet and the question the server list asks for.
    func serverManagement(_ management: ServerManagement) -> some View {
        modifier(ServerManagementPresenter(management: management))
    }
}
#endif
