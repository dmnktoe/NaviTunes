import LibraryStore
import SwiftUI

public struct StorageSegment: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let trackCount: Int?
    public let size: Int
    public let color: Color

    public init(id: String, name: String, trackCount: Int? = nil, size: Int, color: Color) {
        self.id = id
        self.name = name
        self.trackCount = trackCount
        self.size = size
        self.color = color
    }

    public static func formats(_ formats: [FormatUsage]) -> [StorageSegment] {
        var result = zip(formats.prefix(formatColors.count), formatColors).map { format, color in
            StorageSegment(
                id: format.name,
                name: format.name.isEmpty ? String(localized: "Unknown", bundle: .module) : format.name.uppercased(),
                trackCount: format.trackCount, size: format.size, color: color
            )
        }
        let rest = formats.dropFirst(formatColors.count)
        if !rest.isEmpty {
            result.append(StorageSegment(
                id: otherID, name: String(localized: "Other", bundle: .module),
                trackCount: rest.reduce(0) { $0 + $1.trackCount },
                size: rest.reduce(0) { $0 + $1.size }, color: .yellow
            ))
        }
        return result
    }

    private static let formatColors: [Color] = [.blue, .purple, .orange, .green, .pink]
    private static let otherID = "\u{1F}other"
}

public struct StorageBar: View {
    let segments: [StorageSegment]
    let height: CGFloat

    public init(segments: [StorageSegment], height: CGFloat = 18) {
        self.segments = segments
        self.height = height
    }

    public var body: some View {
        let visible = segments.filter { $0.size > 0 }
        let total = max(visible.reduce(0) { $0 + $1.size }, 1)
        GeometryReader { proxy in
            let available = proxy.size.width - CGFloat(max(visible.count - 1, 0)) * Self.gap
            HStack(spacing: Self.gap) {
                if visible.isEmpty {
                    Rectangle().fill(.quaternary)
                }
                ForEach(visible) { segment in
                    Rectangle()
                        .fill(segment.color.gradient)
                        .frame(width: max(Self.minimumWidth, available * CGFloat(segment.size) / CGFloat(total)))
                }
            }
            .overlay(alignment: .top) {
                LinearGradient(colors: [.white.opacity(Self.shineTop), .white.opacity(Self.shineBottom)], startPoint: .top, endPoint: .bottom)
                    .frame(height: proxy.size.height / 2)
            }
            .clipShape(.rect(cornerRadius: height * Self.roundness, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: height * Self.roundness, style: .continuous)
                    .strokeBorder(.black.opacity(Self.rimOpacity), lineWidth: Self.rimWidth)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private static let gap: CGFloat = 1
    private static let minimumWidth: CGFloat = 2
    private static let roundness: CGFloat = 0.3
    private static let shineTop = 0.45
    private static let shineBottom = 0.08
    private static let rimOpacity = 0.25
    private static let rimWidth: CGFloat = 0.5
}
