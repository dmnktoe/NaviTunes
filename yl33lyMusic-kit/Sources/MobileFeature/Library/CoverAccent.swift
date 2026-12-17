#if os(iOS)
import CoreGraphics
import SwiftUI
import UIKit

enum CoverAccent {
    @concurrent
    nonisolated static func extract(from image: CGImage) async -> Color? {
        guard let pixels = sample(image) else { return nil }
        var buckets = Array(repeating: Bucket(), count: hueBuckets)
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let red = CGFloat(pixels[index]) / 255
            let green = CGFloat(pixels[index + 1]) / 255
            let blue = CGFloat(pixels[index + 2]) / 255
            var hue: CGFloat = 0
            var saturation: CGFloat = 0
            var brightness: CGFloat = 0
            UIColor(red: red, green: green, blue: blue, alpha: 1)
                .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
            guard saturation >= minimumSaturation, brightness >= minimumBrightness else { continue }
            let bucket = min(Int(hue * CGFloat(hueBuckets)), hueBuckets - 1)
            buckets[bucket].add(red: red, green: green, blue: blue, weight: saturation)
        }
        let pixelCount = CGFloat(pixels.count / 4)
        guard let dominant = buckets.max(by: { $0.weight < $1.weight }),
              dominant.weight >= pixelCount * minimumCoverage else { return nil }
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        UIColor(red: dominant.red / dominant.weight, green: dominant.green / dominant.weight, blue: dominant.blue / dominant.weight, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        return Color(
            hue: hue,
            saturation: min(max(saturation, saturationRange.lowerBound), saturationRange.upperBound),
            brightness: min(max(brightness, brightnessRange.lowerBound), brightnessRange.upperBound)
        )
    }

    private nonisolated static func sample(_ image: CGImage) -> [UInt8]? {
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

    private nonisolated struct Bucket {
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

    private nonisolated static let sampleSide = 32
    private nonisolated static let hueBuckets = 18
    private nonisolated static let minimumSaturation: CGFloat = 0.25
    private nonisolated static let minimumBrightness: CGFloat = 0.2
    private nonisolated static let minimumCoverage: CGFloat = 0.06
    private nonisolated static let saturationRange: ClosedRange<CGFloat> = 0.45...0.9
    private nonisolated static let brightnessRange: ClosedRange<CGFloat> = 0.45...0.85
}
#endif
