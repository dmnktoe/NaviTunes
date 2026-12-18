import SwiftUI
import Tokens

public struct NoticeLabel: View {
    let systemImage: String
    let title: String
    let message: String
    let tint: Color
    let actionTitle: String?
    let actionSystemImage: String?
    let action: () -> Void

    public init(
        systemImage: String, title: String, message: String, tint: Color,
        actionTitle: String? = nil, actionSystemImage: String? = nil, action: @escaping () -> Void = {}
    ) {
        self.systemImage = systemImage
        self.title = title
        self.message = message
        self.tint = tint
        self.actionTitle = actionTitle
        self.actionSystemImage = actionSystemImage
        self.action = action
    }

    public var body: some View {
        HStack(spacing: Spacing.m) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
                .frame(width: Self.badge, height: Self.badge)
                .background(tint.opacity(Self.badgeOpacity), in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                if !message.isEmpty {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if let actionTitle, let actionSystemImage {
                Button(action: action) {
                    Label(actionTitle, systemImage: actionSystemImage)
                        .labelStyle(.iconOnly)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(tint)
                        .frame(width: Self.badge, height: Self.badge)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .help(actionTitle)
            } else if let actionTitle {
                Button(actionTitle, action: action)
                    .font(.footnote.weight(.semibold))
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private static let badge: CGFloat = 34
    private static let badgeOpacity = 0.16
}
