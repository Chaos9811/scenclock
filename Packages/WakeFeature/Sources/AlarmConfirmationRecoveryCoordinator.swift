import AlarmCore
import AnalyticsCore
import CoreDomain
import Foundation

public enum AlarmRecoveryAction: String, Hashable, Sendable {
    case retrySameCommand
    case openSystemSettingsThenReconcile
    case manualResolution
    case none
}

public enum AlarmConfirmationState: Hashable, Sendable {
    case idle
    case scheduling
    case scheduled(AlarmScheduleReceipt)
    case failed(error: AppError, action: AlarmRecoveryAction)
}

/// 权限恢复和重试始终复用同一 commandID；只有拿到可核对 Receipt 才成功。
public actor AlarmConfirmationRecoveryCoordinator {
    private let plan: AlarmPlan
    private let commandID: CommandID
    private let alarmCommand: any AlarmPlanCommanding
    private let reconciler: any AlarmReconciling
    private let analytics: any AnalyticsRecording
    private var current: AlarmConfirmationState = .idle

    public init(
        plan: AlarmPlan,
        commandID: CommandID,
        alarmCommand: any AlarmPlanCommanding,
        reconciler: any AlarmReconciling,
        analytics: any AnalyticsRecording
    ) {
        self.plan = plan
        self.commandID = commandID
        self.alarmCommand = alarmCommand
        self.reconciler = reconciler
        self.analytics = analytics
    }

    public func state() -> AlarmConfirmationState { current }

    public func confirm() async -> AlarmConfirmationState {
        current = .scheduling
        do {
            let receipt = try await alarmCommand.confirmAndSchedule(plan, commandID: commandID)
            guard receipt.isConsistent else { throw AppError.alarmSystemMismatch }
            current = .scheduled(receipt)
            await analytics.record(.alarmScheduleOutcome, context: AnalyticsEventContext(outcome: .success))
        } catch let error as AppError {
            current = .failed(error: error, action: Self.action(for: error))
            await analytics.record(.alarmScheduleOutcome, context: AnalyticsEventContext(outcome: .failure))
        } catch {
            current = .failed(error: .alarmSchedulingFailed, action: .retrySameCommand)
        }
        return current
    }

    public func returnedFromSystemSettings() async -> AlarmConfirmationState {
        do {
            let report = try await reconciler.reconcile()
            guard report.isConsistent else {
                current = .failed(error: .alarmSystemMismatch, action: .manualResolution)
                await analytics.record(.permissionRecoveryOutcome, context: AnalyticsEventContext(outcome: .failure))
                return current
            }

            // reconcile 一致只证明本地/系统事实没有冲突，不代表权限已经恢复。
            // 必须以复用同一 commandID 的正式排程结果决定 permission recovery 成败。
            let recovered = await confirm()
            let outcome: AnalyticsOutcomeBucket
            if case .scheduled = recovered {
                outcome = .success
            } else {
                outcome = .failure
            }
            await analytics.record(.permissionRecoveryOutcome, context: AnalyticsEventContext(outcome: outcome))
            return recovered
        } catch let error as AppError {
            current = .failed(error: error, action: Self.action(for: error))
        } catch {
            current = .failed(error: .alarmSystemMismatch, action: .manualResolution)
        }
        await analytics.record(.permissionRecoveryOutcome, context: AnalyticsEventContext(outcome: .failure))
        return current
    }

    public static func action(for error: AppError) -> AlarmRecoveryAction {
        switch error {
        case .alarmPermissionDenied:
            return .openSystemSettingsThenReconcile
        case .alarmSchedulingFailed, .alarmPersistenceFailed:
            return .retrySameCommand
        case .alarmSystemMismatch, .alarmOrphanNeedsAttention, .alarmPlanAlreadyScheduled:
            return .manualResolution
        case .alarmUnsupportedSystem:
            return .none
        default:
            return .none
        }
    }
}
