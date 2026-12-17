#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI

struct CapacityBar: View {
    let formats: [FormatUsage]

    var body: some View {
        let segments = StorageSegment.formats(formats)

        VStack(spacing: 8) {
            StorageBar(segments: segments)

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
                    .help(Formats.songCount(segment.trackCount ?? 0))
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.caption)
            .frame(maxWidth: .infinity)
        }
    }
}
#endif

