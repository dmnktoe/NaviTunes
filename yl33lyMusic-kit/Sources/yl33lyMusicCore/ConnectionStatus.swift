import SwiftUI
import Tokens

extension AppModel.Connection {
    public var statusColor: Color {
        switch self {
        case .online: Palette.success
        case .offline: Palette.warning
        case .unauthorized: Palette.error
        case .unknown: Palette.idle
        }
    }
}
