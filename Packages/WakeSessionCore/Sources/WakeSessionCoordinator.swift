import CoreDomain
import Foundation

public struct WakeCheckRuntimeConfiguration: Hashable, Sendable {
    public let isBackupAlarmEnabled: Bool
    public let interval: TimeInterval

    public init(isBackupAlarmEnabled: Bool = false, interval: TimeInterval = 180) {
        self.isBackupAlarmEnabled = isBackupAlarmEnabled
        self.interval = max(0, interval)
    }

    public static let disabled = WakeCheckRuntimeConfiguration()
}

public protocol WakeCheckAlarmScheduling: Sendable {
    func scheduleBackupAlarm(
        wakeSessionID: WakeSessionID,
        mainAlarmID: MainAlarmID,
        fireAt: Date
    ) async throws -> WakeCheckAlarmID
    /// 取消必须幂等。
    func cancelBackupAlarm(id: WakeCheckAlarmID) async throws
}

public struct UnsupportedWakeCheckAlarmScheduler: WakeCheckAlarmScheduling {
    public init() {}
    public func scheduleBackupAlarm(
        wakeSessionID: WakeSessionID,
        mainAlarmID: MainAlarmID,
        fireAt: Date
    ) async throws -> WakeCheckAlarmID {
        throw AppError.alarmUnsupportedSystem
    }
    public func cancelBackupAlarm(id: WakeCheckAlarmID) async throws {
        throw AppError.alarmUnsupportedSystem
    }
}

public protocol WakeSessionCoordinating: Sendable {
    func restoreActiveSession() async throws -> WakeSession?
    func stop(wakeSessionID: WakeSessionID) async throws -> WakeSession
    func confirmAwake(wakeSessionID: WakeSessionID) async throws -> WakeSession
    func handleWakeCheckTimeout(wakeSessionID: WakeSessionID) async throws -> WakeSession
    func complete(wakeSessionID: WakeSessionID) async throws -> WakeSession
    func cancel(wakeSessionID: WakeSessionID) async throws -> WakeSession
}

