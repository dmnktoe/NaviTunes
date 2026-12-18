import CoreGraphics
import SwiftUI

public nonisolated enum CoverAccent: Equatable, Sendable {
    case color(Color)
    case monochrome

    @concurrent
    public static func extract(from image: CGImage) async -> CoverAccent? {
        guard let pixels = sample(image) else { return nil }
        var buckets = Array(repeating: Bucket(), count: hueBuckets)
        var chromaticPixels = 0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let red = CGFloat(pixels[index]) / 255
            let green = CGFloat(pixels[index + 1]) / 255
            let blue = CGFloat(pixels[index + 2]) / 255
            let (hue, saturation, brightness) = hsb(red, green, blue)
            guard saturation >= minimumSaturation, brightness >= minimumBrightness else { continue }
            chromaticPixels += 1
            let bucket = min(Int(hue * CGFloat(hueBuckets)), hueBuckets - 1)
            buckets[bucket].add(red: red, green: green, blue: blue, weight: saturation * brightness)
        }
        let pixelCount = CGFloat(pixels.count / 4)
        guard CGFloat(chromaticPixels) >= pixelCount * minimumChromaticShare,
              let dominant = buckets.max(by: { $0.weight < $1.weight }),
              dominant.weight > 0 else { return .monochrome }
        let (hue, saturation, brightness) = hsb(
            dominant.red / dominant.weight, dominant.green / dominant.weight, dominant.blue / dominant.weight
        )
        return .color(Color(
            hue: hue,
            saturation: min(max(saturation, saturationRange.lowerBound), saturationRange.upperBound),
            brightness: min(max(brightness, brightnessRange.lowerBound), brightnessRange.upperBound)
        ))
    }

    private static func hsb(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
        let maximum = max(red, green, blue)
        let delta = maximum - min(red, green, blue)
        guard delta > 0.0001, maximum > 0 else { return (0, 0, maximum) }
        var hue: CGFloat
        switch maximum {
        case red: hue = ((green - blue) / delta).truncatingRemainder(dividingBy: 6)
        case green: hue = (blue - red) / delta + 2
        default: hue = (red - green) / delta + 4
        }
        hue /= 6
        if hue < 0 { hue += 1 }
        return (hue, delta / maximum, maximum)
    }

    private static func sample(_ image: CGImage) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: sampleSide * sampleSide * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: buffer.baseAddress, width: sampleSide, height: sampleSide, bitsPerComponent: 8,
                      bytesPerRow: sampleSide * 4, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: sampleSide, height: sampleSide))
            return true
        }
        return drawn ? pixels : nil
    }

    private struct Bucket {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var weight: CGFloat = 0

        mutating func add(red: CGFloat, green: CGFloat, blue: CGFloat, weight: CGFloat) {
            self.red += red * weight
            self.green += green * weight
            self.blue += blue * weight
            self.weight += weight
        }
    }

    private static let sampleSide = 32
    private static let hueBuckets = 18
    private static let minimumSaturation: CGFloat = 0.15
    private static let minimumBrightness: CGFloat = 0.15
    private static let minimumChromaticShare: CGFloat = 0.02
    private static let saturationRange: ClosedRange<CGFloat> = 0.45...0.9
    private static let brightnessRange: ClosedRange<CGFloat> = 0.45...0.85
}
