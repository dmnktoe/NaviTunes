#if os(iOS)
import MarqueeLabel
import SwiftUI

struct MarqueeText: View {
    let text: String
    let style: UIFont.TextStyle
    var weight: UIFont.Weight = .regular
    var color: UIColor = .label

    var body: some View {
        MarqueeLabelView(text: text, style: style, weight: weight, color: color, leadingInset: Self.fade)
            .mask { EdgeFade(length: Self.fade) }
            .padding(.leading, -Self.fade)
    }

    private static let fade: CGFloat = 14
}

private struct EdgeFade: View {
    let length: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: length)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: length)
        }
    }
}

private struct MarqueeLabelView: UIViewRepresentable {
    let text: String
    let style: UIFont.TextStyle
    let weight: UIFont.Weight
    let color: UIColor
    let leadingInset: CGFloat

    func makeUIView(context: Context) -> MarqueeLabel {
        let label = MarqueeLabel(frame: .zero, rate: Self.rate, fadeLength: 0)
        label.type = .continuous
        label.leadingBuffer = leadingInset
        label.trailingBuffer = Self.trailingBuffer
        label.animationDelay = Self.pause
        label.adjustsFontForContentSizeCategory = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    func updateUIView(_ label: MarqueeLabel, context: Context) {
        let base = UIFont.preferredFont(forTextStyle: style, compatibleWith: Self.defaultSize)
        let font = UIFont.systemFont(ofSize: base.pointSize, weight: weight)
        label.font = UIFontMetrics(forTextStyle: style).scaledFont(for: font)
        label.textColor = color
        if label.text != text {
            label.text = text
            label.restartLabel()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView label: MarqueeLabel, context: Context) -> CGSize? {
        let height = label.font.lineHeight.rounded(.up)
        return CGSize(width: proposal.width ?? label.intrinsicContentSize.width, height: height)
    }

    private static let defaultSize = UITraitCollection(preferredContentSizeCategory: .large)
    private static let rate: CGFloat = 30
    private static let trailingBuffer: CGFloat = 40
    private static let pause: CGFloat = 2.5
}
#endif
