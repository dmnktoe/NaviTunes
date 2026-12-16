import SwiftUI

/// Fünf Sterne zum Anklicken, wie in der Titelliste von iTunes.
/// Ein Klick auf Stern n bewertet mit n; ein Klick auf die aktuelle Bewertung entfernt sie.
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
        .accessibilityLabel("Bewertung")
        .accessibilityValue(rating == 0 ? "Keine" : "\(rating) von 5 Sternen")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onChange(min(rating + 1, 5))
            case .decrement: onChange(max(rating - 1, 0))
            @unknown default: break
            }
        }
        .help(rating == 0 ? "Bewerten" : "\(rating) von 5 Sternen")
    }

    @ViewBuilder
    private func star(_ value: Int) -> some View {
        if value <= rating {
            Image(systemName: "star.fill")
                .font(.system(size: 10))
        } else {
            // Leere Plätze erscheinen erst unter dem Mauszeiger, sonst bliebe die Spalte unruhig.
            Circle()
                .frame(width: 3, height: 3)
                .foregroundStyle(.tertiary)
                .opacity(isHovering ? 1 : 0)
        }
    }
}

/// Herz zum Umschalten des Favoriten.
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
        .accessibilityLabel("Favorit")
        .accessibilityValue(isStarred ? "Ja" : "Nein")
        .help(isStarred ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen")
    }
}
