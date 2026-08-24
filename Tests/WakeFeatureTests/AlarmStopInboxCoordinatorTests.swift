import AlarmCore
import AnalyticsCore
import CoreDomain
import Foundation
import TestSupport
import WakeFeature
import WakeSessionCore
import XCTest

private actor StopReceiptResolverStub: AlarmReceiptResolving {
    var resolution: AlarmReceiptResolution
    var failure: AppError?

    init(_ resolution: AlarmReceiptResolution) { self.resolution = resolution }

    func resolveReceipt(mainAlarmID: MainAlarmID) async throws -> AlarmReceiptResolution {
        if let failure { throw failure }
        return resolution
    }
}

private actor StopWakeResolverStub: WakeSessionResolving {
    var resolution: WakeSessionResolution
    var failure: AppError?

    init(_ resolution: WakeSessionResolution) { self.resolution = resolution }

    func resolveWakeSession(mainAlarmID: MainAlarmID) async throws -> WakeSessionResolution {
        if let failure { throw failure }
        return resolution
    }
}

private actor StopWakeCoordinatorSpy: WakeSessionCoordinating {
    private(set) var session: WakeSession
    private(set) var stopCount = 0
    var stopFailure: AppError?

    init(session: WakeSession) { self.session = session }

    func setStopFailure(_ value: AppError?) { stopFailure = value }
    func restoreActiveSession() async throws -> WakeSession? { session }

    func stop(wakeSessionID: WakeSessionID) async throws -> WakeSession {
        stopCount += 1
        if let stopFailure { throw stopFailure }
        if session.state == .active {
            session.state = .stoppedPendingCheck
            session.stoppedAt = session.stoppedAt ?? session.triggeredAt
        }
        return session
    }

    func confirmAwake(wakeSessionID: WakeSessionID) async throws -> WakeSession { session }
    func handleWakeCheckTimeout(wakeSessionID: WakeSessionID) async throws -> WakeSession { session }
    func complete(wakeSessionID: WakeSessionID) async throws -> WakeSession { session }
    func cancel(wakeSessionID: WakeSessionID) async throws -> WakeSession { session }
}

private actor ControllableStopInboxStore: AlarmStopInboxStoring {
    let base = InMemoryAlarmStopInboxStore()
    var failLoad = false
    var failMarkProcessed = false

    func setFailLoad(_ value: Bool) { failLoad = value }
    func setFailMarkProcessed(_ value: Bool) { failMarkProcessed = value }

    func enqueue(_ event: AlarmStopEvent) async throws -> AlarmStopInboxRecord {
        try await base.enqueue(event)
    }

    func loadRecords() async throws -> [AlarmStopInboxRecord] {
        if failLoad { throw AppError.alarmPersistenceFailed }
        return try await base.loadRecords()
    }

    func claim(
        eventID: AlarmStopEventID,
        at: Date,
        processingLease: TimeInterval
    ) async throws -> AlarmStopInboxRecord? {
        try await base.claim(eventID: eventID, at: at, processingLease: processingLease)
    }

    func markPendingForRetry(
        eventID: AlarmStopEventID,
        at: Date,
        errorCode: AlarmStopInboxErrorCode
    ) async throws {
        try await base.markPendingForRetry(eventID: eventID, at: at, errorCode: errorCode)
    }

    func markProcessed(eventID: AlarmStopEventID, at: Date) async throws {
        if failMarkProcessed { throw AppError.alarmPersistenceFailed }
        try await base.markProcessed(eventID: eventID, at: at)
    }

    func markNeedsAttention(
        eventID: AlarmStopEventID,
        at: Date,
        errorCode: AlarmStopInboxErrorCode
    ) async throws {
        try await base.markNeedsAttention(eventID: eventID, at: at, errorCode: errorCode)
    }

    func deleteAllRecords() async throws -> Int { try await base.deleteAllRecords() }
}

