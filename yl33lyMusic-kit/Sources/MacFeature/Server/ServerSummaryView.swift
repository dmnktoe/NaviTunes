#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftData
import SwiftUI
import Tokens

struct ServerSummaryView: View {
    let session: AppModel.Session

    @Environment(AppModel.self) private var app
    @Query private var states: [LibraryState]
    @Query private var playlists: [LibraryPlaylist]
    @Query(Self.newestAlbums) private var recentAlbums: [LibraryAlbum]

    @State private var isConfirmingSignOut = false
    @State private var newPassword = ""
    @State private var isSigningIn = false
    @State private var signInError: String?
    @State private var servers = ServerManagement()
    @State private var name = ""

    private var state: LibraryState? { states.first }

    private static var newestAlbums: FetchDescriptor<LibraryAlbum> {
        var descriptor = FetchDescriptor<LibraryAlbum>(sortBy: [SortDescriptor(\.dateAdded, order: .reverse)])
        descriptor.fetchLimit = mosaicCount
        return descriptor
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xl) {
                hero
                if app.connection == .unauthorized {
                    passwordCard
                }
                librarySection
                syncSection
                accountSection
            }
            .padding(Spacing.xxl)
            .frame(maxWidth: Self.contentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                CapacityBar(formats: state?.formats ?? [])
                    .padding(.horizontal, Spacing.xl)
                    .padding(.vertical, Spacing.m)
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

    private var title: String { app.accountList.title(for: session.account) }

    // MARK: - Hero

    private var hero: some View {
        HStack(alignment: .center, spacing: Spacing.xl) {
            Image(systemName: "server.rack")
                .font(.system(size: Self.heroSymbolSize, weight: .light))
                .foregroundStyle(.white)
                .frame(width: Self.heroTileSize, height: Self.heroTileSize)
                .glassEffect(.regular.tint(.white.opacity(0.08)), in: .rect(cornerRadius: Self.heroTileRadius))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Spacing.s) {
                TextField("Name", text: $name, prompt: Text(verbatim: session.account.displayName).foregroundStyle(.white))
                    .textFieldStyle(.plain)
                    .font(.system(size: Self.titleSize, weight: .bold))
                    .tracking(-0.4)
                    .help("Rename this server")
                Text(verbatim: "\(session.account.username) · \(Self.address(session.account.baseURL))")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(Emphasis.secondaryOnArtwork))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                HStack(spacing: Spacing.s) {
                    statusPill
                    if let version = state?.serverVersion {
                        pill {
                            Label {
                                Text(verbatim: "Navidrome \(version)")
                            } icon: {
                                Image(systemName: "shippingbox.fill")
                            }
                        }
                    }
                }
                .padding(.top, Spacing.xs)
            }
            Spacer(minLength: 0)
        }
        .padding(Spacing.xl)
        .frame(maxWidth: .infinity, minHeight: Self.heroHeight, alignment: .leading)
        .background { HeroBackdrop(albums: recentAlbums.map(\.coverArt), covers: session.covers) }
        .clipShape(.rect(cornerRadius: Self.cardRadius, style: .continuous))
        .overlay(alignment: .topTrailing) {
            Menu {
                ServerMenuItems(management: servers)
            } label: {
                Label("Servers", systemImage: "server.rack")
            }
            .menuStyle(.button)
            .buttonStyle(.glass)
            .fixedSize()
            .padding(Spacing.l)
            .help("Switch to another server, add one or remove one")
        }
        .environment(\.colorScheme, .dark)
        .elevation(.artwork)
    }

    private static func address(_ url: URL) -> String {
        guard let host = url.host() else { return url.absoluteString }
        return url.port.map { "\(host):\($0)" } ?? host
    }

    private var statusPill: some View {
        let status = connectionStatus
        let color = app.connection.statusColor
        return pill {
            HStack(spacing: Spacing.xs + Spacing.xxs) {
                Circle()
                    .fill(color)
                    .frame(width: Self.statusDotSize, height: Self.statusDotSize)
                    .shadow(color: color.opacity(0.8), radius: 4)
                Text(status.title)
            }
        }
        .help(status.detail ?? "")
    }

    private var connectionStatus: (title: String, detail: String?) {
        switch app.connection {
        case .online: (String(localized: "Connected"), nil)
        case .offline(let reason): (String(localized: "Unreachable"), reason)
        case .unauthorized: (String(localized: "Sign-in failed"), nil)
        case .unknown: (String(localized: "Connecting…"), nil)
        }
    }

    private func pill(@ViewBuilder content: () -> some View) -> some View {
        content()
            .font(.callout.weight(.medium))
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.xs + Spacing.xxs)
            .glassEffect(.regular, in: .capsule)
    }

    // MARK: - Renew password

    private var passwordCard: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Label("Sign In Again", systemImage: "key.fill")
                .font(.headline)
                .foregroundStyle(Palette.error)
            Text("The server rejected the saved password. Enter your current password.")
                .foregroundStyle(.secondary)
            HStack(spacing: Spacing.s) {
                SecureField("Password", text: $newPassword)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: Self.passwordWidth)
                    .onSubmit(signInAgain)
                Button("Sign In", action: signInAgain)
                    .buttonStyle(.glassProminent)
                    .disabled(newPassword.isEmpty || isSigningIn)
                if isSigningIn { ProgressView().controlSize(.small) }
            }
            if let signInError {
                Text(signInError).foregroundStyle(Palette.error).font(.callout)
            }
        }
        .card(tint: Palette.error)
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

    // MARK: - Library

    private var librarySection: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            sectionTitle("Library", detail: libraryDetail)
            HStack(spacing: Spacing.m) {
                figure(state?.trackCount, "Songs", symbol: "music.note", tint: .pink)
                figure(state?.albumCount, "Albums", symbol: "square.stack.fill", tint: .orange)
                figure(state?.artistCount, "Artists", symbol: "music.mic", tint: .purple)
                figure(playlists.count, "Playlists", symbol: "music.note.list", tint: .blue)
            }
        }
    }

    private var libraryDetail: String? {
        guard let state, state.trackCount > 0 else { return nil }
        return [Formats.totalDuration(seconds: state.totalDuration), Formats.size(bytes: state.totalSize)]
            .joined(separator: " · ")
    }

    private func figure(_ value: Int?, _ label: LocalizedStringKey, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Image(systemName: symbol)
                .font(.system(size: Self.figureSymbolSize, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: Self.figureBadgeSize, height: Self.figureBadgeSize)
                .background(tint.gradient, in: .rect(cornerRadius: Radius.thumbnail + Spacing.xxs, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(value.map { $0.formatted() } ?? "–")
                    .font(.system(size: Self.figureSize, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(label)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }

    // MARK: - Sync

    private var syncSection: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            sectionTitle("Sync", detail: nil)
            VStack(alignment: .leading, spacing: Spacing.l) {
                HStack(spacing: Spacing.l) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: Self.figureSymbolSize, weight: .semibold))
                        .foregroundStyle(.white)
                        .symbolEffect(.rotate, isActive: app.isSynchronizing)
                        .frame(width: Self.figureBadgeSize, height: Self.figureBadgeSize)
                        .background(Palette.accent.gradient, in: .circle)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        timestamp("Last synced", state?.lastSync, fallback: String(localized: "Never"))
                        timestamp("Last server scan", state?.lastScan, fallback: String(localized: "Unknown"))
                    }
                    Spacer(minLength: Spacing.l)
                    Button("Reload Entire Library") { app.refresh(mode: .full) }
                        .buttonStyle(.bordered)
                        .help("Downloads the entire library again, including ratings and play counts from other devices")
                    Button("Sync Now") { app.refresh() }
                        .buttonStyle(.glassProminent)
                        .help("Downloads changes if the server has scanned since the last sync")
                }
                .controlSize(.large)
                .disabled(app.isSynchronizing)

                if let progress = app.syncProgress {
                    HStack(spacing: Spacing.s) {
                        ProgressView().controlSize(.small)
                        Text(progress.label).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .font(.callout)
                } else if let error = app.syncError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Palette.error)
                        .font(.callout)
                }
                if let warning = app.credentialWarning {
                    Label(warning, systemImage: "key.slash")
                        .foregroundStyle(Palette.warning)
                        .font(.callout)
                }
            }
            .card()
        }
    }

    private func timestamp(_ label: LocalizedStringKey, _ date: Date?, fallback: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xs + Spacing.xxs) {
            Text(label).foregroundStyle(.secondary)
            Text(date.map(Self.relative) ?? fallback)
                .fontWeight(.medium)
                .help(date?.formatted(date: .complete, time: .shortened) ?? "")
        }
    }

    private static func relative(_ date: Date) -> String {
        abs(date.timeIntervalSinceNow) < 60
            ? String(localized: "Just now")
            : date.formatted(.relative(presentation: .named))
    }

    // MARK: - Account

    private var accountSection: some View {
        HStack(spacing: Spacing.m) {
            Image(systemName: "key.fill")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("The password is stored in the keychain.")
                .foregroundStyle(.secondary)
            Spacer(minLength: Spacing.l)
            Button("Sign Out…") { isConfirmingSignOut = true }
                .buttonStyle(.borderless)
                .foregroundStyle(.red)
                .disabled(app.isSynchronizing)
        }
        .font(.callout)
        .padding(.horizontal, Spacing.xs)
    }

    private func sectionTitle(_ title: LocalizedStringKey, detail: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3.weight(.semibold))
            Spacer(minLength: Spacing.m)
            if let detail {
                Text(verbatim: detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, Spacing.xs)
    }

    private static let contentWidth: CGFloat = 860
    private static let mosaicCount = 12
    private static let heroHeight: CGFloat = 200
    private static let heroTileSize: CGFloat = 112
    private static let heroTileRadius: CGFloat = 26
    private static let heroSymbolSize: CGFloat = 46
    private static let titleSize: CGFloat = 30
    private static let statusDotSize: CGFloat = 8
    private static let cardRadius: CGFloat = 22
    private static let figureBadgeSize: CGFloat = 34
    private static let figureSymbolSize: CGFloat = 16
    private static let figureSize: CGFloat = 30
    private static let passwordWidth: CGFloat = 260
}

