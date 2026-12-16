#if os(macOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI

/// Capacity bar like the one below the device summary in iTunes, here split by file format.
struct CapacityBar: View {
    let formats: [FormatUsage]

    /// The five largest formats individually, the rest as “Other”.
    private var segments: [Segment] {
        let colors: [Color] = [.blue, .purple, .orange, .green, .pink]
        var result = zip(formats.prefix(colors.count), colors).map { format, color in
            Segment(
                name: format.name.isEmpty ? String(localized: "Unknown") : format.name.uppercased(),
                trackCount: format.trackCount, size: format.size, color: color
            )
        }
        let rest = formats.dropFirst(colors.count)
        if !rest.isEmpty {
            result.append(Segment(
                name: String(localized: "Other"), trackCount: rest.reduce(0) { $0 + $1.trackCount },
                size: rest.reduce(0) { $0 + $1.size }, color: .yellow
            ))
        }
        return result
    }

    struct Segment: Identifiable {
        let name: String
        let trackCount: Int
        let size: Int
        let color: Color
        var id: String { name }
    }

    var body: some View {
        let segments = segments
        let total = max(segments.reduce(0) { $0 + $1.size }, 1)

        VStack(spacing: 8) {
            GeometryReader { proxy in
                HStack(spacing: 1) {
                    if segments.isEmpty {
                        Rectangle().fill(.quaternary)
                    }
                    ForEach(segments) { segment in
                        Rectangle()
                            .fill(segment.color.gradient)
                            .frame(width: max(2, (proxy.size.width - CGFloat(segments.count - 1)) * CGFloat(segment.size) / CGFloat(total)))
                    }
                }
                // Gloss on the upper half, like the original.
                .overlay(alignment: .top) {
                    LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom)
                        .frame(height: proxy.size.height / 2)
                }
                .clipShape(.rect(cornerRadius: 5))
                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.black.opacity(0.25), lineWidth: 0.5) }
            }
            .frame(height: 18)
            .accessibilityHidden(true)

            HStack(spacing: 18) {
                if segments.isEmpty {
                    Text("No songs loaded yet").foregroundStyle(.secondary)
                }
                ForEach(segments) { segment in
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Circle()
                            .fill(segment.color.gradient)
                            .frame(width: 9, height: 9)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(segment.name).fontWeight(.medium)
                            Text(Formats.size(bytes: segment.size)).foregroundStyle(.secondary)
                        }
                    }
                    .help(Self.songCount(segment.trackCount))
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.caption)
            .frame(maxWidth: .infinity)
        }
    }

    private static func songCount(_ count: Int) -> String {
        if count == 1 { return String(localized: "1 song") }
        return String(localized: "\(count.formatted()) songs")
    }
}
#endif