private actor AlwaysFailingStopInboxStore: AlarmStopInboxStoring {
    func enqueue(_ event: AlarmStopEvent) async throws -> AlarmStopInboxRecord {
        throw AppError.alarmPersistenceFailed
    }
    func loadRecords() async throws -> [AlarmStopInboxRecord] {
        throw AppError.alarmPersistenceFailed
    }
    func claim(
        eventID: AlarmStopEventID,
        at: Date,
        processingLease: TimeInterval
    ) async throws -> AlarmStopInboxRecord? {
        throw AppError.alarmPersistenceFailed
    }
    func markPendingForRetry(
        eventID: AlarmStopEventID,
        at: Date,
        errorCode: AlarmStopInboxErrorCode
    ) async throws {
        throw AppError.alarmPersistenceFailed
    }
    func markProcessed(eventID: AlarmStopEventID, at: Date) async throws {
        throw AppError.alarmPersistenceFailed
    }
    func markNeedsAttention(
        eventID: AlarmStopEventID,
        at: Date,
        errorCode: AlarmStopInboxErrorCode
    ) async throws {
        throw AppError.alarmPersistenceFailed
    }
    func deleteAllRecords() async throws -> Int { throw AppError.alarmPersistenceFailed }
}

private struct StopNoOpWakeEventHandler: WakeEventHandling {
    func handle(_ event: WakeEvent) async {}
}

final class AlarmStopInboxCoordinatorTests: XCTestCase {
    private let eventID = AlarmStopEventID(
        uuid: UUID(uuidString: "20000000-0000-0000-0000-000000000001")!
    )
    private let planID = AlarmPlanID(rawValue: "stop-drain-plan")!
    private let mainAlarmID = MainAlarmID(rawValue: "stop-drain-main")!
    private let sessionID = WakeSessionID(rawValue: "stop-drain-session")!
    private let now = DomainFixtures.date(
        year: 2026,
        month: 8,
        day: 24,
        hour: 7,
        minute: 0
    )

    private var event: AlarmStopEvent {
        AlarmStopEvent(eventID: eventID, mainAlarmID: mainAlarmID, occurredAt: now)
    }

    private var receipt: AlarmScheduleReceipt {
        AlarmScheduleReceipt(
            alarmPlanID: planID,
            mainAlarmID: mainAlarmID,
            commandID: CommandID(rawValue: "scheduled-command")!,
            scheduledAt: now.addingTimeInterval(-3600),
            state: .scheduled,
            didFallBackToSystemDefaultSound: false,
            wakeCheck: .notApplicable,
            protectionLocalActive: false,
            protectionRemoteCompanion: .notImplementedInMVP
        )
    }

    private func session(planID: AlarmPlanID? = nil) -> WakeSession {
        WakeSession(
            id: sessionID,
            alarmPlanID: planID ?? self.planID,
            mainAlarmID: mainAlarmID,
            triggeredAt: now
        )
    }

    private var reconciliation: AlarmReconciliationReport {
        AlarmReconciliationReport(
            localAlarmIDsMissingFromSystem: [],
            systemAlarmIDsMissingLocally: [],
            unresolvedRecoveryRecords: []
        )
    }

    private func subject(
        inbox: any AlarmStopInboxStoring,
        receiptResolution: AlarmReceiptResolution? = nil,
        wakeResolution: WakeSessionResolution? = nil,
        wakeCoordinator: StopWakeCoordinatorSpy? = nil,
        clock: (any ClockProviding)? = nil,
        processingLease: TimeInterval = 300
    ) -> (AlarmStopInboxCoordinator, StopWakeCoordinatorSpy) {
        let wake = wakeCoordinator ?? StopWakeCoordinatorSpy(session: session())
        return (
            AlarmStopInboxCoordinator(
                inbox: inbox,
                receiptResolver: StopReceiptResolverStub(receiptResolution ?? .unique(receipt)),
                wakeSessionResolver: StopWakeResolverStub(wakeResolution ?? .unique(session())),
                wakeSessionCoordinator: wake,
                clock: clock ?? FixedClock(now),
                processingLease: processingLease
            ),
            wake
        )
    }

