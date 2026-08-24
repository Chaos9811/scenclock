import AlarmCore
import CoreDomain
import Foundation
import WakeSessionCore

public struct AlarmStopDrainReport: Hashable, Sendable {
    public let reconciliationWasConsistent: Bool
    public let attemptedEventIDs: [AlarmStopEventID]
    public let processedEventIDs: [AlarmStopEventID]
    public let retryPendingEventIDs: [AlarmStopEventID]
    public let needsAttentionEventIDs: [AlarmStopEventID]
    public let inboxPersistenceFailed: Bool

    public init(
        reconciliationWasConsistent: Bool,
        attemptedEventIDs: [AlarmStopEventID],
        processedEventIDs: [AlarmStopEventID],
        retryPendingEventIDs: [AlarmStopEventID],
        needsAttentionEventIDs: [AlarmStopEventID],
        inboxPersistenceFailed: Bool
    ) {
        self.reconciliationWasConsistent = reconciliationWasConsistent
        self.attemptedEventIDs = attemptedEventIDs
        self.processedEventIDs = processedEventIDs
        self.retryPendingEventIDs = retryPendingEventIDs
        self.needsAttentionEventIDs = needsAttentionEventIDs
        self.inboxPersistenceFailed = inboxPersistenceFailed
    }

    public var isComplete: Bool {
        reconciliationWasConsistent
            && retryPendingEventIDs.isEmpty
            && needsAttentionEventIDs.isEmpty
            && !inboxPersistenceFailed
    }
}

/// 系统 Stop 已经独立完成之后，只负责把最小事件投递给既有 WakeSessionCoordinator。
/// 本类型没有 AlarmSystemScheduling 依赖，因此业务失败不可能重新排程、取消或推迟系统闹钟。
public actor AlarmStopInboxCoordinator {
    private enum ProcessingOutcome {
        case processed
        case retryPending
        case needsAttention
        case inboxPersistenceFailed
    }

    private let inbox: any AlarmStopInboxStoring
    private let receiptResolver: any AlarmReceiptResolving
    private let wakeSessionResolver: any WakeSessionResolving
    private let wakeSessionCoordinator: any WakeSessionCoordinating
    private let clock: any ClockProviding
    private let processingLease: TimeInterval

    public init(
        inbox: any AlarmStopInboxStoring,
        receiptResolver: any AlarmReceiptResolving,
        wakeSessionResolver: any WakeSessionResolving,
        wakeSessionCoordinator: any WakeSessionCoordinating,
        clock: any ClockProviding,
        processingLease: TimeInterval = 300
    ) {
        self.inbox = inbox
        self.receiptResolver = receiptResolver
        self.wakeSessionResolver = wakeSessionResolver
        self.wakeSessionCoordinator = wakeSessionCoordinator
        self.clock = clock
        self.processingLease = max(0, processingLease)
    }

    /// 仅记录一个已经由系统完成的 Stop；写入失败会报告持久化失败，但绝不反向影响系统 Stop。
    @discardableResult
    public func recordCompletedSystemStop(_ event: AlarmStopEvent) async throws -> AlarmStopInboxRecord {
        do {
            return try await inbox.enqueue(event)
        } catch {
            throw AppError.alarmPersistenceFailed
        }
    }

    /// 调用方必须先取得 AlarmPlanCoordinator.reconcile() 的报告，再进入本 drain。
    /// 一次 drain 对每个启动时可见记录最多尝试一次；失败记录留给下次生命周期重试。
    public func drain(after reconciliation: AlarmReconciliationReport) async -> AlarmStopDrainReport {
        let candidates: [AlarmStopInboxRecord]
        do {
            candidates = try await inbox.loadRecords().filter {
                $0.state == .pending || $0.state == .processing
            }
        } catch {
            return AlarmStopDrainReport(
                reconciliationWasConsistent: reconciliation.isConsistent,
                attemptedEventIDs: [],
                processedEventIDs: [],
                retryPendingEventIDs: [],
                needsAttentionEventIDs: [],
                inboxPersistenceFailed: true
            )
        }

        var attempted: [AlarmStopEventID] = []
        var processed: [AlarmStopEventID] = []
        var retryPending: [AlarmStopEventID] = []
        var needsAttention: [AlarmStopEventID] = []
        var persistenceFailed = false

        for candidate in candidates {
            let claimed: AlarmStopInboxRecord
            do {
                guard let value = try await inbox.claim(
                    eventID: candidate.eventID,
                    at: clock.now(),
                    processingLease: processingLease
                ) else { continue }
                claimed = value
            } catch {
                persistenceFailed = true
                continue
            }
            attempted.append(claimed.eventID)

            switch await process(claimed) {
            case .processed:
                processed.append(claimed.eventID)
            case .retryPending:
                retryPending.append(claimed.eventID)
            case .needsAttention:
                needsAttention.append(claimed.eventID)
            case .inboxPersistenceFailed:
                persistenceFailed = true
            }
        }

        return AlarmStopDrainReport(
            reconciliationWasConsistent: reconciliation.isConsistent,
            attemptedEventIDs: attempted,
            processedEventIDs: processed,
            retryPendingEventIDs: retryPending,
            needsAttentionEventIDs: needsAttention,
            inboxPersistenceFailed: persistenceFailed
        )
    }

    private func process(_ record: AlarmStopInboxRecord) async -> ProcessingOutcome {
        let receipt: AlarmScheduleReceipt
        do {
            switch try await receiptResolver.resolveReceipt(mainAlarmID: record.mainAlarmID) {
            case .missing:
                return await markNeedsAttention(record, code: .receiptMissing)
            case .ambiguous:
                return await markNeedsAttention(record, code: .receiptAmbiguous)
            case .unique(let value):
                receipt = value
            }
        } catch {
            return await markRetryPending(record, code: .receiptLookupFailed)
        }

        let session: WakeSession
        do {
            switch try await wakeSessionResolver.resolveWakeSession(mainAlarmID: record.mainAlarmID) {
            case .missing:
                return await markNeedsAttention(record, code: .wakeSessionMissing)
            case .ambiguous:
                return await markNeedsAttention(record, code: .wakeSessionAmbiguous)
            case .unique(let value):
                session = value
            }
        } catch {
            return await markRetryPending(record, code: .wakeSessionLookupFailed)
        }

        guard session.alarmPlanID == receipt.alarmPlanID else {
            return await markNeedsAttention(record, code: .wakeSessionMismatch)
        }

        do {
            _ = try await wakeSessionCoordinator.stop(wakeSessionID: session.id)
        } catch {
            return await markRetryPending(record, code: .wakeStopFailed)
        }

        do {
            try await inbox.markProcessed(eventID: record.eventID, at: clock.now())
            return .processed
        } catch {
            // WakeSession stop 本身幂等；processing 租约过期后可以用同 event/command 安全恢复。
            return .inboxPersistenceFailed
        }
    }

    private func markRetryPending(
        _ record: AlarmStopInboxRecord,
        code: AlarmStopInboxErrorCode
    ) async -> ProcessingOutcome {
        do {
            try await inbox.markPendingForRetry(
                eventID: record.eventID,
                at: clock.now(),
                errorCode: code
            )
            return .retryPending
        } catch {
            return .inboxPersistenceFailed
        }
    }

    private func markNeedsAttention(
        _ record: AlarmStopInboxRecord,
        code: AlarmStopInboxErrorCode
    ) async -> ProcessingOutcome {
        do {
            try await inbox.markNeedsAttention(
                eventID: record.eventID,
                at: clock.now(),
                errorCode: code
            )
            return .needsAttention
        } catch {
            return .inboxPersistenceFailed
        }
    }
}

