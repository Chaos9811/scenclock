import AlarmCore
import AnalyticsCore
import CoreDomain
import MotionScenes
import TestSupport
import WakeFeature
import WakeSessionCore
import XCTest

private actor WakeCoordinatorStub: WakeSessionCoordinating {
    var session: WakeSession
    private(set) var confirmCount = 0

    init(session: WakeSession) { self.session = session }
    func restoreActiveSession() async throws -> WakeSession? { session }
    func stop(wakeSessionID: WakeSessionID) async throws -> WakeSession { session }
    func confirmAwake(wakeSessionID: WakeSessionID) async throws -> WakeSession {
        confirmCount += 1
        session.state = .awakeConfirmed
        return session
    }
    func handleWakeCheckTimeout(wakeSessionID: WakeSessionID) async throws -> WakeSession {
        session.state = .backupRinging
        return session
    }
    func complete(wakeSessionID: WakeSessionID) async throws -> WakeSession {
        session.state = .completed
        return session
    }
    func cancel(wakeSessionID: WakeSessionID) async throws -> WakeSession {
        session.state = .cancelled
        return session
    }
}

private actor AnalyticsSpy: AnalyticsRecording {
    private(set) var records: [RecordedAnalyticsEvent] = []
    var events: [AnalyticsEvent] { records.map(\.event) }
    func record(_ event: AnalyticsEvent, context: AnalyticsEventContext) async {
        records.append(RecordedAnalyticsEvent(event: event, context: context))
    }
}

private actor AlarmCommandStub: AlarmPlanCommanding {
    var failure: AppError?
    private(set) var commands: [CommandID] = []
    private let receipt: AlarmScheduleReceipt

    init(receipt: AlarmScheduleReceipt, failure: AppError? = nil) {
        self.receipt = receipt
        self.failure = failure
    }

    func confirmAndSchedule(_ plan: AlarmPlan, commandID: CommandID) async throws -> AlarmScheduleReceipt {
        commands.append(commandID)
        if let failure { throw failure }
        return receipt
    }
    func setFailure(_ value: AppError?) { failure = value }
}

private struct ReconcilerStub: AlarmReconciling {
    let report: AlarmReconciliationReport
    func reconcile() async throws -> AlarmReconciliationReport { report }
}

private actor TriggerBox {
    var values: [PlanRefreshTrigger] = []
    func append(_ value: PlanRefreshTrigger) { values.append(value) }
}

private actor LifecycleTrace {
    var steps: [String] = []
    func append(_ step: String) { steps.append(step) }
}

