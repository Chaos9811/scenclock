import CoreDomain
import Foundation

public struct AlarmReconciliationReport: Hashable, Sendable {
    public let localAlarmIDsMissingFromSystem: Set<MainAlarmID>
    public let systemAlarmIDsMissingLocally: Set<MainAlarmID>
    public let unresolvedRecoveryRecords: [AlarmRecoveryRecord]

    public init(
        localAlarmIDsMissingFromSystem: Set<MainAlarmID>,
        systemAlarmIDsMissingLocally: Set<MainAlarmID>,
        unresolvedRecoveryRecords: [AlarmRecoveryRecord]
    ) {
        self.localAlarmIDsMissingFromSystem = localAlarmIDsMissingFromSystem
        self.systemAlarmIDsMissingLocally = systemAlarmIDsMissingLocally
        self.unresolvedRecoveryRecords = unresolvedRecoveryRecords
    }

    public var isConsistent: Bool {
        localAlarmIDsMissingFromSystem.isEmpty
            && systemAlarmIDsMissingLocally.isEmpty
            && unresolvedRecoveryRecords.isEmpty
    }
}

public protocol AlarmReconciling: Sendable {
    func reconcile() async throws -> AlarmReconciliationReport
}

public struct AlarmCancellationReceipt: Hashable, Sendable {
    public let alarmPlanID: AlarmPlanID
    public let mainAlarmID: MainAlarmID
    public let cancelledAt: Date

    public init(alarmPlanID: AlarmPlanID, mainAlarmID: MainAlarmID, cancelledAt: Date) {
        self.alarmPlanID = alarmPlanID
        self.mainAlarmID = mainAlarmID
        self.cancelledAt = cancelledAt
    }
}

