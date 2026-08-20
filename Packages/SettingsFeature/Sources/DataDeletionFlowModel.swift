import AnalyticsCore
import CoreDomain
import Foundation

public enum DataDeletionFlowState: Hashable, Sendable {
    case idle
    case checking
    case confirmationRequired(hasScheduledFutureAlarms: Bool)
    case deleting
    case completed(DeletionReport)
    case needsAttention(DeletionReport?)
}

public actor DataDeletionFlowModel {
    private let coordinator: any ConfirmedAppDataDeleting
    private var current: DataDeletionFlowState = .idle

    public init(coordinator: any ConfirmedAppDataDeleting) {
        self.coordinator = coordinator
    }

    public func state() -> DataDeletionFlowState { current }

    public func inspectImpact() async -> DataDeletionFlowState {
        current = .checking
        do {
            let hasFuture = try await coordinator.hasScheduledFutureAlarms()
            current = .confirmationRequired(hasScheduledFutureAlarms: hasFuture)
        } catch {
            current = .needsAttention(nil)
        }
        return current
    }

    public func confirmAndDelete() async -> DataDeletionFlowState {
        guard case .confirmationRequired = current else { return current }
        await coordinator.authorizeDeletionAfterUserConfirmation()
        current = .deleting
        do {
            let report = try await coordinator.deleteAllData()
            current = report.isFullSuccess ? .completed(report) : .needsAttention(report)
        } catch {
            current = .needsAttention(nil)
        }
        return current
    }
}