    func testDrainStopsExactlyOnceAndProcessedDeliveryIsIdempotent() async throws {
        let inbox = InMemoryAlarmStopInboxStore()
        let built = subject(inbox: inbox)
        let recorded = try await built.0.recordCompletedSystemStop(event)
        XCTAssertEqual(recorded.commandID, AlarmStopEvent.commandID(for: eventID))

        let first = await built.0.drain(after: reconciliation)
        let second = await built.0.drain(after: reconciliation)
        let stopCount = await built.1.stopCount
        let records = try await inbox.loadRecords()

        XCTAssertTrue(first.isComplete)
        XCTAssertEqual(first.processedEventIDs, [eventID])
        XCTAssertEqual(second.attemptedEventIDs, [])
        XCTAssertEqual(stopCount, 1)
        XCTAssertEqual(records.first?.state, .processed)
        XCTAssertEqual(records.first?.attemptCount, 1)
        XCTAssertEqual(records.first?.stableErrorCode, nil)
    }

    func testInconsistentReconciliationStillDrainsButNeverReportsComplete() async throws {
        let inbox = InMemoryAlarmStopInboxStore()
        _ = try await inbox.enqueue(event)
        let built = subject(inbox: inbox)
        let mismatch = AlarmReconciliationReport(
            localAlarmIDsMissingFromSystem: [mainAlarmID],
            systemAlarmIDsMissingLocally: [],
            unresolvedRecoveryRecords: []
        )

        let report = await built.0.drain(after: mismatch)
        let records = try await inbox.loadRecords()
        let stopCount = await built.1.stopCount

        XCTAssertFalse(report.reconciliationWasConsistent)
        XCTAssertFalse(report.isComplete)
        XCTAssertEqual(report.attemptedEventIDs, [eventID])
        XCTAssertEqual(report.processedEventIDs, [eventID])
        XCTAssertEqual(records.first?.state, .processed)
        XCTAssertEqual(stopCount, 1, "A safe Stop drain still runs after reconcile reports mismatch")
    }

    func testMissingOrAmbiguousResolutionNeedsAttentionWithoutCallingStop() async throws {
        let missingReceiptInbox = InMemoryAlarmStopInboxStore()
        _ = try await missingReceiptInbox.enqueue(event)
        let missingReceipt = subject(
            inbox: missingReceiptInbox,
            receiptResolution: .missing
        )
        let missingReport = await missingReceipt.0.drain(after: reconciliation)
        let missingRecord = try await missingReceiptInbox.loadRecords().first
        XCTAssertEqual(missingReport.needsAttentionEventIDs, [eventID])
        XCTAssertEqual(missingRecord?.stableErrorCode, .receiptMissing)
        let missingStopCount = await missingReceipt.1.stopCount
        XCTAssertEqual(missingStopCount, 0)

        let ambiguousWakeInbox = InMemoryAlarmStopInboxStore()
        let secondID = AlarmStopEventID(
            uuid: UUID(uuidString: "20000000-0000-0000-0000-000000000002")!
        )
        _ = try await ambiguousWakeInbox.enqueue(AlarmStopEvent(
            eventID: secondID,
            mainAlarmID: mainAlarmID,
            occurredAt: now
        ))
        let ambiguousWake = subject(
            inbox: ambiguousWakeInbox,
            wakeResolution: .ambiguous
        )
        let ambiguousReport = await ambiguousWake.0.drain(after: reconciliation)
        let ambiguousRecord = try await ambiguousWakeInbox.loadRecords().first
        XCTAssertEqual(ambiguousReport.needsAttentionEventIDs, [secondID])
        XCTAssertEqual(ambiguousRecord?.stableErrorCode, .wakeSessionAmbiguous)
        let ambiguousStopCount = await ambiguousWake.1.stopCount
        XCTAssertEqual(ambiguousStopCount, 0)
    }

