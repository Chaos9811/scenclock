import AlarmCore
import CoreDomain
import Foundation
import TestSupport
import XCTest

private enum InjectedFailure: Error { case expected }

private actor FakeAlarmSystemScheduler: AlarmSystemScheduling {
    var authorization: AlarmSystemAuthorizationState = .authorized
    var requestResult: AlarmSystemAuthorizationState = .authorized
    var shouldFailSchedule = false
    var shouldFailCancel = false
    var soundFallback = false
    var scheduled: Set<MainAlarmID> = []
    private(set) var scheduleCallCount = 0
    private(set) var requestCallCount = 0
    private(set) var cancelledIDs: [MainAlarmID] = []

    func authorizationState() async -> AlarmSystemAuthorizationState { authorization }

    func requestAuthorization() async throws -> AlarmSystemAuthorizationState {
        requestCallCount += 1
        authorization = requestResult
        return requestResult
    }

    func scheduleMainAlarm(for plan: AlarmPlan) async throws -> SystemScheduledAlarm {
        scheduleCallCount += 1
        if shouldFailSchedule { throw InjectedFailure.expected }
        let id = MainAlarmID(rawValue: "main-\(plan.id.rawValue)-\(scheduleCallCount)")!
        scheduled.insert(id)
        return SystemScheduledAlarm(
            mainAlarmID: id,
            didFallBackToSystemDefaultSound: soundFallback && plan.soundPreset != .systemDefault
        )
    }

    func cancelMainAlarm(id: MainAlarmID) async throws {
        if shouldFailCancel { throw InjectedFailure.expected }
        scheduled.remove(id)
        cancelledIDs.append(id)
    }

    func scheduledMainAlarmIDs() async throws -> Set<MainAlarmID> { scheduled }

    func setAuthorization(_ value: AlarmSystemAuthorizationState) { authorization = value }
    func setRequestResult(_ value: AlarmSystemAuthorizationState) { requestResult = value }
    func setScheduleFailure(_ value: Bool) { shouldFailSchedule = value }
    func setCancelFailure(_ value: Bool) { shouldFailCancel = value }
    func setSoundFallback(_ value: Bool) { soundFallback = value }
    func removeSystemAlarm(_ id: MainAlarmID) { scheduled.remove(id) }
    func addSystemAlarm(_ id: MainAlarmID) { scheduled.insert(id) }
}

/// Keeps each system schedule call suspended briefly so concurrently-created confirmation tasks
/// deterministically overlap at AlarmPlanCoordinator's actor reentrancy points.
private actor DelayedAlarmSystemScheduler: AlarmSystemScheduling {
    private(set) var scheduleCallCount = 0
    private var scheduled: Set<MainAlarmID> = []

    func authorizationState() async -> AlarmSystemAuthorizationState { .authorized }

    func requestAuthorization() async throws -> AlarmSystemAuthorizationState { .authorized }

    func scheduleMainAlarm(for plan: AlarmPlan) async throws -> SystemScheduledAlarm {
        scheduleCallCount += 1
        let callNumber = scheduleCallCount
        try await Task.sleep(nanoseconds: 100_000_000)
        let id = MainAlarmID(rawValue: "delayed-\(plan.id.rawValue)-\(callNumber)")!
        scheduled.insert(id)
        return SystemScheduledAlarm(
            mainAlarmID: id,
            didFallBackToSystemDefaultSound: false
        )
    }

    func cancelMainAlarm(id: MainAlarmID) async throws {
        scheduled.remove(id)
    }

    func scheduledMainAlarmIDs() async throws -> Set<MainAlarmID> { scheduled }
}

