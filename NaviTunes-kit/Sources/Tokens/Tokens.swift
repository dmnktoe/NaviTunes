import SwiftUI

// The measurements and motions the interfaces are built from: one source for both apps.
// Only values live here, no views and no knowledge of music. What is built from them lives
// in `DesignSystem`.

/// Spacing in points, on a grid of 4.
public enum Spacing {
    public static let xxs: CGFloat = 2
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
    public static let xl: CGFloat = 24
    public static let xxl: CGFloat = 32
}

/// Corner radii in points.
public enum Radius {
    /// Covers in list rows.
    public static let thumbnail: CGFloat = 6
    /// Covers in grids and tiles.
    public static let tile: CGFloat = 10
    /// Large covers (Now Playing, album header).
    public static let artwork: CGFloat = 16
}

/// Edge lengths of covers in points.
public enum CoverMetric {
    /// Mini player in the tab bar.
    public static let accessory: CGFloat = 30
    /// Row of a song list.
    public static let row: CGFloat = 44
    /// Row of a playlist list.
    public static let listItem: CGFloat = 52
    /// Smallest and largest width of an album tile; the grid fills in between.
    public static let tileMinimum: CGFloat = 150
    public static let tileMaximum: CGFloat = 220
    /// Tiles in a horizontal shelf.
    public static let shelf: CGFloat = 140
    /// Album header and Now Playing.
    public static let heroMaximum: CGFloat = 340
}

/// Shadows under covers.
public struct Elevation: Sendable {
    public var color: Color
    public var radius: CGFloat
    public var y: CGFloat

    public static let tile = Elevation(color: .black.opacity(0.18), radius: 6, y: 3)
    public static let artwork = Elevation(color: .black.opacity(0.35), radius: 24, y: 12)
}

/// Motion. Short and without overshoot where something follows the finger.
public enum Motion {
    public static let quick: Animation = .snappy(duration: 0.2)
    public static let standard: Animation = .smooth(duration: 0.35)
}

extension View {
    /// Shadow from an `Elevation`.
    public func elevation(_ elevation: Elevation) -> some View {
        shadow(color: elevation.color, radius: elevation.radius, y: elevation.y)
    }
}