final class WakeFeatureTests: XCTestCase {
    private func makeSession() -> WakeSession {
        WakeSession(
            id: WakeSessionID(rawValue: "wake-feature")!,
            alarmPlanID: AlarmPlanID(rawValue: "wake-feature-plan")!,
            mainAlarmID: MainAlarmID(rawValue: "wake-feature-main")!,
            triggeredAt: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 7, minute: 10),
            state: .stoppedPendingCheck
        )
    }

    private func makeViewState(_ session: WakeSession) -> WakeScreenViewState {
        WakeScreenViewState(
            wakeSessionID: session.id,
            sessionState: session.state,
            displayedTime: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 7, minute: 10),
            reasonSummary: "重要日",
            latestActionAt: DomainFixtures.latestActionAt,
            weatherActionText: nil,
            scene: WeatherScenePlanner.makePlan(
                descriptor: .neutralDawn,
                environment: WeatherSceneEnvironment(reduceMotion: true)
            ),
            localProtectionIsActive: true,
            remoteCompanionStatus: .notImplementedInMVP
        )
    }

    func testConfirmAwakeUpdatesStateAndRepeatedTapIsSuppressed() async {
        let session = makeSession()
        let coordinator = WakeCoordinatorStub(session: session)
        let analytics = AnalyticsSpy()
        let model = WakeFeatureModel(
            initialState: makeViewState(session),
            coordinator: coordinator,
            analytics: analytics
        )

        let awake = await model.confirmAwake()
        let repeated = await model.confirmAwake()
        let confirmCount = await coordinator.confirmCount
        let events = await analytics.events
        XCTAssertEqual(awake.sessionState, .awakeConfirmed)
        XCTAssertEqual(repeated, awake)
        XCTAssertEqual(confirmCount, 1)
        XCTAssertEqual(events, [.awakeConfirmed])
    }

    func testNoWeatherUsesNeutralStaticDawnAndNoAdvice() {
        let state = makeViewState(makeSession())
        XCTAssertNil(state.weatherActionText)
        XCTAssertEqual(state.scene.descriptor, .neutralDawn)
        XCTAssertEqual(state.scene.motionMode, .staticGradient)
        XCTAssertFalse(state.remoteProtectionIsActive)
    }

    func testLifecycleRefreshStillRunsWhenAlarmReconcileFails() async {
        let box = TriggerBox()
        let lifecycle = ApplicationLifecycleCoordinator(actions: ApplicationLifecycleActions(
            refreshPlan: { trigger in await box.append(trigger) },
            reconcileAlarms: { throw AppError.alarmSystemMismatch }
        ))
        let report = await lifecycle.handle(.foregroundReturn)
        let triggers = await box.values
        XCTAssertTrue(report.planRefreshRan)
        XCTAssertFalse(report.alarmReconcileSucceeded)
        XCTAssertEqual(triggers, [.foregroundReturn])
    }

    func testLifecycleReconcilesBeforeRefreshingPlan() async {
        let trace = LifecycleTrace()
        let lifecycle = ApplicationLifecycleCoordinator(actions: ApplicationLifecycleActions(
            refreshPlan: { trigger in await trace.append("refresh:\(trigger)") },
            reconcileAlarms: { await trace.append("reconcile") }
        ))

        let report = await lifecycle.handle(.launch)
        let steps = await trace.steps

        XCTAssertTrue(report.alarmReconcileSucceeded)
        XCTAssertTrue(report.planRefreshRan)
        XCTAssertEqual(steps, ["reconcile", "refresh:appLaunch"])
    }

    func testPermissionRecoveryReusesSameCommandAndRequiresReceipt() async {
        let plan = DomainFixtures.makeAlarmPlan()
        let command = CommandID(rawValue: "recovery-command")!
        let receipt = AlarmScheduleReceipt(
            alarmPlanID: plan.id,
            mainAlarmID: MainAlarmID(rawValue: "recovered-main")!,
            commandID: command,
            scheduledAt: DomainFixtures.date(year: 2026, month: 8, day: 17, hour: 21, minute: 30),
            state: .scheduled,
            didFallBackToSystemDefaultSound: false,
            wakeCheck: .notApplicable,
            protectionLocalActive: true,
            protectionRemoteCompanion: .notImplementedInMVP
        )
        let alarm = AlarmCommandStub(receipt: receipt, failure: .alarmPermissionDenied)
        let recovery = AlarmConfirmationRecoveryCoordinator(
            plan: plan,
            commandID: command,
            alarmCommand: alarm,
            reconciler: ReconcilerStub(report: AlarmReconciliationReport(
                localAlarmIDsMissingFromSystem: [],
                systemAlarmIDsMissingLocally: [],
                unresolvedRecoveryRecords: []
            )),
            analytics: AnalyticsCore.NoOpAnalyticsRecorder()
        )

        let denied = await recovery.confirm()
        XCTAssertEqual(denied, .failed(error: .alarmPermissionDenied, action: .openSystemSettingsThenReconcile))
        await alarm.setFailure(nil)
        let recovered = await recovery.returnedFromSystemSettings()
        XCTAssertEqual(recovered, .scheduled(receipt))
        let commands = await alarm.commands
        XCTAssertEqual(commands, [command, command])
    }

    func testPermissionRecoveryDoesNotReportSuccessWhenPermissionIsStillDenied() async {
        let plan = DomainFixtures.makeAlarmPlan()
        let command = CommandID(rawValue: "recovery-still-denied")!
        let placeholderReceipt = AlarmScheduleReceipt(
            alarmPlanID: plan.id,
            mainAlarmID: MainAlarmID(rawValue: "never-scheduled")!,
            commandID: command,
            scheduledAt: DomainFixtures.date(year: 2026, month: 8, day: 17, hour: 21, minute: 30),
            state: .scheduled,
            didFallBackToSystemDefaultSound: false,
            wakeCheck: .notApplicable,
            protectionLocalActive: true,
            protectionRemoteCompanion: .notImplementedInMVP
        )
        let alarm = AlarmCommandStub(receipt: placeholderReceipt, failure: .alarmPermissionDenied)
        let analytics = AnalyticsSpy()
        let recovery = AlarmConfirmationRecoveryCoordinator(
            plan: plan,
            commandID: command,
            alarmCommand: alarm,
            reconciler: ReconcilerStub(report: AlarmReconciliationReport(
                localAlarmIDsMissingFromSystem: [],
                systemAlarmIDsMissingLocally: [],
                unresolvedRecoveryRecords: []
            )),
            analytics: analytics
        )

        let state = await recovery.returnedFromSystemSettings()
        let records = await analytics.records

        XCTAssertEqual(state, .failed(
            error: .alarmPermissionDenied,
            action: .openSystemSettingsThenReconcile
        ))
        XCTAssertEqual(records, [
            RecordedAnalyticsEvent(
                event: .alarmScheduleOutcome,
                context: AnalyticsEventContext(outcome: .failure)
            ),
            RecordedAnalyticsEvent(
                event: .permissionRecoveryOutcome,
                context: AnalyticsEventContext(outcome: .failure)
            ),
        ])
    }
}