private actor SuspendingAlarmSystemScheduler: AlarmSystemScheduling {
    enum SuspensionPoint {
        case authorizationRequest
        case reconciliationQuery
    }

    private let suspensionPoint: SuspensionPoint
    private var authorization: AlarmSystemAuthorizationState
    private var scheduled: Set<MainAlarmID> = []
    private var authorizationContinuation: CheckedContinuation<AlarmSystemAuthorizationState, Never>?
    private var reconciliationContinuation: CheckedContinuation<Set<MainAlarmID>, Never>?
    private var authorizationStartedWaiters: [CheckedContinuation<Void, Never>] = []
    private var reconciliationStartedWaiters: [CheckedContinuation<Void, Never>] = []
    private(set) var requestCallCount = 0
    private(set) var scheduleCallCount = 0

    init(suspendingAt suspensionPoint: SuspensionPoint) {
        self.suspensionPoint = suspensionPoint
        authorization = suspensionPoint == .authorizationRequest ? .notDetermined : .authorized
    }

    func authorizationState() async -> AlarmSystemAuthorizationState { authorization }

    func requestAuthorization() async throws -> AlarmSystemAuthorizationState {
        requestCallCount += 1
        guard suspensionPoint == .authorizationRequest else {
            authorization = .authorized
            return .authorized
        }
        return await withCheckedContinuation { continuation in
            authorizationContinuation = continuation
            let waiters = authorizationStartedWaiters
            authorizationStartedWaiters.removeAll()
            waiters.forEach { $0.resume() }
        }
    }

    func scheduleMainAlarm(for plan: AlarmPlan) async throws -> SystemScheduledAlarm {
        scheduleCallCount += 1
        let id = MainAlarmID(rawValue: "suspended-\(plan.id.rawValue)-\(scheduleCallCount)")!
        scheduled.insert(id)
        return SystemScheduledAlarm(
            mainAlarmID: id,
            didFallBackToSystemDefaultSound: false
        )
    }

    func cancelMainAlarm(id: MainAlarmID) async throws {
        scheduled.remove(id)
    }

    func scheduledMainAlarmIDs() async throws -> Set<MainAlarmID> {
        guard suspensionPoint == .reconciliationQuery else { return scheduled }
        return await withCheckedContinuation { continuation in
            reconciliationContinuation = continuation
            let waiters = reconciliationStartedWaiters
            reconciliationStartedWaiters.removeAll()
            waiters.forEach { $0.resume() }
        }
    }

    func waitUntilAuthorizationRequestStarts() async {
        if authorizationContinuation != nil { return }
        await withCheckedContinuation { authorizationStartedWaiters.append($0) }
    }

    func resumeAuthorization(with result: AlarmSystemAuthorizationState) {
        authorization = result
        let continuation = authorizationContinuation
        authorizationContinuation = nil
        continuation?.resume(returning: result)
    }

    func waitUntilReconciliationQueryStarts() async {
        if reconciliationContinuation != nil { return }
        await withCheckedContinuation { reconciliationStartedWaiters.append($0) }
    }

    func resumeReconciliation(with ids: Set<MainAlarmID> = []) {
        let continuation = reconciliationContinuation
        reconciliationContinuation = nil
        continuation?.resume(returning: ids)
    }
}

private actor FailingAlarmRuntimeStore: AlarmRuntimeStoring {
    var shouldFailStore = false
    private var plans: [AlarmPlanID: AlarmPlan] = [:]
    private var receipts: [AlarmPlanID: AlarmScheduleReceipt] = [:]

    func store(_ plan: AlarmPlan, receipt: AlarmScheduleReceipt) async throws {
        if shouldFailStore { throw InjectedFailure.expected }
        plans[plan.id] = plan
        receipts[plan.id] = receipt
    }

    func loadPlan(alarmPlanID: AlarmPlanID) async throws -> AlarmPlan? { plans[alarmPlanID] }
    func loadReceipt(alarmPlanID: AlarmPlanID) async throws -> AlarmScheduleReceipt? { receipts[alarmPlanID] }
    func loadScheduledPlans() async throws -> [AlarmPlan] { Array(plans.values) }
    func loadAllReceipts() async throws -> [AlarmScheduleReceipt] { Array(receipts.values) }
    func removePlan(alarmPlanID: AlarmPlanID) async throws {
        plans.removeValue(forKey: alarmPlanID)
        receipts.removeValue(forKey: alarmPlanID)
    }
    func deleteAllAlarmRecords() async throws -> Int {
        let count = plans.count
        plans.removeAll()
        receipts.removeAll()
        return count
    }
    func setFailStore(_ value: Bool) { shouldFailStore = value }
}

