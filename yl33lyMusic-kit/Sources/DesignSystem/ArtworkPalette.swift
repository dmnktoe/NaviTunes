import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

public struct ArtworkPalette: Equatable, Sendable {
    public let colors: [Color]

    public nonisolated static let neutral = ArtworkPalette(colors: Array(repeating: Color(white: 0.16), count: gridSize * gridSize))

    @concurrent
    public nonisolated static func extract(from image: CGImage) async -> ArtworkPalette {
        let input = CIImage(cgImage: image)
        let extent = input.extent
        let width = extent.width / CGFloat(gridSize)
        let height = extent.height / CGFloat(gridSize)
        let context = CIContext()
        let space = CGColorSpace(name: CGColorSpace.sRGB)
        var colors: [Color] = []
        for row in 0..<gridSize {
            for column in 0..<gridSize {
                let filter = CIFilter.areaAverage()
                filter.inputImage = input
                filter.extent = CGRect(
                    x: extent.minX + width * CGFloat(column),
                    y: extent.maxY - height * CGFloat(row + 1),
                    width: width,
                    height: height
                )
                guard let output = filter.outputImage else { return .neutral }
                var pixel = [UInt8](repeating: 0, count: 4)
                context.render(
                    output, toBitmap: &pixel, rowBytes: 4,
                    bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: space
                )
                colors.append(tone(red: pixel[0], green: pixel[1], blue: pixel[2]))
            }
        }
        return ArtworkPalette(colors: colors)
    }

    private nonisolated static func tone(red: UInt8, green: UInt8, blue: UInt8) -> Color {
        let (hue, saturation, brightness) = hsb(CGFloat(red) / 255, CGFloat(green) / 255, CGFloat(blue) / 255)
        return Color(
            hue: hue,
            saturation: min(saturation * saturationBoost, 1),
            brightness: min(max(brightness * brightnessScale, minimumBrightness), maximumBrightness)
        )
    }

    private nonisolated static func hsb(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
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

    private nonisolated static let gridSize = 3
    private nonisolated static let saturationBoost: CGFloat = 1.15
    private nonisolated static let brightnessScale: CGFloat = 0.8
    private nonisolated static let minimumBrightness: CGFloat = 0.1
    private nonisolated static let maximumBrightness: CGFloat = 0.52
}
