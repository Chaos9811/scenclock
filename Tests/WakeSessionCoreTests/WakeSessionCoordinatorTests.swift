import CoreDomain
import Foundation
import TestSupport
import WakeSessionCore
import XCTest

private enum WakeInjectedFailure: Error { case expected }

private actor FakeBackupScheduler: WakeCheckAlarmScheduling {
    var shouldFailCancel = false
    private(set) var scheduledCount = 0
    private(set) var cancelled: [WakeCheckAlarmID] = []

    func scheduleBackupAlarm(
        wakeSessionID: WakeSessionID,
        mainAlarmID: MainAlarmID,
        fireAt: Date
    ) async throws -> WakeCheckAlarmID {
        scheduledCount += 1
        return WakeCheckAlarmID(rawValue: "backup-\(wakeSessionID.rawValue)")!
    }

    func cancelBackupAlarm(id: WakeCheckAlarmID) async throws {
        if shouldFailCancel { throw WakeInjectedFailure.expected }
        cancelled.append(id)
    }

    func setCancelFailure(_ value: Bool) { shouldFailCancel = value }
}

private struct SilentWakeEventHandler: WakeEventHandling {
    func handle(_ event: WakeEvent) async {}
}

final class WakeSessionCoordinatorTests: XCTestCase {
    private let sessionID = WakeSessionID(rawValue: "wake-session")!
    private let planID = AlarmPlanID(rawValue: "wake-plan")!
    private let mainID = MainAlarmID(rawValue: "wake-main")!
    private let now = DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 7, minute: 10)

    private func makeSubject(
        store: WakeSessionCore.InMemoryWakeSessionStore = WakeSessionCore.InMemoryWakeSessionStore(),
        scheduler: FakeBackupScheduler = FakeBackupScheduler(),
        backupEnabled: Bool = true
    ) -> WakeSessionCoordinator {
        WakeSessionCoordinator(
            store: store,
            backupScheduler: scheduler,
            eventHandler: SilentWakeEventHandler(),
            clock: FixedClock(now),
            configuration: WakeCheckRuntimeConfiguration(
                isBackupAlarmEnabled: backupEnabled,
                interval: 180
            )
        )
    }

    func testGoldenPathAndRepeatedStopConfirmCompleteAreIdempotent() async throws {
        let scheduler = FakeBackupScheduler()
        let subject = makeSubject(scheduler: scheduler)
        _ = try await subject.startSession(id: sessionID, alarmPlanID: planID, mainAlarmID: mainID)

        let stopped = try await subject.stop(wakeSessionID: sessionID)
        let stoppedAgain = try await subject.stop(wakeSessionID: sessionID)
        XCTAssertEqual(stopped, stoppedAgain)
        XCTAssertEqual(stopped.state, .stoppedPendingCheck)
        let scheduledCount = await scheduler.scheduledCount
        XCTAssertEqual(scheduledCount, 1)

        let awake = try await subject.confirmAwake(wakeSessionID: sessionID)
        let awakeAgain = try await subject.confirmAwake(wakeSessionID: sessionID)
        XCTAssertEqual(awake, awakeAgain)
        XCTAssertEqual(awake.state, .awakeConfirmed)
        let cancelledCount = await scheduler.cancelled.count
        XCTAssertEqual(cancelledCount, 1)

        let completed = try await subject.complete(wakeSessionID: sessionID)
        let completedAgain = try await subject.complete(wakeSessionID: sessionID)
        XCTAssertEqual(completedAgain, completed)
        XCTAssertEqual(completed.state, .completed)
    }

    func testBackupRingingStillAllowsAwakeConfirmation() async throws {
        let subject = makeSubject()
        _ = try await subject.startSession(id: sessionID, alarmPlanID: planID, mainAlarmID: mainID)
        _ = try await subject.stop(wakeSessionID: sessionID)
        let backup = try await subject.handleWakeCheckTimeout(wakeSessionID: sessionID)
        XCTAssertEqual(backup.state, .backupRinging)

        let awake = try await subject.confirmAwake(wakeSessionID: sessionID)
        XCTAssertEqual(awake.state, .awakeConfirmed)
    }

    func testFeatureFlagDisabledNeverFakesBackupRinging() async throws {
        let subject = makeSubject(backupEnabled: false)
        _ = try await subject.startSession(id: sessionID, alarmPlanID: planID, mainAlarmID: mainID)
        _ = try await subject.stop(wakeSessionID: sessionID)

        let afterTimeout = try await subject.handleWakeCheckTimeout(wakeSessionID: sessionID)
        XCTAssertEqual(afterTimeout.state, .stoppedPendingCheck)
        XCTAssertNil(afterTimeout.wakeCheckAlarmID)
    }

    func testCancelFailurePreservesSessionAndBackupReferenceForRetry() async throws {
        let scheduler = FakeBackupScheduler()
        let store = WakeSessionCore.InMemoryWakeSessionStore()
        let subject = makeSubject(store: store, scheduler: scheduler)
        _ = try await subject.startSession(id: sessionID, alarmPlanID: planID, mainAlarmID: mainID)
        _ = try await subject.stop(wakeSessionID: sessionID)
        await scheduler.setCancelFailure(true)

        do {
            _ = try await subject.confirmAwake(wakeSessionID: sessionID)
            XCTFail("must surface mismatch")
        } catch let error as AppError {
            XCTAssertEqual(error, .alarmSystemMismatch)
        }
        let persisted = try await store.load(wakeSessionID: sessionID)
        XCTAssertEqual(persisted?.state, .awakeConfirmed)
        XCTAssertNotNil(persisted?.wakeCheckAlarmID)

        await scheduler.setCancelFailure(false)
        let recovered = try await subject.confirmAwake(wakeSessionID: sessionID)
        XCTAssertNil(recovered.wakeCheckAlarmID)
    }

    func testRestartRestoresActiveSession() async throws {
        let store = WakeSessionCore.InMemoryWakeSessionStore()
        let first = makeSubject(store: store)
        _ = try await first.startSession(id: sessionID, alarmPlanID: planID, mainAlarmID: mainID)
        _ = try await first.stop(wakeSessionID: sessionID)

        let relaunched = makeSubject(store: store)
        let restored = try await relaunched.restoreActiveSession()
        XCTAssertEqual(restored?.id, sessionID)
        XCTAssertEqual(restored?.state, .stoppedPendingCheck)
    }

    func testDuplicateStartForSameAlarmDoesNotCreateSecondSession() async throws {
        let subject = makeSubject()
        let first = try await subject.startSession(id: sessionID, alarmPlanID: planID, mainAlarmID: mainID)
        let second = try await subject.startSession(
            id: WakeSessionID(rawValue: "different-command")!,
            alarmPlanID: planID,
            mainAlarmID: mainID
        )
        XCTAssertEqual(first, second)
    }
}
