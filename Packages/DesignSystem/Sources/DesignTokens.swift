import Foundation

public enum DesignSpacing {
    public static let compact: Double = 8
    public static let standard: Double = 16
    public static let generous: Double = 24
    public static let section: Double = 32
}

public enum DesignMetric {
    /// Apple 平台的最小可交互区域。
    public static let minimumHitTarget: Double = 44
    public static let primaryActionHeight: Double = 56
    public static let cornerRadius: Double = 18
}

public enum SemanticColorToken: String, Codable, Sendable, CaseIterable {
    case canvas
    case elevatedSurface
    case primaryText
    case secondaryText
    case accent
    case success
    case warning
    case critical
}

public enum TypographyToken: String, Codable, Sendable, CaseIterable {
    case wakeTime
    case title
    case body
    case supporting
    case action
}

public enum AccessibleStateCue: String, Codable, Sendable {
    case iconAndLabel
    case labelAndShape
}