/// confirm/schedule/cancel/reconcile 的唯一业务协调器。
public actor AlarmPlanCoordinator: AlarmPlanCommanding, AlarmReconciling {
    private struct InFlightConfirmation {
        let token: UUID
        let commandID: CommandID
        let task: Task<AlarmScheduleReceipt, Error>
    }

    private let scheduler: any AlarmSystemScheduling
    private let store: any AlarmRuntimeStoring
    private let recoveryStore: any AlarmRecoveryStoring
    private let clock: any ClockProviding
    /// 即使恢复记录落盘失败，也在当前进程内阻止盲目重试。
    private var volatileOrphans: [CommandID: AlarmRecoveryRecord] = [:]
    /// Swift actor 在 await 处允许重入；显式合并同一计划的确认事务，避免两个调用都在
    /// Receipt 落盘前观察到“尚未排程”并各自创建系统闹钟。
    private var inFlightConfirmations: [AlarmPlanID: InFlightConfirmation] = [:]

    public init(
        scheduler: any AlarmSystemScheduling,
        store: any AlarmRuntimeStoring,
        recoveryStore: any AlarmRecoveryStoring,
        clock: any ClockProviding
    ) {
        self.scheduler = scheduler
        self.store = store
        self.recoveryStore = recoveryStore
        self.clock = clock
    }

    public func confirmAndSchedule(
        _ plan: AlarmPlan,
        commandID: CommandID
    ) async throws -> AlarmScheduleReceipt {
        if let inFlight = inFlightConfirmations[plan.id] {
            guard inFlight.commandID == commandID else {
                throw AppError.alarmPlanAlreadyScheduled(plan.id)
            }
            return try await awaitConfirmation(inFlight, alarmPlanID: plan.id)
        }

        let token = UUID()
        let task = Task {
            try await performConfirmAndSchedule(plan, commandID: commandID)
        }
        let inFlight = InFlightConfirmation(
            token: token,
            commandID: commandID,
            task: task
        )
        inFlightConfirmations[plan.id] = inFlight
        return try await awaitConfirmation(inFlight, alarmPlanID: plan.id)
    }

    private func awaitConfirmation(
        _ inFlight: InFlightConfirmation,
        alarmPlanID: AlarmPlanID
    ) async throws -> AlarmScheduleReceipt {
        defer {
            if inFlightConfirmations[alarmPlanID]?.token == inFlight.token {
                inFlightConfirmations.removeValue(forKey: alarmPlanID)
            }
        }
        return try await inFlight.task.value
    }

    private func performConfirmAndSchedule(
        _ plan: AlarmPlan,
        commandID: CommandID
    ) async throws -> AlarmScheduleReceipt {
        let existingReceipt: AlarmScheduleReceipt?
        do {
            existingReceipt = try await store.loadReceipt(alarmPlanID: plan.id)
            let persistedRecovery = try await recoveryStore.loadRecoveryRecords()
            if persistedRecovery.contains(where: {
                $0.alarmPlanID == plan.id && $0.state == .orphanNeedsAttention
            }) || volatileOrphans.values.contains(where: { $0.alarmPlanID == plan.id }) {
                throw AppError.alarmOrphanNeedsAttention
            }
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError.alarmPersistenceFailed
        }

        // Existing durable receipts keep their idempotent recovery path. A new system alarm,
        // however, must still be in the future at the final runtime boundary; a confirmation
        // screen may have remained open past its originally valid wake time.
        if existingReceipt == nil, plan.wakeAt <= clock.now() {
            throw AppError.invalidInput(fieldName: "wakeAt")
        }

        try await ensureAuthorization()

        // 正式确认获得授权后，先核对系统与本地事实。这样 App 重启、权限恢复或
        // 同 commandID 重试都不会仅凭旧 Receipt 返回成功或盲目重复排程。
        let reconciliation = try await reconcile()
        guard reconciliation.isConsistent else {
            if !reconciliation.unresolvedRecoveryRecords.isEmpty {
                throw AppError.alarmOrphanNeedsAttention
            }
            throw AppError.alarmSystemMismatch
        }

        if let existingReceipt {
            guard existingReceipt.commandID == commandID else {
                throw AppError.alarmPlanAlreadyScheduled(plan.id)
            }
            return existingReceipt
        }

        // Authorization UI and reconcile both suspend. Re-check at the final system boundary so
        // a plan that expired while either operation waited can never reach AlarmKit scheduling.
        guard plan.wakeAt > clock.now() else {
            throw AppError.invalidInput(fieldName: "wakeAt")
        }

        let systemAlarm: SystemScheduledAlarm
        do {
            systemAlarm = try await scheduler.scheduleMainAlarm(for: plan)
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError.alarmSchedulingFailed
        }

        let receipt = AlarmScheduleReceipt(
            alarmPlanID: plan.id,
            mainAlarmID: systemAlarm.mainAlarmID,
            commandID: commandID,
            scheduledAt: clock.now(),
            state: .scheduled,
            didFallBackToSystemDefaultSound: systemAlarm.didFallBackToSystemDefaultSound,
            wakeCheck: plan.wakeCheckPolicy == .disabled ? .notApplicable : .behindFeatureFlagDisabled,
            protectionLocalActive: plan.importantDayProtection.localProtectionIsActive,
            protectionRemoteCompanion: .notImplementedInMVP
        )

        do {
            try await store.store(plan, receipt: receipt)
            return receipt
        } catch {
            try await compensatePersistenceFailure(
                plan: plan,
                commandID: commandID,
                mainAlarmID: systemAlarm.mainAlarmID
            )
        }
    }

    private func ensureAuthorization() async throws {
        switch await scheduler.authorizationState() {
        case .authorized:
            return
        case .denied:
            throw AppError.alarmPermissionDenied
        case .unsupported:
            throw AppError.alarmUnsupportedSystem
        case .notDetermined:
            do {
                let result = try await scheduler.requestAuthorization()
                guard result == .authorized else {
                    throw result == .unsupported
                        ? AppError.alarmUnsupportedSystem
                        : AppError.alarmPermissionDenied
                }
            } catch let error as AppError {
                throw error
            } catch {
                throw AppError.alarmPermissionDenied
            }
        }
    }

    private func compensatePersistenceFailure(
        plan: AlarmPlan,
        commandID: CommandID,
        mainAlarmID: MainAlarmID
    ) async throws -> Never {
        let createdAt = clock.now()
        do {
            try await scheduler.cancelMainAlarm(id: mainAlarmID)
        } catch {
            let orphan = AlarmRecoveryRecord(
                alarmPlanID: plan.id,
                commandID: commandID,
                mainAlarmID: mainAlarmID,
                createdAt: createdAt,
                state: .orphanNeedsAttention
            )
            volatileOrphans[commandID] = orphan
            try? await recoveryStore.storeRecoveryRecord(orphan)
            throw AppError.alarmOrphanNeedsAttention
        }

        let record = AlarmRecoveryRecord(
            alarmPlanID: plan.id,
            commandID: commandID,
            mainAlarmID: mainAlarmID,
            createdAt: createdAt,
            state: .compensatedFailure
        )
        try? await recoveryStore.storeRecoveryRecord(record)
        throw AppError.alarmPersistenceFailed
    }

    public func reconcile() async throws -> AlarmReconciliationReport {
        let localReceipts: [AlarmScheduleReceipt]
        let systemIDs: Set<MainAlarmID>
        var recovery: [AlarmRecoveryRecord]
        do {
            localReceipts = try await store.loadAllReceipts()
            systemIDs = try await scheduler.scheduledMainAlarmIDs()
            recovery = try await recoveryStore.loadRecoveryRecords()
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError.alarmSystemMismatch
        }

        let localIDs = Set(localReceipts.map(\.mainAlarmID))
        var unresolved: [AlarmRecoveryRecord] = []
        for record in recovery {
            switch record.state {
            case .compensatedFailure:
                if systemIDs.contains(record.mainAlarmID) {
                    unresolved.append(record)
                } else {
                    try await removeResolvedRecoveryRecord(commandID: record.commandID)
                }
            case .orphanNeedsAttention:
                if systemIDs.contains(record.mainAlarmID) {
                    unresolved.append(record)
                } else {
                    try await removeResolvedRecoveryRecord(commandID: record.commandID)
                    volatileOrphans.removeValue(forKey: record.commandID)
                }
            }
        }
        for orphan in Array(volatileOrphans.values) {
            if systemIDs.contains(orphan.mainAlarmID) {
                if !unresolved.contains(where: { $0.commandID == orphan.commandID }) {
                    unresolved.append(orphan)
                }
            } else {
                volatileOrphans.removeValue(forKey: orphan.commandID)
            }
        }

        let knownRecoveryIDs = Set(unresolved.map(\.mainAlarmID))
        return AlarmReconciliationReport(
            localAlarmIDsMissingFromSystem: localIDs.subtracting(systemIDs),
            systemAlarmIDsMissingLocally: systemIDs.subtracting(localIDs).subtracting(knownRecoveryIDs),
            unresolvedRecoveryRecords: unresolved.sorted { $0.createdAt < $1.createdAt }
        )
    }

    private func removeResolvedRecoveryRecord(commandID: CommandID) async throws {
        do {
            try await recoveryStore.removeRecoveryRecord(commandID: commandID)
        } catch let error as AppError {
            throw error
        } catch {
            // 清理失败时不能把 reconcile 报成成功，否则后续确认可能绕过仍在磁盘上的
            // 恢复记录。保留记录并要求同 commandID 在持久化恢复后重试。
            throw AppError.alarmPersistenceFailed
        }
    }

    /// 用户显式取消：系统取消并查询确认后才移除本地引用。
    public func cancelScheduledPlan(alarmPlanID: AlarmPlanID) async throws -> AlarmCancellationReceipt {
        let receipt: AlarmScheduleReceipt
        do {
            guard let stored = try await store.loadReceipt(alarmPlanID: alarmPlanID) else {
                throw AppError.notFound(entity: "alarmPlan")
            }
            receipt = stored
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError.alarmPersistenceFailed
        }

        do {
            try await scheduler.cancelMainAlarm(id: receipt.mainAlarmID)
            let remaining = try await scheduler.scheduledMainAlarmIDs()
            guard !remaining.contains(receipt.mainAlarmID) else {
                throw AppError.alarmSystemMismatch
            }
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError.alarmSystemMismatch
        }

        do {
            try await store.removePlan(alarmPlanID: alarmPlanID)
        } catch {
            // 系统已取消但本地删除失败；保留本地记录并由 reconcile 报告 mismatch。
            throw AppError.alarmPersistenceFailed
        }
        return AlarmCancellationReceipt(
            alarmPlanID: alarmPlanID,
            mainAlarmID: receipt.mainAlarmID,
            cancelledAt: clock.now()
        )
    }

    public func hasScheduledFutureAlarms() async throws -> Bool {
        let now = clock.now()
        if try await store.loadScheduledPlans().contains(where: { $0.wakeAt > now }) {
            return true
        }
        return !(try await recoveryStore.loadRecoveryRecords()).isEmpty || !volatileOrphans.isEmpty
    }

    /// 删除前的安全步骤。任何取消失败都保留全部本地引用，供重试/reconcile。
    public func cancelAllForDataDeletion() async -> ParticipantDeletionResult {
        do {
            let report = try await reconcile()
            guard report.systemAlarmIDsMissingLocally.isEmpty else {
                return ParticipantDeletionResult(
                    participantID: "dev-b-alarm-runtime",
                    status: .failed,
                    deletedRecordCount: 0
                )
            }
            let receipts = try await store.loadAllReceipts()
            for receipt in receipts {
                try await scheduler.cancelMainAlarm(id: receipt.mainAlarmID)
            }
            for record in report.unresolvedRecoveryRecords {
                try await scheduler.cancelMainAlarm(id: record.mainAlarmID)
            }
            let targetIDs = Set(receipts.map(\.mainAlarmID))
                .union(report.unresolvedRecoveryRecords.map(\.mainAlarmID))
            let remainingIDs = try await scheduler.scheduledMainAlarmIDs()
            guard targetIDs.isDisjoint(with: remainingIDs) else {
                return ParticipantDeletionResult(
                    participantID: "dev-b-alarm-runtime",
                    status: .failed,
                    deletedRecordCount: 0
                )
            }
            let count = try await store.deleteAllAlarmRecords()
                + (try await recoveryStore.deleteAllRecoveryRecords())
            volatileOrphans.removeAll()
            return ParticipantDeletionResult(
                participantID: "dev-b-alarm-runtime",
                status: .succeeded,
                deletedRecordCount: count
            )
        } catch {
            return ParticipantDeletionResult(
                participantID: "dev-b-alarm-runtime",
                status: .failed,
                deletedRecordCount: 0
            )
        }
    }
}