private actor FailingAlarmRecoveryStore: AlarmRecoveryStoring {
    private var records: [CommandID: AlarmRecoveryRecord] = [:]
    private var shouldFailRemove = false

    func storeRecoveryRecord(_ record: AlarmRecoveryRecord) async throws {
        records[record.commandID] = record
    }

    func loadRecoveryRecords() async throws -> [AlarmRecoveryRecord] {
        Array(records.values)
    }

    func removeRecoveryRecord(commandID: CommandID) async throws {
        if shouldFailRemove { throw InjectedFailure.expected }
        records.removeValue(forKey: commandID)
    }

    func deleteAllRecoveryRecords() async throws -> Int {
        let count = records.count
        records.removeAll()
        return count
    }

    func setFailRemove(_ value: Bool) { shouldFailRemove = value }
}

final class AlarmPlanCoordinatorTests: XCTestCase {
    private let now = DomainFixtures.date(year: 2026, month: 8, day: 17, hour: 21, minute: 30)

    private func makeSubject(
        scheduler: FakeAlarmSystemScheduler = FakeAlarmSystemScheduler(),
        store: FailingAlarmRuntimeStore = FailingAlarmRuntimeStore(),
        recovery: any AlarmRecoveryStoring = InMemoryAlarmRuntimeStore()
    ) -> AlarmPlanCoordinator {
        AlarmPlanCoordinator(
            scheduler: scheduler,
            store: store,
            recoveryStore: recovery,
            clock: FixedClock(now)
        )
    }

    func testSuccessIsDurableAndSameCommandIsIdempotent() async throws {
        let scheduler = FakeAlarmSystemScheduler()
        let subject = makeSubject(scheduler: scheduler)
        let plan = DomainFixtures.makeAlarmPlan()
        let command = CommandID(rawValue: "b1-success")!

        let first = try await subject.confirmAndSchedule(plan, commandID: command)
        let second = try await subject.confirmAndSchedule(plan, commandID: command)

        XCTAssertEqual(first, second)
        XCTAssertEqual(first.scheduledAt, now)
        XCTAssertEqual(first.state, .scheduled)
        let scheduleCount = await scheduler.scheduleCallCount
        XCTAssertEqual(scheduleCount, 1)
    }

    func testConcurrentSameCommandCoalescesIntoOneSystemAlarm() async throws {
        let scheduler = DelayedAlarmSystemScheduler()
        let store = FailingAlarmRuntimeStore()
        let subject = AlarmPlanCoordinator(
            scheduler: scheduler,
            store: store,
            recoveryStore: InMemoryAlarmRuntimeStore(),
            clock: FixedClock(now)
        )
        let plan = DomainFixtures.makeAlarmPlan()
        let command = CommandID(rawValue: "concurrent-same-command")!

        let operations = (0..<8).map { _ in
            Task { try await subject.confirmAndSchedule(plan, commandID: command) }
        }
        var receipts: [AlarmScheduleReceipt] = []
        for operation in operations {
            receipts.append(try await operation.value)
        }

        XCTAssertEqual(Set(receipts).count, 1)
        XCTAssertEqual(receipts.first?.commandID, command)
        let scheduleCount = await scheduler.scheduleCallCount
        XCTAssertEqual(scheduleCount, 1, "actor reentrancy must not create duplicate system alarms")
    }

    func testConcurrentDifferentCommandsForSamePlanNeverCreateSecondSystemAlarm() async throws {
        let scheduler = DelayedAlarmSystemScheduler()
        let store = FailingAlarmRuntimeStore()
        let subject = AlarmPlanCoordinator(
            scheduler: scheduler,
            store: store,
            recoveryStore: InMemoryAlarmRuntimeStore(),
            clock: FixedClock(now)
        )
        let plan = DomainFixtures.makeAlarmPlan()
        let commands = [
            CommandID(rawValue: "concurrent-command-a")!,
            CommandID(rawValue: "concurrent-command-b")!,
        ]

        let operations = commands.map { command in
            Task { () -> Result<AlarmScheduleReceipt, AppError> in
                do {
                    return .success(try await subject.confirmAndSchedule(plan, commandID: command))
                } catch let error as AppError {
                    return .failure(error)
                } catch {
                    return .failure(.alarmSchedulingFailed)
                }
            }
        }
        var results: [Result<AlarmScheduleReceipt, AppError>] = []
        for operation in operations {
            results.append(await operation.value)
        }

        let receipts = results.compactMap { try? $0.get() }
        let errors = results.compactMap { result -> AppError? in
            guard case .failure(let error) = result else { return nil }
            return error
        }
        XCTAssertEqual(receipts.count, 1)
        XCTAssertEqual(errors, [.alarmPlanAlreadyScheduled(plan.id)])
        let scheduleCount = await scheduler.scheduleCallCount
        XCTAssertEqual(scheduleCount, 1, "a competing command must not schedule another alarm")
    }

