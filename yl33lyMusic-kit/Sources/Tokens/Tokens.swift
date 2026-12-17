import SwiftUI
#if os(macOS)
import AppKit
#endif

public enum Spacing {
    public static let xxs: CGFloat = 2
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
    public static let xl: CGFloat = 24
    public static let xxl: CGFloat = 32
}

public enum Radius {
    public static let thumbnail: CGFloat = 6
    public static let tile: CGFloat = 10
    public static let artwork: CGFloat = 16
}

public enum CoverMetric {
    public static let accessory: CGFloat = 30
    public static let row: CGFloat = 44
    public static let listItem: CGFloat = 52
    public static let tileMinimum: CGFloat = 150
    public static let tileMaximum: CGFloat = 220
    public static let shelf: CGFloat = 140
    public static let portrait: CGFloat = 180
    public static let heroMaximum: CGFloat = 340
}

public struct Elevation: Sendable {
    public var color: Color
    public var radius: CGFloat
    public var y: CGFloat

    public static let tile = Elevation(color: .black.opacity(0.18), radius: 6, y: 3)
    public static let artwork = Elevation(color: .black.opacity(0.35), radius: 24, y: 12)
    public static let control = Elevation(color: .black.opacity(0.3), radius: 6, y: 2)
}

public enum Palette {
    public static let accent = Color("AccentColor")
    public static let favorite = accent
    public static let success = Color.green
    public static let warning = Color.orange
    public static let error = Color.red
    public static let idle = Color.gray
    public static let hoverFill = Color.primary.opacity(0.08)
    public static let selectedFill = Color.primary.opacity(0.14)

    #if os(macOS)
    public static let accentNSColor = NSColor(named: "AccentColor") ?? .controlAccentColor
    #endif
}

public enum Emphasis {
    public static let secondaryOnArtwork = 0.75
}

public enum Stroke {
    public static let hairline: CGFloat = 0.5
}

public enum BrandMark {
    public static let layers: [(scale: CGFloat, opacity: Double)] = [(1, 0.35), (0.69, 0.6), (0.39, 1)]
}

public enum Motion {
    public static let quick: Animation = .snappy(duration: 0.2)
    public static let standard: Animation = .smooth(duration: 0.35)
    public static let notice: Animation = .spring(response: 0.48, dampingFraction: 0.78)
}

extension View {
    public func elevation(_ elevation: Elevation) -> some View {
        shadow(color: elevation.color, radius: elevation.radius, y: elevation.y)
    }
}