private struct AlarmStopNoOpWakeEventHandler: WakeEventHandling {
    func handle(_ event: WakeEvent) async {}
}

/// App 装配使用的 B-owned runtime；自定义 Stop Intent 仍保持 feature-disabled。
public struct AlarmStopRuntime: Sendable {
    public let coordinator: AlarmStopInboxCoordinator
    public let deletionParticipant: AlarmStopInboxDeletionParticipant

    public init(
        coordinator: AlarmStopInboxCoordinator,
        deletionParticipant: AlarmStopInboxDeletionParticipant
    ) {
        self.coordinator = coordinator
        self.deletionParticipant = deletionParticipant
    }

    public static func jsonBacked(
        directoryURL: URL,
        alarmStore: any AlarmRuntimeStoring,
        clock: any ClockProviding
    ) -> AlarmStopRuntime {
        let inbox = JSONFileAlarmStopInboxStore(
            fileURL: directoryURL.appendingPathComponent("alarm-stop-inbox-v1.json")
        )
        let wakeStore = JSONFileWakeSessionStore(
            fileURL: directoryURL.appendingPathComponent("wake-session-runtime.json")
        )
        let wakeCoordinator = WakeSessionCoordinator(
            store: wakeStore,
            backupScheduler: UnsupportedWakeCheckAlarmScheduler(),
            eventHandler: AlarmStopNoOpWakeEventHandler(),
            clock: clock,
            configuration: .disabled
        )
        let coordinator = AlarmStopInboxCoordinator(
            inbox: inbox,
            receiptResolver: AlarmRuntimeReceiptResolver(store: alarmStore),
            wakeSessionResolver: WakeSessionRuntimeResolver(store: wakeStore),
            wakeSessionCoordinator: wakeCoordinator,
            clock: clock
        )
        return AlarmStopRuntime(
            coordinator: coordinator,
            deletionParticipant: AlarmStopInboxDeletionParticipant(store: inbox)
        )
    }
}
