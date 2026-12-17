#if os(iOS)
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

enum CoverAccent {
    @concurrent
    nonisolated static func extract(from image: CGImage) async -> Color? {
        let input = CIImage(cgImage: image)
        let extent = input.extent
        let width = extent.width / CGFloat(gridSize)
        let height = extent.height / CGFloat(gridSize)
        let context = CIContext()
        let space = CGColorSpace(name: CGColorSpace.sRGB)
        var best: (score: CGFloat, hue: CGFloat, saturation: CGFloat, brightness: CGFloat)?
        for row in 0..<gridSize {
            for column in 0..<gridSize {
                let filter = CIFilter.areaAverage()
                filter.inputImage = input
                filter.extent = CGRect(
                    x: extent.minX + width * CGFloat(column),
                    y: extent.minY + height * CGFloat(row),
                    width: width,
                    height: height
                )
                guard let output = filter.outputImage else { continue }
                var pixel = [UInt8](repeating: 0, count: 4)
                context.render(
                    output, toBitmap: &pixel, rowBytes: 4,
                    bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: space
                )
                var hue: CGFloat = 0
                var saturation: CGFloat = 0
                var brightness: CGFloat = 0
                UIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
                    .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
                guard saturation >= minimumSaturation, brightness >= minimumBrightness else { continue }
                let score = saturation * brightness
                if score > best?.score ?? 0 {
                    best = (score, hue, saturation, brightness)
                }
            }
        }
        guard let best else { return nil }
        return Color(
            hue: best.hue,
            saturation: min(max(best.saturation, saturationRange.lowerBound), saturationRange.upperBound),
            brightness: min(max(best.brightness, brightnessRange.lowerBound), brightnessRange.upperBound)
        )
    }

    private nonisolated static let gridSize = 4
    private nonisolated static let minimumSaturation: CGFloat = 0.28
    private nonisolated static let minimumBrightness: CGFloat = 0.22
    private nonisolated static let saturationRange: ClosedRange<CGFloat> = 0.5...0.85
    private nonisolated static let brightnessRange: ClosedRange<CGFloat> = 0.5...0.84
}
#endif
