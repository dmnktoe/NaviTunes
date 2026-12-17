#if os(macOS)
import AppKit
import SwiftUI
import Tokens
import yl33lyMusicCore

struct AboutWindow: View {
    @State private var updater = AppUpdater.shared
    @State private var isRevealed = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var build: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "0"
    }

    var body: some View {
        VStack(spacing: Spacing.l) {
            emblem
                .padding(.top, Spacing.xl)
            VStack(spacing: Spacing.xs) {
                Text(verbatim: "yl33ly Music")
                    .font(.title.weight(.bold))
                Text("Version \(AppProfile.version) (\(build))")
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Text("Your Navidrome library on the Mac, iPhone and iPad.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            links
            VStack(spacing: Spacing.xxs) {
                Link(destination: Self.websiteURL) {
                    Text(verbatim: "httpjpg.com")
                }
                .font(.callout.weight(.medium))
                .foregroundStyle(Palette.accent)
                .pointerStyle(.link)
                Text(verbatim: "© 2026 Domenik Töfflinger · MIT License")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.bottom, Spacing.l)
        }
        .padding(.horizontal, Spacing.xxl)
        .frame(width: Self.width)
        .background(alignment: .top) { glow }
        .onAppear {
            guard !isRevealed else { return }
            if reduceMotion {
                isRevealed = true
            } else {
                withAnimation(.spring(duration: 0.9, bounce: 0.25).delay(0.1)) { isRevealed = true }
            }
        }
    }

    private var emblem: some View {
        ZStack {
            ForEach(BrandMark.layers.indices, id: \.self) { index in
                let layer = BrandMark.layers[index]
                Circle()
                    .stroke(Palette.accent.opacity(layer.opacity * Self.ringOpacity), lineWidth: Stroke.hairline * 2)
                    .frame(width: Self.ringSide * layer.scale, height: Self.ringSide * layer.scale)
                    .scaleEffect(isRevealed ? 1 : Self.hiddenScale)
            }
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: Self.iconSide, height: Self.iconSide)
                .elevation(.artwork)
                .scaleEffect(isRevealed ? 1 : Self.hiddenScale)
                .opacity(isRevealed ? 1 : 0)
        }
        .frame(height: Self.ringSide * BrandMark.layers[1].scale)
        .accessibilityHidden(true)
    }

    private var glow: some View {
        RadialGradient(
            colors: [Palette.accent.opacity(Self.glowOpacity), .clear],
            center: .top,
            startRadius: 0,
            endRadius: Self.glowRadius
        )
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var links: some View {
        HStack(spacing: Spacing.s) {
            Link(destination: AppProfile.releaseNotesURL) {
                Label("What’s New", systemImage: "sparkles")
            }
            Link(destination: Self.repositoryURL) {
                Label("Source Code", systemImage: "chevron.left.forwardslash.chevron.right")
            }
            Button {
                updater.checkForUpdates()
            } label: {
                Label("Check for Updates…", systemImage: "arrow.down.circle")
            }
            .disabled(!updater.canCheck)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.glass)
        .controlSize(.large)
        .help(Text("What’s New, Source Code, Check for Updates…"))
    }

    private static let websiteURL = URL(string: "https://httpjpg.com")!
    private static let repositoryURL = URL(string: "https://github.com/dmnktoe/yl33ly-music-player")!
    private static let width: CGFloat = 320
    private static let iconSide: CGFloat = 112
    private static let ringSide: CGFloat = 260
    private static let ringOpacity = 0.5
    private static let hiddenScale: CGFloat = 0.85
    private static let glowOpacity = 0.28
    private static let glowRadius: CGFloat = 260
}

struct AboutCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About yl33ly Music") { openWindow(id: AboutWindow.id) }
        }
    }
}

extension AboutWindow {
    static let id = "about"
}
#endif