    func testScheduledPlanRejectsNewCommand() async throws {
        let subject = makeSubject()
        let plan = DomainFixtures.makeAlarmPlan()
        _ = try await subject.confirmAndSchedule(plan, commandID: CommandID(rawValue: "first")!)

        do {
            _ = try await subject.confirmAndSchedule(plan, commandID: CommandID(rawValue: "second")!)
            XCTFail("must reject duplicate confirmation")
        } catch let error as AppError {
            XCTAssertEqual(error, .alarmPlanAlreadyScheduled(plan.id))
        }
    }

    func testPermissionIsRequestedOnlyByFormalConfirmation() async throws {
        let scheduler = FakeAlarmSystemScheduler()
        await scheduler.setAuthorization(.notDetermined)
        await scheduler.setRequestResult(.authorized)
        let subject = makeSubject(scheduler: scheduler)

        let requestCountBefore = await scheduler.requestCallCount
        XCTAssertEqual(requestCountBefore, 0)
        _ = try await subject.confirmAndSchedule(
            DomainFixtures.makeAlarmPlan(),
            commandID: CommandID(rawValue: "permission")!
        )
        let requestCountAfter = await scheduler.requestCallCount
        XCTAssertEqual(requestCountAfter, 1)
    }

    func testExpiredPlanIsRejectedBeforePermissionOrSystemScheduling() async throws {
        let scheduler = FakeAlarmSystemScheduler()
        await scheduler.setAuthorization(.notDetermined)
        await scheduler.setRequestResult(.authorized)
        let subject = makeSubject(scheduler: scheduler)
        let fixture = DomainFixtures.makeAlarmPlan()
        let expired = AlarmPlan(
            id: fixture.id,
            commitmentID: fixture.commitmentID,
            eventStartsAt: fixture.eventStartsAt,
            hardDeadlineAt: fixture.hardDeadlineAt,
            latestActionAt: fixture.latestActionAt,
            wakeAt: now,
            timeZoneIdentifier: fixture.timeZoneIdentifier,
            reasonSummary: fixture.reasonSummary,
            ringMode: fixture.ringMode,
            importantDayProtection: fixture.importantDayProtection,
            soundPreset: fixture.soundPreset,
            wakeCheckPolicy: fixture.wakeCheckPolicy,
            confirmedAt: fixture.confirmedAt
        )

        do {
            _ = try await subject.confirmAndSchedule(
                expired,
                commandID: CommandID(rawValue: "expired-plan")!
            )
            XCTFail("a wake time equal to now is no longer schedulable")
        } catch let error as AppError {
            XCTAssertEqual(error, .invalidInput(fieldName: "wakeAt"))
        }

        let requestCount = await scheduler.requestCallCount
        let scheduleCount = await scheduler.scheduleCallCount
        XCTAssertEqual(requestCount, 0)
        XCTAssertEqual(scheduleCount, 0)
    }

    func testPlanExpiringWhileAuthorizationRequestWaitsNeverSchedules() async throws {
        let scheduler = SuspendingAlarmSystemScheduler(suspendingAt: .authorizationRequest)
        let plan = DomainFixtures.makeAlarmPlan()
        let clock = ManualClock(startingAt: plan.wakeAt.addingTimeInterval(-60))
        let subject = AlarmPlanCoordinator(
            scheduler: scheduler,
            store: FailingAlarmRuntimeStore(),
            recoveryStore: InMemoryAlarmRuntimeStore(),
            clock: clock
        )
        let operation = Task {
            try await subject.confirmAndSchedule(
                plan,
                commandID: CommandID(rawValue: "expires-during-authorization")!
            )
        }

        await scheduler.waitUntilAuthorizationRequestStarts()
        clock.set(plan.wakeAt)
        await scheduler.resumeAuthorization(with: .authorized)

        do {
            _ = try await operation.value
            XCTFail("a plan that expires while authorization waits must not schedule")
        } catch let error as AppError {
            XCTAssertEqual(error, .invalidInput(fieldName: "wakeAt"))
        }
        let requestCount = await scheduler.requestCallCount
        let scheduleCount = await scheduler.scheduleCallCount
        XCTAssertEqual(requestCount, 1)
        XCTAssertEqual(scheduleCount, 0)
    }

