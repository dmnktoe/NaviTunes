import Foundation

/// Upper limit for the bit rate of streamed songs. Downloaded songs always play from their file.
public nonisolated enum StreamingQuality: Int, CaseIterable, Identifiable, Sendable {
    case original = 0
    case kbps320 = 320
    case kbps256 = 256
    case kbps192 = 192
    case kbps128 = 128

    public var id: Int { rawValue }

    /// The limit in kbit/s, `nil` for the original.
    public var maxBitRate: Int? { self == .original ? nil : rawValue }

    public var title: String {
        switch self {
        case .original: String(localized: "Original")
        default: String(localized: "\(rawValue) kbps")
        }
    }

    /// The stored setting; unknown values count as the original.
    public init(storedValue: Int) {
        self = StreamingQuality(rawValue: storedValue) ?? .original
    }
}
