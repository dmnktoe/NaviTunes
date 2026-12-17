#if os(iOS)
import CoreGraphics
import Foundation
import ImageIO
import NowPlayingShare
import UniformTypeIdentifiers

nonisolated enum WidgetArtwork {
    struct Rendered: Sendable {
        var files: [WidgetCoverSize: Data]
        var tint: WidgetTint?
    }

    @concurrent
    static func render(_ data: Data, sizes: [WidgetCoverSize]) async -> Rendered {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return Rendered(files: [:], tint: nil) }
        var files: [WidgetCoverSize: Data] = [:]
        for size in sizes {
            guard let image = thumbnail(source, pixels: size.rawValue), let jpeg = jpeg(image) else { continue }
            files[size] = jpeg
        }
        let sample = thumbnail(source, pixels: sampleSide * sampleScale)
        return Rendered(files: files, tint: sample.flatMap(dominantTint))
    }

    @concurrent
    static func render(_ image: CGImage, sizes: [WidgetCoverSize]) async -> Rendered {
        guard let data = jpeg(image) else { return Rendered(files: [:], tint: nil) }
        return await render(data, sizes: sizes)
    }

    private static func thumbnail(_ source: CGImageSource, pixels: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func jpeg(_ image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    static func dominantTint(_ image: CGImage) -> WidgetTint? {
        let side = sampleSide
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        var buckets = [Bucket](repeating: Bucket(), count: bucketCount)
        var average = Bucket()
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let color = WidgetTint(
                red: Double(pixels[index]) / 255, green: Double(pixels[index + 1]) / 255, blue: Double(pixels[index + 2]) / 255
            )
            average.add(color, weight: 1)
            let (hue, saturation, brightness) = color.hsb
            guard saturation > minimumSaturation, brightness > minimumBrightness else { continue }
            let slot = min(bucketCount - 1, Int(hue * Double(bucketCount)))
            buckets[slot].add(color, weight: saturation * saturation * brightness)
        }
        let dominant = buckets.max { $0.weight < $1.weight }
        if let dominant, dominant.weight >= minimumWeight * Double(side * side) {
            return dominant.color?.legible
        }
        return average.color.map { WidgetTint(hue: 0, saturation: 0, brightness: $0.hsb.brightness).legible }
    }

    private struct Bucket {
        var weight = 0.0
        var red = 0.0
        var green = 0.0
        var blue = 0.0

        mutating func add(_ color: WidgetTint, weight: Double) {
            self.weight += weight
            red += color.red * weight
            green += color.green * weight
            blue += color.blue * weight
        }

        var color: WidgetTint? {
            weight > 0 ? WidgetTint(red: red / weight, green: green / weight, blue: blue / weight) : nil
        }
    }

    private static let sampleSide = 24
    private static let sampleScale = 2
    private static let bucketCount = 12
    private static let minimumSaturation = 0.2
    private static let minimumBrightness = 0.15
    private static let minimumWeight = 0.015
    private static let jpegQuality = 0.85
}
#endif
