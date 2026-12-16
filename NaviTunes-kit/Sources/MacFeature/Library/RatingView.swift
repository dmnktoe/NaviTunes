#if os(macOS)
import NaviTunesCore
import SwiftUI

/// Five clickable stars, as in the iTunes song list.
/// A click on star n rates n; a click on the current rating removes it.
struct RatingView: View {
    let rating: Int
    let onChange: (Int) -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 1) {
            ForEach(1...5, id: \.self) { value in
                Button {
                    onChange(value == rating ? 0 : value)
                } label: {
                    star(value)
                        .frame(width: 13, height: 16)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rating")
        .accessibilityValue(rating == 0 ? String(localized: "None") : String(localized: "\(rating) of 5 stars"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onChange(min(rating + 1, 5))
            case .decrement: onChange(max(rating - 1, 0))
            @unknown default: break
            }
        }
        .help(rating == 0 ? String(localized: "Rate") : String(localized: "\(rating) of 5 stars"))
    }

    @ViewBuilder
    private func star(_ value: Int) -> some View {
        if value <= rating {
            Image(systemName: "star.fill")
                .font(.system(size: 10))
        } else {
            // Empty slots only appear under the pointer; otherwise the column would look busy.
            Circle()
                .frame(width: 3, height: 3)
                .foregroundStyle(.tertiary)
                .opacity(isHovering ? 1 : 0)
        }
    }
}

/// Heart that toggles the favorite.
struct FavoriteButton: View {
    let isStarred: Bool
    let onChange: (Bool) -> Void

    @State private var isHovering = false

    var body: some View {
        Button {
            onChange(!isStarred)
        } label: {
            Image(systemName: isStarred ? "heart.fill" : "heart")
                .font(.system(size: 10))
                .foregroundStyle(isStarred ? AnyShapeStyle(.pink) : AnyShapeStyle(.tertiary))
                .opacity(isStarred || isHovering ? 1 : 0)
                .frame(width: 18, height: 16)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel("Favorite")
        .accessibilityValue(isStarred ? String(localized: "Yes") : String(localized: "No"))
        .help(isStarred ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites"))
    }
}
#endif
