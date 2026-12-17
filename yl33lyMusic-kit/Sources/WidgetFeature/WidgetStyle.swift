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

struct LogoMark: View {
    let height: CGFloat
    var isLayered = false

    var body: some View {
        ZStack {
            if isLayered {
                ForEach(Array(Self.layers.enumerated()), id: \.offset) { _, layer in
                    LogoGlyph(scale: layer.scale)
                        .opacity(layer.opacity)
                }
            } else {
                LogoGlyph(scale: 1)
            }
        }
        .frame(width: height * LogoGlyph.aspect, height: height)
        .accessibilityHidden(true)
    }

    private static let layers: [(scale: CGFloat, opacity: Double)] = [(1, 0.45), (0.69, 0.75), (0.39, 1)]
}

struct LogoGlyph: Shape {
    let scale: CGFloat

    func path(in rect: CGRect) -> Path {
        let outline = Self.outline(scale: 1).boundingRect
        let fit = min(rect.width / outline.width, rect.height / outline.height)
        let transform = CGAffineTransform(translationX: rect.midX, y: rect.midY)
            .scaledBy(x: fit, y: fit)
            .translatedBy(x: -outline.midX, y: -outline.midY)
        return Self.outline(scale: scale).applying(transform)
    }

    private static func outline(scale: CGFloat) -> Path {
        let corners = [top, tip, bottom].map { point in
            CGPoint(x: centroid.x + (point.x - centroid.x) * scale, y: centroid.y + (point.y - centroid.y) * scale)
        }
        let radius = cornerRadius * scale
        var path = Path()
        path.move(to: CGPoint(x: corners[0].x, y: centroid.y))
        path.addArc(tangent1End: corners[0], tangent2End: corners[1], radius: radius)
        path.addArc(tangent1End: corners[1], tangent2End: corners[2], radius: radius)
        path.addArc(tangent1End: corners[2], tangent2End: corners[0], radius: radius)
        path.closeSubpath()
        return path
    }

    static let aspect: CGFloat = 668.2 / 721

    private static let top = CGPoint(x: 192.87, y: 32)
    private static let tip = CGPoint(x: 1024.3, y: 512)
    private static let bottom = CGPoint(x: 192.87, y: 992)
    private static let cornerRadius: CGFloat = 163.2
    private static let centroid = CGPoint(x: (top.x + tip.x + bottom.x) / 3, y: 512)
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
                            LogoMark(height: proxy.size.width * Self.glyphShare, isLayered: true)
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
