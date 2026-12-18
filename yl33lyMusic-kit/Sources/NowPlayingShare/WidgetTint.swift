import Foundation

public struct WidgetTint: Codable, Sendable, Hashable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public static let brandTop = WidgetTint(red: 1.00000, green: 0.48235, blue: 0.62745)
    public static let brandBottom = WidgetTint(red: 0.80000, green: 0.12549, blue: 0.35294)
    public static let brand = WidgetTint(red: 0.90000, green: 0.30392, blue: 0.49020)

    public static let maximumSaturation = 0.55
    public static let maximumBrightness = 0.5
    public static let minimumBrightness = 0.18
    public static let gradientLift = 0.06
    public static let gradientDrop = -0.1
    public static let minimumContrast = 4.5
    private static let brightnessStep = 0.02

    public var legible: WidgetTint {
        let (hue, saturation, brightness) = hsb
        var base = WidgetTint(
            hue: hue,
            saturation: min(saturation, Self.maximumSaturation),
            brightness: min(max(brightness, Self.minimumBrightness), Self.maximumBrightness)
        )
        while base.brightened(by: Self.gradientLift).contrastWithWhite < Self.minimumContrast, base.hsb.brightness > 0 {
            base = base.brightened(by: -Self.brightnessStep)
        }
        return base
    }

    public var luminance: Double {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    public var contrastWithWhite: Double {
        1.05 / (luminance + 0.05)
    }

    public func brightened(by amount: Double) -> WidgetTint {
        let (hue, saturation, brightness) = hsb
        return WidgetTint(hue: hue, saturation: saturation, brightness: min(max(brightness + amount, 0), 1))
    }

    public var hsb: (hue: Double, saturation: Double, brightness: Double) {
        let maximum = max(red, green, blue)
        let minimum = min(red, green, blue)
        let delta = maximum - minimum
        let saturation = maximum > 0 ? delta / maximum : 0
        guard delta > 0 else { return (0, saturation, maximum) }
        var hue: Double
        switch maximum {
        case red: hue = (green - blue) / delta
        case green: hue = (blue - red) / delta + 2
        default: hue = (red - green) / delta + 4
        }
        hue /= 6
        if hue < 0 { hue += 1 }
        return (hue, saturation, maximum)
    }

    public init(hue: Double, saturation: Double, brightness: Double) {
        let sector = (hue - hue.rounded(.down)) * 6
        let index = Int(sector.rounded(.down)) % 6
        let fraction = sector - sector.rounded(.down)
        let p = brightness * (1 - saturation)
        let q = brightness * (1 - saturation * fraction)
        let t = brightness * (1 - saturation * (1 - fraction))
        switch index {
        case 0: self.init(red: brightness, green: t, blue: p)
        case 1: self.init(red: q, green: brightness, blue: p)
        case 2: self.init(red: p, green: brightness, blue: t)
        case 3: self.init(red: p, green: q, blue: brightness)
        case 4: self.init(red: t, green: p, blue: brightness)
        default: self.init(red: brightness, green: p, blue: q)
        }
    }
}