    func testReceiptWakeSessionMismatchNeedsAttentionWithoutFakeSession() async throws {
        let inbox = InMemoryAlarmStopInboxStore()
        _ = try await inbox.enqueue(event)
        let mismatchedSession = session(planID: AlarmPlanID(rawValue: "other-plan")!)
        let built = subject(inbox: inbox, wakeResolution: .unique(mismatchedSession))

        let report = await built.0.drain(after: reconciliation)
        let record = try await inbox.loadRecords().first
        let stopCount = await built.1.stopCount
        XCTAssertEqual(report.needsAttentionEventIDs, [eventID])
        XCTAssertEqual(record?.stableErrorCode, .wakeSessionMismatch)
        XCTAssertEqual(stopCount, 0)
    }

    func testWakeStopFailureRetainsStablePendingRecordForLaterRetry() async throws {
        let inbox = InMemoryAlarmStopInboxStore()
        _ = try await inbox.enqueue(event)
        let wake = StopWakeCoordinatorSpy(session: session())
        await wake.setStopFailure(.alarmPersistenceFailed)
        let built = subject(inbox: inbox, wakeCoordinator: wake)

        let failed = await built.0.drain(after: reconciliation)
        let pendingRecords = try await inbox.loadRecords()
        let pending = try XCTUnwrap(pendingRecords.first)
        XCTAssertEqual(failed.retryPendingEventIDs, [eventID])
        XCTAssertEqual(pending.state, .pending)
        XCTAssertEqual(pending.stableErrorCode, .wakeStopFailed)
        XCTAssertEqual(pending.commandID, event.commandID)

        await wake.setStopFailure(nil)
        let retried = await built.0.drain(after: reconciliation)
        let processedRecords = try await inbox.loadRecords()
        let processed = try XCTUnwrap(processedRecords.first)
        let stopCount = await wake.stopCount
        XCTAssertTrue(retried.isComplete)
        XCTAssertEqual(processed.state, .processed)
        XCTAssertEqual(processed.attemptCount, 2)
        XCTAssertEqual(processed.commandID, event.commandID)
        XCTAssertEqual(stopCount, 2)
    }

    func testProcessedMarkFailureRecoversThroughExpiredLeaseAndIdempotentStop() async throws {
        let inbox = ControllableStopInboxStore()
        _ = try await inbox.enqueue(event)
        await inbox.setFailMarkProcessed(true)
        let wake = StopWakeCoordinatorSpy(session: session())
        let first = subject(
            inbox: inbox,
            wakeCoordinator: wake,
            processingLease: 0
        )

        let failed = await first.0.drain(after: reconciliation)
        XCTAssertTrue(failed.inboxPersistenceFailed)
        let processingRecords = try await inbox.loadRecords()
        let processing = try XCTUnwrap(processingRecords.first)
        XCTAssertEqual(processing.state, .processing)

        await inbox.setFailMarkProcessed(false)
        let recovered = await first.0.drain(after: reconciliation)
        let finalRecords = try await inbox.loadRecords()
        let final = try XCTUnwrap(finalRecords.first)
        let stopCount = await wake.stopCount
        XCTAssertTrue(recovered.isComplete)
        XCTAssertEqual(final.state, .processed)
        XCTAssertEqual(final.attemptCount, 2)
        XCTAssertEqual(stopCount, 2, "WakeSession stop must remain idempotent on replay")
    }