    func testPlanExpiringWhileReconciliationWaitsNeverSchedules() async throws {
        let scheduler = SuspendingAlarmSystemScheduler(suspendingAt: .reconciliationQuery)
        let plan = DomainFixtures.makeAlarmPlan()
        let clock = ManualClock(startingAt: plan.wakeAt.addingTimeInterval(-60))
        let subject = AlarmPlanCoordinator(
            scheduler: scheduler,
            store: FailingAlarmRuntimeStore(),
            recoveryStore: InMemoryAlarmRuntimeStore(),
            clock: clock
        )
        let operation = Task {
            try await subject.confirmAndSchedule(
                plan,
                commandID: CommandID(rawValue: "expires-during-reconcile")!
            )
        }

        await scheduler.waitUntilReconciliationQueryStarts()
        clock.set(plan.wakeAt)
        await scheduler.resumeReconciliation()

        do {
            _ = try await operation.value
            XCTFail("a plan that expires while reconcile waits must not schedule")
        } catch let error as AppError {
            XCTAssertEqual(error, .invalidInput(fieldName: "wakeAt"))
        }
        let requestCount = await scheduler.requestCallCount
        let scheduleCount = await scheduler.scheduleCallCount
        XCTAssertEqual(requestCount, 0)
        XCTAssertEqual(scheduleCount, 0)
    }

    func testExpiredPlanWithSameCommandReturnsDurableReceiptWithoutRescheduling() async throws {
        let scheduler = FakeAlarmSystemScheduler()
        let store = FailingAlarmRuntimeStore()
        let plan = DomainFixtures.makeAlarmPlan()
        let command = CommandID(rawValue: "expired-idempotent-receipt")!
        let clock = ManualClock(startingAt: plan.wakeAt.addingTimeInterval(-60))
        let subject = AlarmPlanCoordinator(
            scheduler: scheduler,
            store: store,
            recoveryStore: InMemoryAlarmRuntimeStore(),
            clock: clock
        )

        let original = try await subject.confirmAndSchedule(plan, commandID: command)
        clock.set(plan.wakeAt)
        let restored = try await subject.confirmAndSchedule(plan, commandID: command)

        XCTAssertEqual(restored, original)
        let scheduleCount = await scheduler.scheduleCallCount
        XCTAssertEqual(scheduleCount, 1)
    }

    func testPermissionDeniedAndUnsupportedNeverReturnReceipt() async {
        for (status, expected) in [
            (AlarmSystemAuthorizationState.denied, AppError.alarmPermissionDenied),
            (.unsupported, .alarmUnsupportedSystem),
        ] {
            let scheduler = FakeAlarmSystemScheduler()
            await scheduler.setAuthorization(status)
            let subject = makeSubject(scheduler: scheduler)
            do {
                _ = try await subject.confirmAndSchedule(
                    DomainFixtures.makeAlarmPlan(),
                    commandID: CommandID(rawValue: "failure-\(status.rawValue)")!
                )
                XCTFail("must throw")
            } catch let error as AppError {
                XCTAssertEqual(error, expected)
            } catch {
                XCTFail("must map to AppError")
            }
        }
    }

    func testDeniedAuthorizationRequestDoesNotScheduleAndSameCommandCanRecover() async throws {
        let scheduler = FakeAlarmSystemScheduler()
        await scheduler.setAuthorization(.notDetermined)
        await scheduler.setRequestResult(.denied)
        let subject = makeSubject(scheduler: scheduler)
        let plan = DomainFixtures.makeAlarmPlan()
        let command = CommandID(rawValue: "permission-recovery")!

        do {
            _ = try await subject.confirmAndSchedule(plan, commandID: command)
            XCTFail("denied authorization must not return a receipt")
        } catch let error as AppError {
            XCTAssertEqual(error, .alarmPermissionDenied)
        }
        let scheduleCountAfterDenial = await scheduler.scheduleCallCount
        XCTAssertEqual(scheduleCountAfterDenial, 0)

        await scheduler.setAuthorization(.authorized)
        let receipt = try await subject.confirmAndSchedule(plan, commandID: command)
        XCTAssertEqual(receipt.commandID, command)
        let scheduleCountAfterRecovery = await scheduler.scheduleCallCount
        XCTAssertEqual(scheduleCountAfterRecovery, 1)
    }

