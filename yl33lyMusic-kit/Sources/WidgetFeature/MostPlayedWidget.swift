#if os(iOS)
import AppIntents
import NowPlayingShare
import SwiftUI
import Tokens
import WidgetKit

public struct MostPlayedWidget: Widget {
    public init() {}

    public var body: some WidgetConfiguration {
        StaticConfiguration(kind: NowPlayingShare.Kind.mostPlayed, provider: MostPlayedProvider()) { entry in
            MostPlayedWidgetView(entry: entry)
        }
        .configurationDisplayName(String(localized: "Most Played", bundle: .module))
        .description(String(localized: "The songs you play most often.", bundle: .module))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

struct MostPlayedEntry: TimelineEntry, Sendable {
    let date: Date
    let shelf: WidgetShelf

    static func current() -> MostPlayedEntry {
        MostPlayedEntry(date: Date(), shelf: NowPlayingShare.readShelf() ?? WidgetShelf())
    }

    static func placeholder() -> MostPlayedEntry {
        MostPlayedEntry(date: Date(), shelf: .sample)
    }
}

struct MostPlayedProvider: TimelineProvider {
    func placeholder(in context: Context) -> MostPlayedEntry {
        .placeholder()
    }

    func getSnapshot(in context: Context, completion: @escaping (MostPlayedEntry) -> Void) {
        let entry = MostPlayedEntry.current()
        completion(context.isPreview && entry.shelf.mostPlayed.isEmpty ? .placeholder() : entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MostPlayedEntry>) -> Void) {
        completion(Timeline(entries: [.current()], policy: .never))
    }
}

struct MostPlayedWidgetView: View {
    let entry: MostPlayedEntry

    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryRectangular:
            rectangular
                .containerBackground(for: .widget) { Color.clear }
        case .accessoryInline:
            inline
                .containerBackground(for: .widget) { Color.clear }
        default:
            system
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: Self.accessoryRowSpacing) {
            HStack(spacing: Spacing.xs) {
                BrandBars(height: Self.accessoryMarkHeight)
                Text("Most Played", bundle: .module)
                    .textCase(.uppercase)
                    .tracking(Self.accessoryHeaderTracking)
            }
            .font(.caption2.weight(.bold))
            .foregroundStyle(.secondary)
            .widgetAccentable()
            .padding(.bottom, Spacing.xxs)
            if items.isEmpty {
                Text("Songs you play often appear here.", bundle: .module)
                    .font(.caption)
                    .lineLimit(2)
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                        Text(index + 1, format: .number)
                            .font(.caption2.weight(.semibold))
                            .fontDesign(.rounded)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: Self.accessoryRankWidth, alignment: .leading)
                        Text(item.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Spacer(minLength: Spacing.xs)
                        if let count = item.playCount {
                            Text(count, format: .number)
                                .font(.caption2)
                                .fontDesign(.rounded)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var inline: some View {
        if let first = items.first {
            Label {
                Text(first.title)
            } icon: {
                Image(systemName: "music.note")
            }
        } else {
            Label {
                Text("Most Played", bundle: .module)
            } icon: {
                Image(systemName: "music.note")
            }
        }
    }

    private var system: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            header
            if items.isEmpty {
                Spacer(minLength: 0)
                Text("Songs you play often appear here.", bundle: .module)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) {
            ChartsBackground()
        }
    }

    private var items: [WidgetItem] {
        let count = switch family {
        case .systemLarge: Self.largeCount
        case .systemMedium: Self.mediumCount
        case .systemSmall: Self.smallCount
        case .accessoryInline: 1
        default: Self.rectangularCount
        }
        return Array(entry.shelf.mostPlayed.prefix(count))
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text("Most Played", bundle: .module)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(Self.headerMinimumScale)
                .widgetAccentable()
            Spacer(minLength: Spacing.s)
            if family != .systemSmall {
                BrandBars(height: Self.glyphHeight)
                    .foregroundStyle(.secondary)
                    .widgetAccentable()
            }
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0, family == .systemLarge {
                    Rectangle()
                        .fill(Color.primary.opacity(Self.hairlineOpacity))
                        .frame(height: Self.hairline)
                        .padding(.leading, textInset)
                }
                row(item, rank: index + 1)
                    .frame(maxHeight: .infinity)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var cover: CGFloat? {
        switch family {
        case .systemLarge: Self.largeCover
        case .systemMedium: Self.mediumCover
        default: nil
        }
    }

    private var isRoomy: Bool {
        family == .systemLarge
    }

    private var textInset: CGFloat {
        Self.rankWidth + Spacing.s + (cover.map { $0 + Spacing.m } ?? 0)
    }

    private func row(_ item: WidgetItem, rank: Int) -> some View {
        Button(intent: PlaySongIntent(songID: item.id)) {
            HStack(spacing: Spacing.s) {
                Text(rank, format: .number)
                    .font(.subheadline.weight(.semibold))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(rank <= Self.leadingRanks ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                    .frame(width: Self.rankWidth, alignment: .leading)
                if let cover {
                    WidgetCover(key: item.cover, cornerRadius: Radius.thumbnail)
                        .frame(width: cover, height: cover)
                        .padding(.trailing, Spacing.xs)
                }
                VStack(alignment: .leading, spacing: isRoomy ? Spacing.xxs : 0) {
                    Text(item.title)
                        .font(isRoomy ? .subheadline.weight(.medium) : .footnote.weight(.medium))
                        .lineLimit(1)
                    Text(item.subtitle)
                        .font(isRoomy ? .caption : .caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: Spacing.s)
                if cover != nil, let count = item.playCount {
                    Text("\(count) plays", bundle: .module)
                        .font(isRoomy ? .caption : .caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private static let smallCount = 3
    private static let mediumCount = 3
    private static let rectangularCount = 3
    private static let largeCount = WidgetShelf.mostPlayedLimit
    private static let leadingRanks = 3
    private static let mediumCover: CGFloat = 28
    private static let largeCover: CGFloat = 40
    private static let rankWidth: CGFloat = 16
    private static let accessoryRankWidth: CGFloat = 10
    private static let accessoryRowSpacing: CGFloat = 1
    private static let accessoryMarkHeight: CGFloat = 8
    private static let accessoryHeaderTracking: CGFloat = 0.6
    private static let glyphHeight: CGFloat = 14
    private static let headerMinimumScale: CGFloat = 0.8
    private static let hairline: CGFloat = 0.5
    private static let hairlineOpacity = 0.08
}

struct ChartsBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        LinearGradient(colors: colorScheme == .dark ? Self.dark : Self.light, startPoint: .top, endPoint: .bottom)
    }

    private static let light = [Color.white, Color(red: 0.949, green: 0.949, blue: 0.957)]
    private static let dark = [Color(red: 0.11, green: 0.11, blue: 0.118), Color.black]
}

#Preview("Small", as: .systemSmall) {
    MostPlayedWidget()
} timeline: {
    MostPlayedEntry.placeholder()
}

#Preview("Medium", as: .systemMedium) {
    MostPlayedWidget()
} timeline: {
    MostPlayedEntry.placeholder()
    MostPlayedEntry(date: .now, shelf: WidgetShelf())
}

#Preview("Lock Screen", as: .accessoryRectangular) {
    MostPlayedWidget()
} timeline: {
    MostPlayedEntry.placeholder()
}

#Preview("Large", as: .systemLarge) {
    MostPlayedWidget()
} timeline: {
    MostPlayedEntry.placeholder()
}
#endif
