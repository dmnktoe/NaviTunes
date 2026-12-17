#if os(iOS)
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

struct ArtworkPalette: Equatable, Sendable {
    let colors: [Color]

    nonisolated static let neutral = ArtworkPalette(colors: Array(repeating: Color(white: 0.16), count: gridSize * gridSize))

    @concurrent
    nonisolated static func extract(from image: CGImage) async -> ArtworkPalette {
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
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        UIColor(red: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        return Color(
            hue: hue,
            saturation: min(saturation * saturationBoost, 1),
            brightness: min(max(brightness * brightnessScale, minimumBrightness), maximumBrightness)
        )
    }

    private nonisolated static let gridSize = 3
    private nonisolated static let saturationBoost: CGFloat = 1.15
    private nonisolated static let brightnessScale: CGFloat = 0.8
    private nonisolated static let minimumBrightness: CGFloat = 0.1
    private nonisolated static let maximumBrightness: CGFloat = 0.52
}

struct ArtworkBackground: View {
    let palette: ArtworkPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: Self.frameInterval, paused: reduceMotion)) { context in
            MeshGradient(width: 3, height: 3, points: points(at: context.date), colors: palette.colors)
        }
        .overlay(Color.black.opacity(Self.scrimOpacity))
        .animation(.easeInOut(duration: Self.colorDuration), value: palette)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func points(at date: Date) -> [SIMD2<Float>] {
        let time = reduceMotion ? 0 : Float(date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period))
        let drift = Self.drift
        return [
            [0, 0], [0.5 + drift * sin(time * 0.13), 0], [1, 0],
            [0, 0.5 + drift * cos(time * 0.19)],
            [0.5 + 1.5 * drift * sin(time * 0.21), 0.5 + 1.5 * drift * cos(time * 0.17)],
            [1, 0.5 + drift * sin(time * 0.23)],
            [0, 1], [0.5 + drift * cos(time * 0.11), 1], [1, 1],
        ]
    }

    private static let frameInterval: TimeInterval = 1 / 30
    private static let period: TimeInterval = 3600
    private static let drift: Float = 0.08
    private static let scrimOpacity = 0.12
    private static let colorDuration: TimeInterval = 0.8
}
#endif