private struct HeroBackdrop: View {
    let albums: [String?]
    let covers: CoverArtCache

    var body: some View {
        GeometryReader { proxy in
            let columns = Self.columns
            let side = proxy.size.width / CGFloat(columns)
            ZStack {
                LinearGradient(colors: [Palette.accent.opacity(0.9), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                VStack(spacing: 0) {
                    ForEach(Array(stride(from: 0, to: albums.count, by: columns)), id: \.self) { start in
                        HStack(spacing: 0) {
                            ForEach(start..<min(start + columns, albums.count), id: \.self) { index in
                                CoverView(id: albums[index], size: .grid, covers: covers)
                                    .frame(width: side, height: side)
                            }
                        }
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .center)
                .compositingGroup()
                .blur(radius: Self.blur, opaque: true)
                .saturation(Self.saturation)
                LinearGradient(
                    colors: [.black.opacity(0.25), .black.opacity(0.65)],
                    startPoint: .top, endPoint: .bottom
                )
                LinearGradient(
                    colors: [.black.opacity(0.35), .clear],
                    startPoint: .leading, endPoint: .trailing
                )
            }
        }
        .accessibilityHidden(true)
    }

    private static let columns = 6
    private static let blur: CGFloat = 36
    private static let saturation = 1.4
}

private struct Card: ViewModifier {
    var tint: Color?

    func body(content: Content) -> some View {
        content
            .padding(Spacing.l + Spacing.xxs)
            .background {
                RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                    .fill(.background.secondary)
                    .overlay {
                        if let tint {
                            RoundedRectangle(cornerRadius: Self.radius, style: .continuous).fill(tint.opacity(0.08))
                        }
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                            .strokeBorder((tint ?? .primary).opacity(tint == nil ? 0.08 : 0.35), lineWidth: 1)
                    }
            }
            .elevation(.tile)
    }

    private static let radius: CGFloat = 18
}

private extension View {
    func card(tint: Color? = nil) -> some View {
        modifier(Card(tint: tint))
    }
}
#endif