public actor WakeSessionCoordinator: WakeSessionCoordinating {
    private let store: any WakeSessionRuntimeStoring
    private let backupScheduler: any WakeCheckAlarmScheduling
    private let eventHandler: any WakeEventHandling
    private let clock: any ClockProviding
    private let configuration: WakeCheckRuntimeConfiguration

    public init(
        store: any WakeSessionRuntimeStoring,
        backupScheduler: any WakeCheckAlarmScheduling,
        eventHandler: any WakeEventHandling,
        clock: any ClockProviding,
        configuration: WakeCheckRuntimeConfiguration = .disabled
    ) {
        self.store = store
        self.backupScheduler = backupScheduler
        self.eventHandler = eventHandler
        self.clock = clock
        self.configuration = configuration
    }

    public func startSession(
        id: WakeSessionID,
        alarmPlanID: AlarmPlanID,
        mainAlarmID: MainAlarmID
    ) async throws -> WakeSession {
        if let existing = try await store.load(wakeSessionID: id) { return existing }
        if let active = try await store.loadActiveSession() {
            if active.mainAlarmID == mainAlarmID { return active }
            throw AppError.conflict(reason: "anotherWakeSessionIsActive")
        }
        let session = WakeSession(
            id: id,
            alarmPlanID: alarmPlanID,
            mainAlarmID: mainAlarmID,
            triggeredAt: clock.now()
        )
        try await store.store(session)
        await eventHandler.handle(WakeEvent(
            kind: .alarmDidRing,
            mainAlarmID: mainAlarmID,
            wakeSessionID: id,
            occurredAt: session.triggeredAt
        ))
        return session
    }

    public func restoreActiveSession() async throws -> WakeSession? {
        try await store.loadActiveSession()
    }

    public func stop(wakeSessionID: WakeSessionID) async throws -> WakeSession {
        var session = try await requiredSession(wakeSessionID)
        if session.state == .stoppedPendingCheck {
            try await ensureBackupScheduledIfEnabled(session: &session)
            return session
        }
        if [.awakeConfirmed, .completed, .cancelled].contains(session.state) {
            return session
        }
        guard let next = WakeSessionMachine.transition(from: session.state, on: .alarmStopped) else {
            throw AppError.conflict(reason: "invalidWakeSessionTransition")
        }
        session.state = next
        let stoppedAt = session.stoppedAt ?? clock.now()
        session.stoppedAt = stoppedAt
        try await store.store(session)

        await eventHandler.handle(WakeEvent(
            kind: .alarmDidStop,
            mainAlarmID: session.mainAlarmID,
            wakeSessionID: session.id,
            occurredAt: stoppedAt
        ))

        try await ensureBackupScheduledIfEnabled(session: &session)
        return session
    }

    public func confirmAwake(wakeSessionID: WakeSessionID) async throws -> WakeSession {
        var session = try await requiredSession(wakeSessionID)
        if session.state == .cancelled { return session }

        if session.state != .awakeConfirmed && session.state != .completed {
            guard let next = WakeSessionMachine.transition(from: session.state, on: .awakeConfirmed) else {
                throw AppError.conflict(reason: "invalidWakeSessionTransition")
            }
            session.state = next
            session.awakeConfirmedAt = session.awakeConfirmedAt ?? clock.now()
            try await store.store(session)
        }

        if let backupID = session.wakeCheckAlarmID {
            do {
                try await backupScheduler.cancelBackupAlarm(id: backupID)
                session.wakeCheckAlarmID = nil
                try await store.store(session)
            } catch {
                // 保留系统引用，让同一操作重试时继续安全取消。
                throw AppError.alarmSystemMismatch
            }
        }

        await eventHandler.handle(WakeEvent(
            kind: .wakeDidConfirm,
            mainAlarmID: session.mainAlarmID,
            wakeSessionID: session.id,
            occurredAt: session.awakeConfirmedAt ?? clock.now()
        ))
        return session
    }

    public func handleWakeCheckTimeout(wakeSessionID: WakeSessionID) async throws -> WakeSession {
        var session = try await requiredSession(wakeSessionID)
        if session.state == .backupRinging || [.awakeConfirmed, .completed, .cancelled].contains(session.state) {
            return session
        }
        guard configuration.isBackupAlarmEnabled, session.wakeCheckAlarmID != nil else {
            // 未经真机验证的第二闹钟 flag 关闭时，不伪造 BackupRinging。
            return session
        }
        guard let next = WakeSessionMachine.transition(from: session.state, on: .wakeCheckTimedOut) else {
            throw AppError.conflict(reason: "invalidWakeSessionTransition")
        }
        session.state = next
        try await store.store(session)
        await eventHandler.handle(WakeEvent(
            kind: .wakeCheckDidTimeout,
            mainAlarmID: session.mainAlarmID,
            wakeSessionID: session.id,
            occurredAt: clock.now()
        ))
        return session
    }

    public func escalate(wakeSessionID: WakeSessionID) async throws -> WakeSession {
        var session = try await requiredSession(wakeSessionID)
        if session.state == .escalated || session.state == .completed { return session }
        guard let next = WakeSessionMachine.transition(from: session.state, on: .escalated) else {
            throw AppError.conflict(reason: "invalidWakeSessionTransition")
        }
        session.state = next
        try await store.store(session)
        return session
    }

    public func complete(wakeSessionID: WakeSessionID) async throws -> WakeSession {
        var session = try await requiredSession(wakeSessionID)
        if session.state == .completed || session.state == .cancelled { return session }
        guard let next = WakeSessionMachine.transition(from: session.state, on: .completed) else {
            throw AppError.conflict(reason: "invalidWakeSessionTransition")
        }
        session.state = next
        try await store.store(session)
        return session
    }

    public func cancel(wakeSessionID: WakeSessionID) async throws -> WakeSession {
        var session = try await requiredSession(wakeSessionID)
        if session.state == .cancelled || session.state == .completed { return session }
        if let backupID = session.wakeCheckAlarmID {
            do {
                try await backupScheduler.cancelBackupAlarm(id: backupID)
                session.wakeCheckAlarmID = nil
            } catch {
                throw AppError.alarmSystemMismatch
            }
        }
        guard let next = WakeSessionMachine.transition(from: session.state, on: .cancelled) else {
            throw AppError.conflict(reason: "invalidWakeSessionTransition")
        }
        session.state = next
        try await store.store(session)
        return session
    }

    public func deleteAllOwnedData() async -> ParticipantDeletionResult {
        do {
            if let active = try await store.loadActiveSession(), let backupID = active.wakeCheckAlarmID {
                try await backupScheduler.cancelBackupAlarm(id: backupID)
            }
            let count = try await store.deleteAllWakeSessions()
            return ParticipantDeletionResult(
                participantID: "dev-b-wake-sessions",
                status: .succeeded,
                deletedRecordCount: count
            )
        } catch {
            return ParticipantDeletionResult(
                participantID: "dev-b-wake-sessions",
                status: .failed,
                deletedRecordCount: 0
            )
        }
    }

    private func requiredSession(_ id: WakeSessionID) async throws -> WakeSession {
        guard let session = try await store.load(wakeSessionID: id) else {
            throw AppError.notFound(entity: "wakeSession")
        }
        return session
    }

    private func ensureBackupScheduledIfEnabled(session: inout WakeSession) async throws {
        guard configuration.isBackupAlarmEnabled, session.wakeCheckAlarmID == nil else { return }
        guard let stoppedAt = session.stoppedAt else {
            throw AppError.conflict(reason: "wakeSessionMissingStoppedAt")
        }
        do {
            let backupID = try await backupScheduler.scheduleBackupAlarm(
                wakeSessionID: session.id,
                mainAlarmID: session.mainAlarmID,
                fireAt: stoppedAt.addingTimeInterval(configuration.interval)
            )
            session.wakeCheckAlarmID = backupID
            try await store.store(session)
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError.alarmSchedulingFailed
        }
    }
}
