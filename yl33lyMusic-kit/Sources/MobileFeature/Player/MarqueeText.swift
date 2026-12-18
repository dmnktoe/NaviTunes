#if os(iOS)
import MarqueeLabel
import SwiftUI

struct MarqueeText: UIViewRepresentable {
    let text: String
    let style: UIFont.TextStyle
    var weight: UIFont.Weight = .regular
    var color: UIColor = .label

    func makeUIView(context: Context) -> MarqueeLabel {
        let label = MarqueeLabel(frame: .zero, rate: Self.rate, fadeLength: Self.fadeLength)
        label.type = .continuous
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
    private static let fadeLength: CGFloat = 12
    private static let trailingBuffer: CGFloat = 40
    private static let pause: CGFloat = 2.5
}
#endif
