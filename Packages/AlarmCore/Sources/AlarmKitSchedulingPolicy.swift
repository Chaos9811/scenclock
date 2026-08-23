import CoreDomain
import Foundation

/// AlarmKit presentation choices expressed without framework types so the one-action rule is
/// testable on every SwiftPM platform.
enum AlarmKitSecondaryActionPolicy: Equatable, Sendable {
    case snooze(duration: TimeInterval)
    case openApp
}

enum AlarmKitSchedulingPolicy {
    /// Accepted MVP product rule: daily Snooze is exactly nine minutes.
    /// Source: PR #4 review 5001652402 / ADR-0001 (2026-08-23).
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
