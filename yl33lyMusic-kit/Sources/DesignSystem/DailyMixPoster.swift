import LibraryStore
import SwiftUI
import Tokens

public struct DailyMixPoster: View {
    let eyebrow: String
    let title: String
    let detail: String
    let date: Date
    let coverIDs: [String]
    let covers: CoverArtCache
    let isPlaying: Bool
    let cornerRadius: CGFloat
    let play: () -> Void
    let shuffle: () -> Void
    let open: (() -> Void)?

    public init(
        eyebrow: String, title: String, detail: String, date: Date, coverIDs: [String], covers: CoverArtCache,
        isPlaying: Bool, cornerRadius: CGFloat = 0, play: @escaping () -> Void, shuffle: @escaping () -> Void,
        open: (() -> Void)? = nil
    ) {
        self.eyebrow = eyebrow
        self.title = title
        self.detail = detail
        self.date = date
        self.coverIDs = coverIDs
        self.covers = covers
        self.isPlaying = isPlaying
        self.cornerRadius = cornerRadius
        self.play = play
        self.shuffle = shuffle
        self.open = open
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Spacer(minLength: Spacing.xl)
            Text(verbatim: title)
                .font(Self.titleFont)
                .tracking(Self.titleTracking)
                .lineLimit(2)
                .minimumScaleFactor(Self.titleMinimumScale)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: detail)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(Emphasis.secondaryOnArtwork))
                .monospacedDigit()
                .lineLimit(1)
                .padding(.top, Spacing.xxs)
            controls
                .padding(.top, Spacing.l)
        }
        .foregroundStyle(.white)
        .padding(Self.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background { backdrop }
        .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
        .contentShape(.rect(cornerRadius: cornerRadius, style: .continuous))
        .onTapGesture { open?() }
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack(spacing: Spacing.m) {
            DayStamp(date: date)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Spacing.xs) {
                    Text(verbatim: eyebrow)
                    if open != nil {
                        Image(systemName: "chevron.forward")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white.opacity(Emphasis.secondaryOnArtwork))
                    }
                }
                .font(.headline.weight(.bold))
                Text(date, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(Emphasis.secondaryOnArtwork))
            }
        }
    }

    private var controls: some View {
        HStack(spacing: Spacing.m) {
            Button(action: play) {
                Label(
                    isPlaying ? String(localized: "Pause", bundle: .module) : String(localized: "Play", bundle: .module),
                    systemImage: isPlaying ? "pause.fill" : "play.fill"
                )
                .font(.body.weight(.semibold))
                .foregroundStyle(.black)
                .contentTransition(.symbolEffect(.replace))
                .padding(.horizontal, Spacing.xl)
                .frame(minWidth: Self.playWidth, minHeight: Self.controlHeight, maxHeight: Self.controlHeight)
                .background(.white, in: .capsule)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            Button(action: shuffle) {
                Label(String(localized: "Shuffle", bundle: .module), systemImage: "shuffle")
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: Self.controlHeight, height: Self.controlHeight)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(.white.opacity(Self.shuffleTint)).interactive(), in: .circle)
        }
    }

    private var backdrop: some View {
        ZStack {
            tint.mix(with: .black, by: Self.baseDepth)
            wall
                .grayscale(1)
                .contrast(Self.wallContrast)
                .colorMultiply(tint)
                .opacity(Self.wallOpacity)
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(Self.topShade), location: 0),
                    .init(color: .clear, location: Self.shadeMiddle),
                    .init(color: .black.opacity(Self.bottomShade), location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
        }
        .accessibilityHidden(true)
    }

    private var wall: some View {
        GeometryReader { proxy in
            let side = max(proxy.size.width, proxy.size.height) / Self.wallColumns
            VStack(spacing: Self.wallGap) {
                ForEach(0..<Self.wallRows, id: \.self) { row in
                    HStack(spacing: Self.wallGap) {
                        ForEach(0..<Int(Self.wallColumns) + 2, id: \.self) { column in
                            CoverView(id: coverID(row: row, column: column), size: .grid, covers: covers)
                                .frame(width: side, height: side)
                                .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
                        }
                    }
                    .offset(x: row.isMultiple(of: 2) ? 0 : -side / 2)
                }
            }
            .rotationEffect(Self.wallAngle)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }

    private func coverID(row: Int, column: Int) -> String? {
        guard !coverIDs.isEmpty else { return nil }
        return coverIDs[(row * Self.wallStride + column) % coverIDs.count]
    }

    private var tint: Color {
        let weekday = Calendar.current.component(.weekday, from: date)
        return Self.dayTints[(weekday - 1) % Self.dayTints.count]
    }

    private static let dayTints: [Color] = [.orange, .indigo, .teal, .pink, .purple, .mint, .red]

    #if os(macOS)
    private static let titleFont = Font.system(size: 40, weight: .heavy)
    private static let inset = Spacing.xxl
    #else
    private static let titleFont = Font.system(.largeTitle, weight: .heavy)
    private static let inset = Spacing.xl
    #endif

    private static let titleTracking: CGFloat = -1
    private static let titleMinimumScale: CGFloat = 0.6
    private static let controlHeight: CGFloat = 44
    private static let playWidth: CGFloat = 168
    private static let shuffleTint = 0.18
    private static let wallColumns: CGFloat = 4.5
    private static let wallRows = 6
    private static let wallStride = 5
    private static let wallGap = Spacing.s
    private static let wallAngle = Angle.degrees(-14)
    private static let wallContrast = 0.85
    private static let wallOpacity = 0.4
    private static let baseDepth = 0.55
    private static let topShade = 0.2
    private static let bottomShade = 0.55
    private static let shadeMiddle = 0.4
}
