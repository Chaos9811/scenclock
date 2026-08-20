import CoreDomain
import Foundation

/// App 装配层用闭包连接 AlarmCore，避免 AnalyticsCore 反向依赖系统适配模块。
public struct ScheduledAlarmDeletionActions: Sendable {
    public let hasScheduledFutureAlarms: @Sendable () async throws -> Bool
    public let cancelReconcileAndDeleteLocalReferences: @Sendable () async -> ParticipantDeletionResult

    public init(
        hasScheduledFutureAlarms: @escaping @Sendable () async throws -> Bool,
        cancelReconcileAndDeleteLocalReferences: @escaping @Sendable () async -> ParticipantDeletionResult
    ) {
        self.hasScheduledFutureAlarms = hasScheduledFutureAlarms
        self.cancelReconcileAndDeleteLocalReferences = cancelReconcileAndDeleteLocalReferences
    }
}

public protocol ConfirmedAppDataDeleting: AppDataDeleting {
    func authorizeDeletionAfterUserConfirmation() async
}

/// 跨 A/B participant 的唯一删除协调器。
public actor AppDataDeletionCoordinator: ConfirmedAppDataDeleting {
    private let alarmActions: ScheduledAlarmDeletionActions
    private let participants: [any AppDataDeletionParticipant]
    private var userConfirmedScheduledAlarmImpact = false

    public init(
        alarmActions: ScheduledAlarmDeletionActions,
        participants: [any AppDataDeletionParticipant]
    ) {
        self.alarmActions = alarmActions
        self.participants = participants
    }

    public func hasScheduledFutureAlarms() async throws -> Bool {
        try await alarmActions.hasScheduledFutureAlarms()
    }

    /// SettingsFeature 只有在展示影响并收到用户确认后才能调用。
    public func authorizeDeletionAfterUserConfirmation() async {
        userConfirmedScheduledAlarmImpact = true
    }

    public func deleteAllData() async throws -> DeletionReport {
        let hasFutureAlarms = try await alarmActions.hasScheduledFutureAlarms()
        guard !hasFutureAlarms || userConfirmedScheduledAlarmImpact else {
            throw AppError.conflict(reason: "scheduledAlarmDeletionRequiresConfirmation")
        }
        userConfirmedScheduledAlarmImpact = false

        let alarmResult = await alarmActions.cancelReconcileAndDeleteLocalReferences()
        guard alarmResult.status == .succeeded else {
            // 系统取消未核对成功时，保留其余本地引用以便恢复重试。
            return DeletionReport(results: [alarmResult])
        }

        var results = [alarmResult]
        for participant in participants {
            results.append(await participant.deleteAllOwnedData())
        }
        return DeletionReport(results: results)
    }
}

/// 将任意 B 侧异步删除动作包装为冻结 participant。
public struct ClosureDeletionParticipant: AppDataDeletionParticipant {
    public let participantID: String
    private let operation: @Sendable () async -> ParticipantDeletionResult

    public init(
        participantID: String,
        operation: @escaping @Sendable () async -> ParticipantDeletionResult
    ) {
        self.participantID = participantID
        self.operation = operation
    }

    public func deleteAllOwnedData() async -> ParticipantDeletionResult {
        let result = await operation()
        guard result.participantID == participantID else {
            return ParticipantDeletionResult(
                participantID: participantID,
                status: .failed,
                deletedRecordCount: 0
            )
        }
        return result
    }
}
