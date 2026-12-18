#if os(macOS)
import CoreGraphics
import LibraryStore
import yl33lyMusicCore
import Observation
import SwiftUI
import Tokens

nonisolated struct CoverPalette: Equatable, Sendable {
    var colors: [Color]
    var base: Color
    var isColorful: Bool

    static let neutral = CoverPalette(
        colors: [Color(white: 0.92), Color(white: 0.7), Color(white: 0.85), Color(white: 0.6)],
        base: Color(white: 0.5), isColorful: false
    )

    var accent: Color { colors.first ?? Palette.accent }

    nonisolated static func make(from image: CGImage) -> CoverPalette {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return .neutral }

        struct Bucket { var weight = 0.0, r = 0.0, g = 0.0, b = 0.0 }
        var buckets = [Bucket](repeating: Bucket(), count: 12)
        var sum = (r: 0.0, g: 0.0, b: 0.0)
        let count = Double(side * side)
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[index]) / 255, g = Double(pixels[index + 1]) / 255, b = Double(pixels[index + 2]) / 255
            sum.r += r; sum.g += g; sum.b += b
            let (hue, saturation, brightness) = hsb(r, g, b)
            guard saturation > 0.18, brightness > 0.15 else { continue }
            let weight = saturation * saturation * brightness
            let slot = min(11, Int(hue * 12))
            buckets[slot].weight += weight
            buckets[slot].r += r * weight; buckets[slot].g += g * weight; buckets[slot].b += b * weight
        }
        let base = Color(red: sum.r / count, green: sum.g / count, blue: sum.b / count)

        let strong = buckets.filter { $0.weight > 0.6 }.sorted { $0.weight > $1.weight }.prefix(4)
        guard !strong.isEmpty else {
            var neutral = CoverPalette.neutral
            neutral.base = base
            return neutral
        }
        var colors = strong.map { bucket in
            glowing(bucket.r / bucket.weight, bucket.g / bucket.weight, bucket.b / bucket.weight)
        }
        let first = colors[0]
        while colors.count < 3 {
            colors.append(colors.count == 1 ? first.mix(with: .white, by: 0.35) : first.mix(with: base, by: 0.4))
        }
        return CoverPalette(colors: colors, base: base, isColorful: true)
    }

    private nonisolated static func glowing(_ r: Double, _ g: Double, _ b: Double) -> Color {
        let (hue, saturation, brightness) = hsb(r, g, b)
        return Color(hue: hue, saturation: min(1, saturation * 1.1), brightness: max(0.75, brightness))
    }

    private nonisolated static func hsb(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let maximum = max(r, g, b), minimum = min(r, g, b), delta = maximum - minimum
        guard delta > 0.0001 else { return (0, 0, maximum) }
        var hue: Double
        switch maximum {
        case r: hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
        case g: hue = (b - r) / delta + 2
        default: hue = (r - g) / delta + 4
        }
        hue /= 6
        if hue < 0 { hue += 1 }
        return (hue, delta / maximum, maximum)
    }
}

@Observable
final class CoverTint {
    private(set) var palette = CoverPalette.neutral
    @ObservationIgnored private var coverID: String?
    @ObservationIgnored private var cache: [String: CoverPalette] = [:]

    func update(coverID: String?, covers: CoverArtCache) async {
        guard coverID != self.coverID else { return }
        self.coverID = coverID
        guard let coverID else {
            apply(.neutral)
            return
        }
        if let known = cache[coverID] {
            apply(known)
            return
        }
        let image: CGImage? = if let cached = covers.cachedImage(id: coverID, size: .thumbnail) {
            cached
        } else {
            try? await covers.image(id: coverID, size: .thumbnail)
        }
        guard let image, coverID == self.coverID else { return }
        let palette = await Self.extract(image)
        cache[coverID] = palette
        if coverID == self.coverID { apply(palette) }
    }

    @concurrent
    private nonisolated static func extract(_ image: CGImage) async -> CoverPalette {
        CoverPalette.make(from: image)
    }

    private func apply(_ palette: CoverPalette) {
        withAnimation(.easeInOut(duration: 0.9)) { self.palette = palette }
    }
}
#endif