    func testJSONRestartRecoversStaleProcessingAndExistingWakeSession() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AlarmStopDrainRestart-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }

        let alarmStore = JSONFileAlarmRuntimeStore(
            fileURL: directory.appendingPathComponent("alarm-runtime.json")
        )
        let plan = DomainFixtures.makeAlarmPlan(id: planID)
        try await alarmStore.store(plan, receipt: receipt)
        let wakeFile = directory.appendingPathComponent("wake-session-runtime.json")
        let firstWakeStore = JSONFileWakeSessionStore(fileURL: wakeFile)
        try await firstWakeStore.store(session())
        let inboxFile = directory.appendingPathComponent("alarm-stop-inbox-v1.json")
        let firstInbox = JSONFileAlarmStopInboxStore(fileURL: inboxFile)
        let queued = try await firstInbox.enqueue(event)
        _ = try await firstInbox.claim(eventID: eventID, at: now, processingLease: 300)

        let restartedInbox = JSONFileAlarmStopInboxStore(fileURL: inboxFile)
        let restartedWakeStore = JSONFileWakeSessionStore(fileURL: wakeFile)
        let wakeCoordinator = WakeSessionCoordinator(
            store: restartedWakeStore,
            backupScheduler: UnsupportedWakeCheckAlarmScheduler(),
            eventHandler: StopNoOpWakeEventHandler(),
            clock: FixedClock(now.addingTimeInterval(300)),
            configuration: .disabled
        )
        let coordinator = AlarmStopInboxCoordinator(
            inbox: restartedInbox,
            receiptResolver: AlarmRuntimeReceiptResolver(store: alarmStore),
            wakeSessionResolver: WakeSessionRuntimeResolver(store: restartedWakeStore),
            wakeSessionCoordinator: wakeCoordinator,
            clock: FixedClock(now.addingTimeInterval(300)),
            processingLease: 300
        )

        let report = await coordinator.drain(after: reconciliation)
        let restoredRecords = try await restartedInbox.loadRecords()
        let restoredRecord = try XCTUnwrap(restoredRecords.first)
        let restoredSessionValue = try await restartedWakeStore.load(wakeSessionID: sessionID)
        let restoredSession = try XCTUnwrap(restoredSessionValue)
        XCTAssertTrue(report.isComplete)
        XCTAssertEqual(restoredRecord.state, .processed)
        XCTAssertEqual(restoredRecord.attemptCount, 2)
        XCTAssertEqual(restoredRecord.commandID, queued.commandID)
        XCTAssertEqual(restoredSession.state, .stoppedPendingCheck)
        XCTAssertNotNil(restoredSession.stoppedAt)
    }

    func testWakeSessionLookupFailureRetainsStableEventAndRecoversWithSameStore() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AlarmStopWakeLookupRetry-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let wakeFile = directory.appendingPathComponent("wake-session-runtime.json")
        try Data("invalid-wake-session-json".utf8).write(to: wakeFile)
        let wakeStore = JSONFileWakeSessionStore(fileURL: wakeFile)
        let inbox = InMemoryAlarmStopInboxStore()
        let queued = try await inbox.enqueue(event)
        let wakeCoordinator = WakeSessionCoordinator(
            store: wakeStore,
            backupScheduler: UnsupportedWakeCheckAlarmScheduler(),
            eventHandler: StopNoOpWakeEventHandler(),
            clock: FixedClock(now),
            configuration: .disabled
        )
        let coordinator = AlarmStopInboxCoordinator(
            inbox: inbox,
            receiptResolver: StopReceiptResolverStub(.unique(receipt)),
            wakeSessionResolver: WakeSessionRuntimeResolver(store: wakeStore),
            wakeSessionCoordinator: wakeCoordinator,
            clock: FixedClock(now),
            processingLease: 0
        )

        let failed = await coordinator.drain(after: reconciliation)
        let pendingRecords = try await inbox.loadRecords()
        let pending = try XCTUnwrap(pendingRecords.first)
        XCTAssertEqual(failed.retryPendingEventIDs, [eventID])
        XCTAssertEqual(pending.state, .pending)
        XCTAssertEqual(pending.stableErrorCode, .wakeSessionLookupFailed)
        XCTAssertEqual(pending.eventID, queued.eventID)
        XCTAssertEqual(pending.commandID, queued.commandID)

        let repairedSnapshot = try JSONEncoder().encode([
            "sessions": [sessionID.rawValue: session()]
        ])
        try repairedSnapshot.write(to: wakeFile, options: .atomic)

        let recovered = await coordinator.drain(after: reconciliation)
        let processedRecords = try await inbox.loadRecords()
        let processed = try XCTUnwrap(processedRecords.first)
        let restoredSession = try await wakeStore.load(wakeSessionID: sessionID)
        XCTAssertTrue(recovered.isComplete)
        XCTAssertEqual(recovered.processedEventIDs, [eventID])
        XCTAssertEqual(processed.state, .processed)
        XCTAssertEqual(processed.attemptCount, 2)
        XCTAssertEqual(processed.stableErrorCode, nil)
        XCTAssertEqual(processed.eventID, queued.eventID)
        XCTAssertEqual(processed.commandID, queued.commandID)
        XCTAssertEqual(restoredSession?.state, .stoppedPendingCheck)
    }

    func testInboxFailureCannotCallWakeOrReportSuccessfulDrain() async throws {
        let wake = StopWakeCoordinatorSpy(session: session())
        let built = subject(inbox: AlwaysFailingStopInboxStore(), wakeCoordinator: wake)

        do {
            _ = try await built.0.recordCompletedSystemStop(event)
            XCTFail("Persistence failure must not be reported as a recorded event")
        } catch {
            XCTAssertEqual(error as? AppError, .alarmPersistenceFailed)
        }

        let report = await built.0.drain(after: reconciliation)
        let stopCount = await wake.stopCount
        XCTAssertFalse(report.isComplete)
        XCTAssertTrue(report.inboxPersistenceFailed)
        XCTAssertEqual(stopCount, 0)
    }

    func testUnifiedDeletionPreservesInboxUntilAlarmCancellationSucceeds() async throws {
        let inbox = InMemoryAlarmStopInboxStore()
        _ = try await inbox.enqueue(event)
        let participant = AlarmStopInboxDeletionParticipant(store: inbox)
        let failedAlarmDeletion = AppDataDeletionCoordinator(
            alarmActions: ScheduledAlarmDeletionActions(
                hasScheduledFutureAlarms: { false },
                cancelReconcileAndDeleteLocalReferences: {
                    ParticipantDeletionResult(
                        participantID: "dev-b-alarm-runtime",
                        status: .failed,
                        deletedRecordCount: 0
                    )
                }
            ),
            participants: [participant]
        )

        let failedReport = try await failedAlarmDeletion.deleteAllData()
        let retained = try await inbox.loadRecords()
        XCTAssertEqual(failedReport.results.count, 1)
        XCTAssertEqual(failedReport.results.first?.status, .failed)
        XCTAssertEqual(retained.count, 1, "Unsafe alarm deletion must not remove Stop recovery facts")

        let successfulRetry = AppDataDeletionCoordinator(
            alarmActions: ScheduledAlarmDeletionActions(
                hasScheduledFutureAlarms: { false },
                cancelReconcileAndDeleteLocalReferences: {
                    ParticipantDeletionResult(
                        participantID: "dev-b-alarm-runtime",
                        status: .succeeded,
                        deletedRecordCount: 1
                    )
                }
            ),
            participants: [participant]
        )
        let retriedReport = try await successfulRetry.deleteAllData()
        let empty = try await inbox.loadRecords()
        XCTAssertEqual(retriedReport.results.map(\.participantID), [
            "dev-b-alarm-runtime",
            AlarmStopInboxDeletionParticipant.id,
        ])
        XCTAssertTrue(retriedReport.isFullSuccess)
        XCTAssertEqual(empty, [])
    }
}
