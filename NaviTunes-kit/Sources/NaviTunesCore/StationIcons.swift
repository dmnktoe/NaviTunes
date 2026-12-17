import CoreGraphics
import Foundation
import ImageIO
import NavidromeKit
import NowPlayingShare

@MainActor
public final class StationIcons {
    public static let shared = StationIcons()

    private nonisolated static let minimumSide = 64
    private nonisolated static let maximumSide = 512
    private nonisolated static let attempts = 4
    private nonisolated static let timeout: TimeInterval = 8

    private var images: [String: CGImage] = [:]
    private var missing: Set<String> = []
    private var running: [String: Task<CGImage?, Never>] = [:]

    public func cachedImage(for station: InternetRadioStation) -> CGImage? {
        Self.key(for: station).flatMap { images[$0] }
    }

    public func image(for station: InternetRadioStation) async -> CGImage? {
        guard AppProfile.demoTrackCount == nil,
              let key = Self.key(for: station),
              let homePage = Self.secure(station.homePageURL) else { return nil }
        if let image = images[key] { return image }
        if missing.contains(key) { return nil }
        let task = running[key] ?? Task { await Self.fetchIcon(homePage: homePage) }
        running[key] = task
        let image = await task.value
        running[key] = nil
        if let image {
            images[key] = image
        } else {
            missing.insert(key)
        }
        return image
    }

    public nonisolated static func tile(_ image: CGImage) -> CGImage? {
        guard min(image.width, image.height) >= minimumSide, let context = canvas() else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: maximumSide, height: maximumSide)
        context.setFillColor(CGColor(srgbRed: tileBackground, green: tileBackground, blue: tileBackground, alpha: 1))
        context.fill(bounds)
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let isSquare = abs(width - height) / max(width, height) < squareTolerance
        let target = isSquare ? bounds : bounds.insetBy(dx: bounds.width * logoInset, dy: bounds.height * logoInset)
        let scale = isSquare ? max(target.width / width, target.height / height) : min(target.width / width, target.height / height)
        let size = CGSize(width: width * scale, height: height * scale)
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: target.midX - size.width / 2, y: target.midY - size.height / 2, width: size.width, height: size.height))
        return context.makeImage()
    }

    public nonisolated static let brandTile: CGImage? = {
        guard let context = canvas() else { return nil }
        let side = CGFloat(maximumSide)
        let colors = [WidgetTint.brandBottom, WidgetTint.brandTop].map { CGColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: 1) }
        if let gradient = CGGradient(colorsSpace: context.colorSpace, colors: colors as CFArray, locations: [0, 1]) {
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: side), options: [])
        }
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        let width = side * markBarWidth
        for (index, share) in markBarHeights.enumerated() {
            let height = side * share
            let x = side * (markFirstBarCenter + markBarPitch * CGFloat(index)) - width / 2
            let bar = CGRect(x: x, y: (side - height) / 2, width: width, height: height)
            context.addPath(CGPath(roundedRect: bar, cornerWidth: width / 2, cornerHeight: width / 2, transform: nil))
        }
        context.fillPath()
        return context.makeImage()
    }()

    private nonisolated static func canvas() -> CGContext? {
        CGContext(
            data: nil, width: maximumSide, height: maximumSide, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
    }

    private nonisolated static let tileBackground: CGFloat = 0.96
    private nonisolated static let squareTolerance: CGFloat = 0.1
    private nonisolated static let logoInset: CGFloat = 0.14
    private nonisolated static let markBarHeights: [CGFloat] = [0.1654, 0.3240, 0.4136, 0.2585, 0.1310]
    private nonisolated static let markBarWidth: CGFloat = 0.0517
    private nonisolated static let markBarPitch: CGFloat = 0.0896
    private nonisolated static let markFirstBarCenter: CGFloat = 0.3208

    private static func key(for station: InternetRadioStation) -> String? {
        station.homePageURL?.host()?.lowercased()
    }

    private nonisolated static func secure(_ url: URL?) -> URL? {
        guard let url, var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
        components.scheme = "https"
        return components.url
    }

    // MARK: - Fetching

    private nonisolated struct Candidate: Sendable {
        let url: URL
        let rank: Int
    }

    @concurrent
    private nonisolated static func fetchIcon(homePage: URL) async -> CGImage? {
        var candidates = await declaredIcons(homePage: homePage)
        if let root = URL(string: "/", relativeTo: homePage)?.absoluteURL {
            for (path, rank) in [("apple-touch-icon.png", 180), ("favicon.ico", 32)] {
                if let url = URL(string: path, relativeTo: root)?.absoluteURL {
                    candidates.append(Candidate(url: url, rank: rank))
                }
            }
        }
        var seen: Set<URL> = []
        let ordered = candidates
            .sorted { $0.rank > $1.rank }
            .filter { seen.insert($0.url).inserted }
            .prefix(attempts)
        for candidate in ordered {
            if Task.isCancelled { return nil }
            if let image = await download(candidate.url) { return image }
        }
        return nil
    }

    private nonisolated static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue("image/*, text/html;q=0.8", forHTTPHeaderField: "Accept")
        return request
    }

    private nonisolated static func declaredIcons(homePage: URL) async -> [Candidate] {
        guard let (data, response) = try? await URLSession.shared.data(for: request(homePage)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let html = String(data: data.prefix(256 * 1024), encoding: .utf8)
                ?? String(data: data.prefix(256 * 1024), encoding: .isoLatin1) else { return [] }
        let base = response.url ?? homePage
        return html.matches(of: /<link\b[^>]*>/.ignoresCase()).compactMap { match in
            let tag = String(match.output)
            guard let rel = attribute("rel", in: tag)?.lowercased(),
                  let href = attribute("href", in: tag),
                  let url = URL(string: href, relativeTo: base)?.absoluteURL,
                  url.scheme == "https" || url.scheme == "http" else { return nil }
            let size = attribute("sizes", in: tag).flatMap(largestSize)
            if rel.contains("apple-touch-icon") {
                return Candidate(url: secure(url) ?? url, rank: (size ?? 180) + 1)
            }
            if rel.split(separator: " ").contains("icon") {
                return Candidate(url: secure(url) ?? url, rank: size ?? 32)
            }
            return nil
        }
    }

    private nonisolated static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = try? Regex(#"(?i)\b"# + name + #"\s*=\s*["']([^"']*)["']"#, as: (Substring, Substring).self)
        guard let pattern, let match = tag.firstMatch(of: pattern) else { return nil }
        let value = String(match.output.1).trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value.replacingOccurrences(of: "&amp;", with: "&")
    }

    private nonisolated static func largestSize(_ sizes: String) -> Int? {
        sizes.lowercased()
            .split(separator: " ")
            .compactMap { $0.split(separator: "x").first.flatMap { Int($0) } }
            .max()
    }

    private nonisolated static func download(_ url: URL) async -> CGImage? {
        guard let (data, response) = try? await URLSession.shared.data(for: request(url)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { return nil }
        let index = (0..<count).max { side(of: source, at: $0) < side(of: source, at: $1) } ?? 0
        guard side(of: source, at: index) >= minimumSide else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumSide,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary)
    }

    private nonisolated static func side(of source: CGImageSource, at index: Int) -> Int {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else { return 0 }
        let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        return min(width, height)
    }
}
