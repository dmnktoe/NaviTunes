#if os(iOS)
import DesignSystem
import LibraryStore
import NavidromeKit
import SwiftUI
import Tokens
import yl33lyMusicCore

struct AboutScreen: View {
    let session: AppModel.Session

    @State private var server: ServerInfo?
    @State private var isServerUnreachable = false
    @State private var stats = LibraryStats()

    var body: some View {
        List {
            Section {
                AboutHero()
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: Spacing.m, leading: Spacing.l, bottom: Spacing.s, trailing: Spacing.l))
            }

            Section("App") {
                CopyableRow(title: String(localized: "Version"), value: AppProfile.version)
                CopyableRow(title: String(localized: "Build"), value: AppProfile.build)
            }

            Section("Server") {
                CopyableRow(title: String(localized: "Address"), value: address)
                CopyableRow(title: String(localized: "Username"), value: session.account.username)
                serverRows
            }

            Section("Library") {
                statRow("Songs", value: stats.songs.formatted())
                statRow("Albums", value: stats.albums.formatted())
                statRow("Artists", value: stats.artists.formatted())
                statRow("Playlists", value: session.playlists.all.count.formatted())
                statRow("Playing Time", value: Formats.totalDuration(seconds: stats.seconds))
                if stats.bytes > 0 {
                    statRow("Size on Server", value: Formats.size(bytes: stats.bytes))
                }
            }

            Section("Links") {
                ExternalLinkRow(
                    title: String(localized: "Release Notes"), systemImage: "doc.text.fill", color: .gray,
                    destination: AppProfile.releaseNotesURL
                )
                ExternalLinkRow(
                    title: String(localized: "Report a Problem"), systemImage: "ladybug.fill", color: .red,
                    destination: AppProfile.issuesURL
                )
                ExternalLinkRow(
                    title: String(localized: "Source Code"), systemImage: "chevron.left.forwardslash.chevron.right",
                    color: .black, destination: AppProfile.repositoryURL
                )
                ExternalLinkRow(
                    title: "Navidrome", systemImage: "server.rack", color: .indigo,
                    destination: Self.navidromeURL
                )
            }

            Section {
                ForEach(Acknowledgement.all) { acknowledgement in
                    Link(destination: acknowledgement.url) {
                        HStack {
                            VStack(alignment: .leading, spacing: Spacing.xxs) {
                                Text(verbatim: acknowledgement.name)
                                Text(verbatim: "\(acknowledgement.author) · \(acknowledgement.license)")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: Spacing.s)
                            OutboundArrow()
                        }
                    }
                    .tint(.primary)
                }
            } header: {
                Text("Acknowledgements")
            } footer: {
                Text("yl33ly Music is an independent client for Navidrome and other Subsonic servers. It isn’t affiliated with the Navidrome project.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                server = try await session.client.ping()
            } catch {
                isServerUnreachable = true
            }
        }
        .task(id: session.content.revision) {
            stats = LibraryStats(content: session.content)
        }
    }

    @ViewBuilder
    private var serverRows: some View {
        if let server {
            CopyableRow(title: String(localized: "Software"), value: software(server))
            LabeledContent("API Version") { Text(verbatim: server.apiVersion) }
            LabeledContent("OpenSubsonic") { server.isOpenSubsonic ? Text("Yes") : Text("No") }
        } else if isServerUnreachable {
            LabeledContent("Software") { Text("Unavailable") }
        } else {
            LabeledContent("Software") { ProgressView() }
        }
    }

    private func statRow(_ title: LocalizedStringKey, value: String) -> some View {
        LabeledContent(title) {
            Text(verbatim: value)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
    }

    private var address: String {
        let url = session.account.baseURL
        return url.host().map { host in url.port.map { "\(host):\($0)" } ?? host } ?? url.absoluteString
    }

    private func software(_ server: ServerInfo) -> String {
        let name = server.isNavidrome ? "Navidrome" : (server.type?.capitalized ?? "Subsonic")
        return [name, server.serverVersion].compactMap(\.self).joined(separator: " ")
    }

    private static let navidromeURL = URL(string: "https://www.navidrome.org")!
}

private struct LibraryStats {
    var songs = 0
    var albums = 0
    var artists = 0
    var seconds = 0
    var bytes = 0

    init() {}

    init(content: LibraryContent) {
        songs = content.tracks.count
        albums = content.albums.count
        artists = content.browser.artists(genre: nil).count
        for track in content.tracks {
            seconds += track.duration
            bytes += track.size
        }
    }
}

private struct Acknowledgement: Identifiable {
    let name: String
    let author: String
    let license: String
    let url: URL

    var id: String { name }

    static let all = [
        Acknowledgement(
            name: "LNPopupUI", author: "Léo Natan", license: "MIT",
            url: URL(string: "https://github.com/LeoNatan/LNPopupUI")!
        ),
        Acknowledgement(
            name: "MarqueeLabel", author: "Charles Powell", license: "MIT",
            url: URL(string: "https://github.com/cbpowell/MarqueeLabel")!
        ),
    ]
}

private struct AboutHero: View {
    var body: some View {
        VStack(spacing: Spacing.m) {
            Image("BrandIcon")
                .resizable()
                .scaledToFit()
                .frame(width: Self.iconSide, height: Self.iconSide)
                .clipShape(.rect(cornerRadius: Self.iconSide * Self.iconRounding, style: .continuous))
                .elevation(.artwork)
                .accessibilityHidden(true)
            VStack(spacing: Spacing.xxs) {
                Text(verbatim: "yl33ly Music")
                    .font(.title2.weight(.bold))
                Text("Version \(AppProfile.version) (\(AppProfile.build))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Text("Your Navidrome library on iPhone, iPad and Mac.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .accessibilityElement(children: .combine)
    }

    private static let iconSide: CGFloat = 88
    private static let iconRounding: CGFloat = 0.225
}

struct AppSignature: View {
    var body: some View {
        VStack(spacing: Spacing.xs) {
            Image("BrandIcon")
                .resizable()
                .scaledToFit()
                .frame(width: Self.iconSide, height: Self.iconSide)
                .clipShape(.rect(cornerRadius: Self.iconSide * Self.iconRounding, style: .continuous))
                .opacity(Self.iconOpacity)
                .accessibilityHidden(true)
            Text(verbatim: "yl33ly Music \(AppProfile.version) (\(AppProfile.build))")
                .font(.caption)
                .monospacedDigit()
        }
        .foregroundStyle(.tertiary)
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.xl)
        .accessibilityElement(children: .combine)
    }

    private static let iconSide: CGFloat = 32
    private static let iconRounding: CGFloat = 0.225
    private static let iconOpacity = 0.6
}

struct ExternalLinkRow: View {
    let title: String
    let systemImage: String
    let color: Color
    let destination: URL

    var body: some View {
        Link(destination: destination) {
            HStack {
                SettingsRowLabel(title: title, systemImage: systemImage, color: color)
                Spacer(minLength: Spacing.s)
                OutboundArrow()
            }
        }
        .tint(.primary)
    }
}

private struct OutboundArrow: View {
    var body: some View {
        Image(systemName: "arrow.up.forward")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }
}

private struct CopyableRow: View {
    let title: String
    let value: String

    var body: some View {
        LabeledContent {
            Text(verbatim: value)
                .lineLimit(1)
                .truncationMode(.middle)
        } label: {
            Text(verbatim: title)
        }
        .contextMenu {
            Button("Copy", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = value
            }
        }
    }
}
#endif
