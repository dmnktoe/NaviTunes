import SwiftUI
import Tokens

public struct DayStamp: View {
    let date: Date

    public init(date: Date) {
        self.date = date
    }

    public var body: some View {
        VStack(spacing: 0) {
            Text(date, format: .dateTime.weekday(.abbreviated))
                .font(.system(size: Self.weekdaySize, weight: .bold))
                .textCase(.uppercase)
                .foregroundStyle(.red)
            Text(date, format: .dateTime.day())
                .font(.system(size: Self.daySize, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.black)
        }
        .frame(width: Self.side, height: Self.side)
        .background(.white, in: .rect(cornerRadius: Self.radius, style: .continuous))
        .elevation(.control)
        .accessibilityHidden(true)
    }

    private static let side: CGFloat = 40
    private static let radius: CGFloat = 9
    private static let weekdaySize: CGFloat = 9
    private static let daySize: CGFloat = 20
}