    func testPersistenceFailureCompensatesAndAllowsSameCommandRetry() async throws {
        let scheduler = FakeAlarmSystemScheduler()
        let store = FailingAlarmRuntimeStore()
        await store.setFailStore(true)
        let recovery = InMemoryAlarmRuntimeStore()
        let subject = makeSubject(scheduler: scheduler, store: store, recovery: recovery)
        let plan = DomainFixtures.makeAlarmPlan()
        let command = CommandID(rawValue: "compensate")!

        do {
            _ = try await subject.confirmAndSchedule(plan, commandID: command)
            XCTFail("must not return false success")
        } catch let error as AppError {
            XCTAssertEqual(error, .alarmPersistenceFailed)
        }
        let cancelledCount = await scheduler.cancelledIDs.count
        let systemIsEmpty = await scheduler.scheduled.isEmpty
        XCTAssertEqual(cancelledCount, 1)
        XCTAssertTrue(systemIsEmpty)

        await store.setFailStore(false)
        let receipt = try await subject.confirmAndSchedule(plan, commandID: command)
        XCTAssertEqual(receipt.state, .scheduled)
        let scheduleCount = await scheduler.scheduleCallCount
        XCTAssertEqual(scheduleCount, 2)
    }

    func testFailedCompensationCreatesOrphanAndBlocksBlindRetry() async throws {
        let scheduler = FakeAlarmSystemScheduler()
        await scheduler.setCancelFailure(true)
        let store = FailingAlarmRuntimeStore()
        await store.setFailStore(true)
        let recovery = InMemoryAlarmRuntimeStore()
        let subject = makeSubject(scheduler: scheduler, store: store, recovery: recovery)
        let plan = DomainFixtures.makeAlarmPlan()
        let command = CommandID(rawValue: "orphan")!

        for _ in 0..<2 {
            do {
                _ = try await subject.confirmAndSchedule(plan, commandID: command)
                XCTFail("must block")
            } catch let error as AppError {
                XCTAssertEqual(error, .alarmOrphanNeedsAttention)
            }
        }
        let scheduleCount = await scheduler.scheduleCallCount
        XCTAssertEqual(scheduleCount, 1)
        let recoveryRecords = try await recovery.loadRecoveryRecords()
        XCTAssertEqual(recoveryRecords.first?.state, .orphanNeedsAttention)
    }

    func testPersistedOrphanBlocksBlindRetryAfterCoordinatorRestart() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("scenclock-alarm-orphan-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let recoveryURL = directory.appendingPathComponent("alarm-runtime.json")

        let scheduler = FakeAlarmSystemScheduler()
        await scheduler.setCancelFailure(true)
        let failingStore = FailingAlarmRuntimeStore()
        await failingStore.setFailStore(true)
        let firstRecoveryStore = JSONFileAlarmRuntimeStore(fileURL: recoveryURL)
        let plan = DomainFixtures.makeAlarmPlan()
        let command = CommandID(rawValue: "persisted-orphan")!
        let firstCoordinator = AlarmPlanCoordinator(
            scheduler: scheduler,
            store: failingStore,
            recoveryStore: firstRecoveryStore,
            clock: FixedClock(now)
        )

        do {
            _ = try await firstCoordinator.confirmAndSchedule(plan, commandID: command)
            XCTFail("failed compensation must create an orphan")
        } catch let error as AppError {
            XCTAssertEqual(error, .alarmOrphanNeedsAttention)
        }

        let restartedRecoveryStore = JSONFileAlarmRuntimeStore(fileURL: recoveryURL)
        let restartedCoordinator = AlarmPlanCoordinator(
            scheduler: scheduler,
            store: failingStore,
            recoveryStore: restartedRecoveryStore,
            clock: FixedClock(now)
        )
        do {
            _ = try await restartedCoordinator.confirmAndSchedule(plan, commandID: command)
            XCTFail("persisted orphan must block retry after restart")
        } catch let error as AppError {
            XCTAssertEqual(error, .alarmOrphanNeedsAttention)
        }
        let scheduleCount = await scheduler.scheduleCallCount
        XCTAssertEqual(scheduleCount, 1)
    }

