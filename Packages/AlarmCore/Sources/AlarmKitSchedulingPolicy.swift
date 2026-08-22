import CoreDomain
import Foundation

/// AlarmKit presentation choices expressed without framework types so the one-action rule is
/// testable on every SwiftPM platform.
enum AlarmKitSecondaryActionPolicy: Equatable, Sendable {
    case snooze(duration: TimeInterval)
    case openApp
}

enum AlarmKitSchedulingPolicy {
    /// MVP implementation default. AlarmKit requires a concrete post-alert countdown duration.
    static let dailySnoozeDuration: TimeInterval = 9 * 60

    static func secondaryAction(for ringMode: RingMode) -> AlarmKitSecondaryActionPolicy {
        switch ringMode {
        case .daily:
            return .snooze(duration: dailySnoozeDuration)
        case .importantDay:
            return .openApp
        }
    }
}
