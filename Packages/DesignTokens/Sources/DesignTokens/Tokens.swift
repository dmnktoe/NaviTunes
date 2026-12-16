import SwiftUI

// Die Maße und Bewegungen, aus denen die Oberflächen gebaut sind: eine Quelle für beide Apps.
// Hier stehen nur Werte, keine Ansichten und kein Wissen über Musik. Was daraus gebaut wird, liegt
// in `NaviTunesUI`.

/// Abstände in Punkt, auf einem Raster von 4.
public enum Spacing {
    public static let xxs: CGFloat = 2
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
    public static let xl: CGFloat = 24
    public static let xxl: CGFloat = 32
}

/// Eckenradien in Punkt.
public enum Radius {
    /// Cover in Listenzeilen.
    public static let thumbnail: CGFloat = 6
    /// Cover in Rastern und Kacheln.
    public static let tile: CGFloat = 10
    /// Große Cover („Jetzt läuft“, Kopf eines Albums).
    public static let artwork: CGFloat = 16
}

/// Kantenlängen von Covern in Punkt.
public enum CoverMetric {
    /// Mini-Player in der Reiterleiste.
    public static let accessory: CGFloat = 30
    /// Zeile einer Titelliste.
    public static let row: CGFloat = 44
    /// Zeile einer Wiedergabeliste.
    public static let listItem: CGFloat = 52
    /// Kleinste und größte Breite einer Albumkachel; das Raster füllt dazwischen auf.
    public static let tileMinimum: CGFloat = 150
    public static let tileMaximum: CGFloat = 220
    /// Kacheln in einer waagerechten Leiste.
    public static let shelf: CGFloat = 140
    /// Kopf eines Albums und „Jetzt läuft“.
    public static let heroMaximum: CGFloat = 340
}

/// Schatten unter Covern.
public struct Elevation: Sendable {
    public var color: Color
    public var radius: CGFloat
    public var y: CGFloat

    public static let tile = Elevation(color: .black.opacity(0.18), radius: 6, y: 3)
    public static let artwork = Elevation(color: .black.opacity(0.35), radius: 24, y: 12)
}

/// Bewegungen. Kurz und ohne Nachfedern, wo etwas dem Finger folgt.
public enum Motion {
    public static let quick: Animation = .snappy(duration: 0.2)
    public static let standard: Animation = .smooth(duration: 0.35)
}

extension View {
    /// Schatten nach einer `Elevation`.
    public func elevation(_ elevation: Elevation) -> some View {
        shadow(color: elevation.color, radius: elevation.radius, y: elevation.y)
    }
}