    func testReconcileReportsAllFourLocalSystemCombinations() async throws {
        let scheduler = FakeAlarmSystemScheduler()
        let store = FailingAlarmRuntimeStore()
        let subject = makeSubject(scheduler: scheduler, store: store)
        let emptyReport = try await subject.reconcile()
        XCTAssertTrue(emptyReport.isConsistent)

        let plan = DomainFixtures.makeAlarmPlan()
        let receipt = try await subject.confirmAndSchedule(
            plan,
            commandID: CommandID(rawValue: "reconcile")!
        )
        let consistentReport = try await subject.reconcile()
        XCTAssertTrue(consistentReport.isConsistent)

        await scheduler.removeSystemAlarm(receipt.mainAlarmID)
        let localOnly = try await subject.reconcile()
        XCTAssertEqual(localOnly.localAlarmIDsMissingFromSystem, Set([receipt.mainAlarmID]))

        let unknown = MainAlarmID(rawValue: "unknown-system")!
        await scheduler.addSystemAlarm(unknown)
        let bothMismatch = try await subject.reconcile()
        XCTAssertEqual(bothMismatch.systemAlarmIDsMissingLocally, Set([unknown]))
    }

    func testRecoveryRecordRemovalFailureBlocksReconcileAndSchedulingUntilRetry() async throws {
        let scheduler = FakeAlarmSystemScheduler()
        let recovery = FailingAlarmRecoveryStore()
        let subject = makeSubject(scheduler: scheduler, recovery: recovery)
        let plan = DomainFixtures.makeAlarmPlan()
        let command = CommandID(rawValue: "recovery-remove-failure")!
        let record = AlarmRecoveryRecord(
            alarmPlanID: plan.id,
            commandID: command,
            mainAlarmID: MainAlarmID(rawValue: "already-compensated")!,
            createdAt: now,
            state: .compensatedFailure
        )
        try await recovery.storeRecoveryRecord(record)
        await recovery.setFailRemove(true)

        do {
            _ = try await subject.reconcile()
            XCTFail("remove failure must not return a consistent reconciliation report")
        } catch let error as AppError {
            XCTAssertEqual(error, .alarmPersistenceFailed)
        }
        let recordsAfterReconcileFailure = try await recovery.loadRecoveryRecords()
        XCTAssertEqual(recordsAfterReconcileFailure, [record])

        do {
            _ = try await subject.confirmAndSchedule(plan, commandID: command)
            XCTFail("confirm must not schedule while recovery cleanup is unresolved")
        } catch let error as AppError {
            XCTAssertEqual(error, .alarmPersistenceFailed)
        }
        let scheduleCountWhileUnresolved = await scheduler.scheduleCallCount
        XCTAssertEqual(scheduleCountWhileUnresolved, 0)
        let recordsAfterConfirmFailure = try await recovery.loadRecoveryRecords()
        XCTAssertEqual(recordsAfterConfirmFailure, [record])

        // 记录保留后，持久化恢复可用同一 commandID 重试；也可在恢复前供人工核对。
        await recovery.setFailRemove(false)
        let recoveredReport = try await subject.reconcile()
        XCTAssertTrue(recoveredReport.isConsistent)
        let recordsAfterRecovery = try await recovery.loadRecoveryRecords()
        XCTAssertTrue(recordsAfterRecovery.isEmpty)

        let receipt = try await subject.confirmAndSchedule(plan, commandID: command)
        XCTAssertEqual(receipt.commandID, command)
        let scheduleCountAfterRecovery = await scheduler.scheduleCallCount
        XCTAssertEqual(scheduleCountAfterRecovery, 1)
    }

