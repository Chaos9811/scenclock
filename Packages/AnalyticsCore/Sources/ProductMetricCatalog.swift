import CoreDomain
import Foundation

public enum ReliabilityIncident: String, Codable, Sendable, CaseIterable {
    case missedSchedule
    case duplicateSchedule
    case wrongDate
    case wrongTimeZone
    case silentDelay
    case falseSuccess
    case unrecoverableMismatch
}

public enum ProductMetric: String, Codable, Sendable, CaseIterable {
    case firstConfirmationDuration
    case suggestedTimeDirectConfirmationRate
    case weeklySuccessfulImportantMornings
    case wakeCheckCompletionRate
    case severeReliabilityIncidentCount
}

public struct ProductMetricDefinition: Hashable, Sendable {
    public let metric: ProductMetric
    public let numeratorEvents: Set<AnalyticsEvent>
    public let denominatorEvents: Set<AnalyticsEvent>
    public let usesOnlyBucketedContext: Bool

    public init(
        metric: ProductMetric,
        numeratorEvents: Set<AnalyticsEvent>,
        denominatorEvents: Set<AnalyticsEvent>,
        usesOnlyBucketedContext: Bool = true
    ) {
        self.metric = metric
        self.numeratorEvents = numeratorEvents
        self.denominatorEvents = denominatorEvents
        self.usesOnlyBucketedContext = usesOnlyBucketedContext
    }
}

public enum ProductMetricCatalog {
    public static let definitions: [ProductMetricDefinition] = [
        ProductMetricDefinition(
            metric: .firstConfirmationDuration,
            numeratorEvents: [.planConfirmed],
            denominatorEvents: [.onboardingCompleted]
        ),
        ProductMetricDefinition(
            metric: .suggestedTimeDirectConfirmationRate,
            numeratorEvents: [.planConfirmed],
            denominatorEvents: [.planSuggested]
        ),
        ProductMetricDefinition(
            metric: .weeklySuccessfulImportantMornings,
            numeratorEvents: [.awakeConfirmed],
            denominatorEvents: [.alarmTriggered]
        ),
        ProductMetricDefinition(
            metric: .wakeCheckCompletionRate,
            numeratorEvents: [.awakeConfirmed],
            denominatorEvents: [.wakeCheckShown]
        ),
        ProductMetricDefinition(
            metric: .severeReliabilityIncidentCount,
            numeratorEvents: [.reconcileMismatch, .alarmScheduleOutcome],
            denominatorEvents: []
        ),
    ]
}
