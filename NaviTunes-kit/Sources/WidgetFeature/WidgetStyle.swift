#if os(iOS)
import NowPlayingShare
import SwiftUI
import Tokens
import UIKit
import WidgetKit

extension Color {
    init(_ tint: WidgetTint) {
        self.init(red: tint.red, green: tint.green, blue: tint.blue)
    }
}

extension WidgetTint {
    var backgroundGradient: LinearGradient {
        let base = legible
        return LinearGradient(
            colors: [Color(base.brightened(by: Self.gradientLift)), Color(base.brightened(by: Self.gradientDrop))],
            startPoint: .top, endPoint: .bottom
        )
    }

    static var brandGradient: LinearGradient {
        LinearGradient(colors: [Color(brandTop), Color(brandBottom)], startPoint: .top, endPoint: .bottom)
    }
}

struct WidgetBackground: View {
    let tint: WidgetTint?

    var body: some View {
        if let tint {
            tint.backgroundGradient
        } else {
            WidgetTint.brandGradient
        }
    }
}

struct BrandBars: View {
    let height: CGFloat

    var body: some View {
        HStack(alignment: .center, spacing: height * Self.gapShare) {
            ForEach(Array(Self.heightShares.enumerated()), id: \.offset) { _, share in
                Capsule()
                    .frame(width: height * Self.barShare, height: height * share)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private static let heightShares: [CGFloat] = [0.4, 0.783, 1, 0.625, 0.317]
    private static let barShare: CGFloat = 0.125
    private static let gapShare: CGFloat = 0.092
}

struct WidgetCover: View {
    let key: String?
    let cornerRadius: CGFloat

    var body: some View {
        ZStack {
            if let key, let data = NowPlayingShare.readCover(key), let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .widgetAccentedRenderingMode(.accentedDesaturated)
                    .aspectRatio(1, contentMode: .fill)
            } else {
                GeometryReader { proxy in
                    Rectangle()
                        .fill(WidgetTint.brandGradient)
                        .overlay {
                            BrandBars(height: proxy.size.width * Self.glyphShare)
                                .foregroundStyle(.white)
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(.white.opacity(Self.rimOpacity), lineWidth: Self.rimWidth)
                        }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }

    private static let glyphShare: CGFloat = 0.42
    private static let rimOpacity = 0.12
    private static let rimWidth: CGFloat = 0.5
}

struct LiveTag: View {
    var body: some View {
        HStack(spacing: Spacing.xs) {
            Circle()
                .fill(.red)
                .frame(width: Self.dot, height: Self.dot)
            Text("Live", bundle: .module)
                .font(.caption2.weight(.bold))
                .textCase(.uppercase)
                .kerning(Self.kerning)
        }
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, Spacing.xxs)
        .background(.white.opacity(WidgetText.controlFill), in: .capsule)
        .widgetAccentable()
    }

    private static let dot: CGFloat = 6
    private static let kerning: CGFloat = 0.4
}

struct WidgetCapsuleLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .labelStyle(.titleAndIcon)
            .lineLimit(1)
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.xs + Spacing.xxs)
            .background(.white.opacity(WidgetText.controlFill), in: .capsule)
    }
}

struct WidgetRoundLabel: View {
    let title: String
    let systemImage: String
    let diameter: CGFloat

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: diameter * Self.glyphShare, weight: .semibold))
            .frame(width: diameter, height: diameter)
            .background(.white.opacity(WidgetText.controlFill), in: .circle)
            .accessibilityLabel(Text(title))
    }

    private static let glyphShare: CGFloat = 0.4
}

enum WidgetText {
    static let secondary = Color.white.opacity(0.72)
    static let tertiary = Color.white.opacity(0.55)
    static let controlFill = 0.2
    static let separator = Color.white.opacity(0.16)

    static var playTitle: String { String(localized: "Play", bundle: .module) }
    static var pauseTitle: String { String(localized: "Pause", bundle: .module) }
    static var nextTitle: String { String(localized: "Next", bundle: .module) }
    static var nextStationTitle: String { String(localized: "Next Station", bundle: .module) }
}

struct WidgetSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .textCase(.uppercase)
            .kerning(Self.kerning)
            .foregroundStyle(WidgetText.secondary)
            .lineLimit(1)
            .widgetAccentable()
    }

    private static let kerning: CGFloat = 0.4
}
#endif