    func testJSONRestartReturnsDurableReceiptWithoutDuplicateSystemAlarm() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("scenclock-alarm-restart-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("alarm-runtime.json")
        let scheduler = FakeAlarmSystemScheduler()
        let plan = DomainFixtures.makeAlarmPlan()
        let command = CommandID(rawValue: "restart-idempotency")!

        let firstStore = JSONFileAlarmRuntimeStore(fileURL: fileURL)
        let firstCoordinator = AlarmPlanCoordinator(
            scheduler: scheduler,
            store: firstStore,
            recoveryStore: firstStore,
            clock: FixedClock(now)
        )
        let first = try await firstCoordinator.confirmAndSchedule(plan, commandID: command)

        let restartedStore = JSONFileAlarmRuntimeStore(fileURL: fileURL)
        let restartedCoordinator = AlarmPlanCoordinator(
            scheduler: scheduler,
            store: restartedStore,
            recoveryStore: restartedStore,
            clock: FixedClock(now)
        )
        let restored = try await restartedCoordinator.confirmAndSchedule(plan, commandID: command)

        XCTAssertEqual(restored, first)
        let scheduleCount = await scheduler.scheduleCallCount
        XCTAssertEqual(scheduleCount, 1)
    }

    func testJSONRestartDoesNotReturnStaleReceiptWhenSystemAlarmIsMissing() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("scenclock-alarm-mismatch-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("alarm-runtime.json")
        let scheduler = FakeAlarmSystemScheduler()
        let plan = DomainFixtures.makeAlarmPlan()
        let command = CommandID(rawValue: "restart-mismatch")!

        let firstStore = JSONFileAlarmRuntimeStore(fileURL: fileURL)
        let firstCoordinator = AlarmPlanCoordinator(
            scheduler: scheduler,
            store: firstStore,
            recoveryStore: firstStore,
            clock: FixedClock(now)
        )
        let receipt = try await firstCoordinator.confirmAndSchedule(plan, commandID: command)
        await scheduler.removeSystemAlarm(receipt.mainAlarmID)

        let restartedStore = JSONFileAlarmRuntimeStore(fileURL: fileURL)
        let restartedCoordinator = AlarmPlanCoordinator(
            scheduler: scheduler,
            store: restartedStore,
            recoveryStore: restartedStore,
            clock: FixedClock(now)
        )
        do {
            _ = try await restartedCoordinator.confirmAndSchedule(plan, commandID: command)
            XCTFail("local-only receipt must not be returned as success")
        } catch let error as AppError {
            XCTAssertEqual(error, .alarmSystemMismatch)
        }
        let scheduleCount = await scheduler.scheduleCallCount
        XCTAssertEqual(scheduleCount, 1)
    }

    func testSoundFallbackAndProtectionAreReportedTruthfully() async throws {
        let scheduler = FakeAlarmSystemScheduler()
        await scheduler.setSoundFallback(true)
        let subject = makeSubject(scheduler: scheduler)
        let plan = DomainFixtures.makeAlarmPlan(soundPreset: .importantDay, wakeCheckPolicy: .singleCheck)
        let receipt = try await subject.confirmAndSchedule(
            plan,
            commandID: CommandID(rawValue: "fallback")!
        )

        XCTAssertTrue(receipt.didFallBackToSystemDefaultSound)
        XCTAssertEqual(receipt.wakeCheck, .behindFeatureFlagDisabled)
        XCTAssertEqual(receipt.protectionRemoteCompanion, .notImplementedInMVP)
    }

    func testUserCancellationQueriesSystemBeforeRemovingLocalReference() async throws {
        let scheduler = FakeAlarmSystemScheduler()
        let store = FailingAlarmRuntimeStore()
        let subject = makeSubject(scheduler: scheduler, store: store)
        let plan = DomainFixtures.makeAlarmPlan()
        let scheduled = try await subject.confirmAndSchedule(
            plan,
            commandID: CommandID(rawValue: "cancel-plan")!
        )

        let cancellation = try await subject.cancelScheduledPlan(alarmPlanID: plan.id)
        let remainingSystemIDs = await scheduler.scheduled
        let remainingReceipt = try await store.loadReceipt(alarmPlanID: plan.id)
        XCTAssertEqual(cancellation.mainAlarmID, scheduled.mainAlarmID)
        XCTAssertEqual(cancellation.cancelledAt, now)
        XCTAssertTrue(remainingSystemIDs.isEmpty)
        XCTAssertNil(remainingReceipt)
    }
}
