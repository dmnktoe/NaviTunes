#if os(iOS)
import Foundation
import ImageIO
import NavidromeKit
import NaviTunesCore
import SwiftUI
import Tokens

struct StationArtwork: View {
    let station: InternetRadioStation?

    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image {
                Rectangle().fill(.fill.quaternary)
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(1, contentMode: .fill)
            } else {
                monogram
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .task(id: station?.homePageURL) {
            guard let station else {
                image = nil
                return
            }
            image = StationIcons.shared.cachedImage(for: station)
            if image == nil {
                image = await StationIcons.shared.image(for: station)
            }
        }
    }

    private var monogram: some View {
        Rectangle().fill(.tint.quinary)
            .overlay {
                GeometryReader { proxy in
                    Group {
                        if let initials = station.flatMap({ Self.initials(of: $0.name) }) {
                            Text(initials)
                                .font(.system(size: proxy.size.width * Self.initialsScale, weight: .semibold, design: .rounded))
                                .tracking(-proxy.size.width * Self.initialsTracking)
                                .minimumScaleFactor(0.5)
                                .lineLimit(1)
                        } else {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .font(.system(size: proxy.size.width * Self.symbolScale, weight: .medium))
                        }
                    }
                    .foregroundStyle(.tint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .accessibilityHidden(true)
    }

    static func initials(of name: String) -> String? {
        let letters = name
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .prefix(2)
            .compactMap(\.first)
        guard !letters.isEmpty else { return nil }
        return String(letters).uppercased()
    }

    private static let initialsScale: CGFloat = 0.36
    private static let initialsTracking: CGFloat = 0.01
    private static let symbolScale: CGFloat = 0.36
}

@MainActor
final class StationIcons {
    static let shared = StationIcons()

    private nonisolated static let minimumSide = 64
    private nonisolated static let maximumSide = 512
    private nonisolated static let attempts = 4
    private nonisolated static let timeout: TimeInterval = 8

    private var images: [String: CGImage] = [:]
    private var missing: Set<String> = []
    private var running: [String: Task<CGImage?, Never>] = [:]

    func cachedImage(for station: InternetRadioStation) -> CGImage? {
        Self.key(for: station).flatMap { images[$0] }
    }

    func image(for station: InternetRadioStation) async -> CGImage? {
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

struct LiveLevelIndicator: View {
    let isAnimating: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let paused = !isAnimating || reduceMotion
        TimelineView(.animation(minimumInterval: Self.frameInterval, paused: paused)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            Canvas { canvas, size in
                let count = Self.speeds.count
                let gap = size.width * Self.gapShare
                let width = (size.width - gap * CGFloat(count - 1)) / CGFloat(count)
                for index in 0..<count {
                    let level = paused
                        ? Self.restingLevels[index]
                        : Self.floor + (1 - Self.floor) * abs(sin(time * Self.speeds[index] + Self.phases[index]))
                    let height = max(size.height * level, width)
                    let rect = CGRect(
                        x: CGFloat(index) * (width + gap), y: size.height - height,
                        width: width, height: height
                    )
                    canvas.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .foreground)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private static let frameInterval: TimeInterval = 1.0 / 24
    private static let speeds: [Double] = [5.1, 3.7, 6.3, 4.4]
    private static let phases: [Double] = [0, 1.3, 2.1, 0.7]
    private static let restingLevels: [CGFloat] = [0.35, 0.6, 0.45, 0.3]
    private static let floor: CGFloat = 0.2
    private static let gapShare: CGFloat = 0.14
}

struct LiveBadge: View {
    let radio: RadioPlayer

    var body: some View {
        HStack(spacing: Spacing.xs + Spacing.xxs) {
            LiveLevelIndicator(isAnimating: radio.status == .playing)
                .frame(width: Self.indicatorWidth, height: Self.indicatorHeight)
            Text(radio.statusText)
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .tracking(Self.tracking)
                .contentTransition(.opacity)
        }
        .foregroundStyle(.tint)
        .animation(Motion.quick, value: radio.status)
    }

    private static let indicatorWidth: CGFloat = 14
    private static let indicatorHeight: CGFloat = 11
    private static let tracking: CGFloat = 0.6
}
#endif
