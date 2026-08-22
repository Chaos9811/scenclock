// Tests/IntegrationTests/MockGoldenPathIntegrationTests.swift
// Gate 3：承诺 -> 明早计划 -> 首页 -> 确认 -> Fake 排程 -> Fake 响铃 -> 清醒确认。
// 系统边界全部使用 Fake/InMemory/NoOp；不访问日历、天气、AlarmKit、网络或真实用户数据。

import ConfirmationFeature
import CoreDomain
import Foundation
import LifecycleCore
import MotionScenes
import TestSupport
import TomorrowFeature
import WeatherCore
import WakeFeature
import WakeSessionCore
import XCTest

private actor RecordingAlarmPlanCommanding: AlarmPlanCommanding {
    private let base: FakeAlarmPlanCommanding
    private(set) var receivedPlans: [AlarmPlan] = []

    init(base: FakeAlarmPlanCommanding) {
        self.base = base
    }

    func confirmAndSchedule(
        _ plan: AlarmPlan,
        commandID: CommandID
    ) async throws -> AlarmScheduleReceipt {
        receivedPlans.append(plan)
        return try await base.confirmAndSchedule(plan, commandID: commandID)
    }
}

final class MockGoldenPathIntegrationTests: XCTestCase {
    private let evening = DomainFixtures.date(
        year: 2026,
        month: 8,
        day: 17,
        hour: 21,
        minute: 0
    )

    func testCommitmentToAwakeConfirmationReplaysBothStateMachines() async throws {
        let clock = ManualClock(startingAt: evening)
        let calendarProvider = FakeCalendarProvider()
        let sourceID = CalendarSourceID(rawValue: "fixture-source-icloud")!
        await calendarProvider.setAuthorization(.fullAccess)
        await calendarProvider.setSources([
            CalendarSource(id: sourceID, displayName: "合成日历"),
        ])
        await calendarProvider.setCandidates([DomainFixtures.makeCommitment()])

        let backing = InMemorySettingsBacking()
        let templates = MorningTemplateStore(backing: backing)
        try await templates.save(DomainFixtures.makeOfficeTemplate())
        let planCache = PlanCacheStore(backing: backing)
        let planCoordinator = PlanRefreshCoordinator(dependencies: PlanRefreshDependencies(
            clock: clock,
            calendarProvider: calendarProvider,
            templates: templates,
            selections: CalendarSelectionStore(backing: backing),
            weatherLocations: WeatherLocationStore(backing: backing),
            manualDays: ManualImportantDayStore(backing: backing),
            planCache: planCache,
            weatherCache: WeatherCache()
        ))

        // 1. 合成承诺经唯一刷新入口得到一张可解释的明早计划卡。
        let refreshed = await planCoordinator.refresh(trigger: .appLaunch)
        guard case .suggested(let suggestedPlan, _) = refreshed.outcome else {
            return XCTFail("Gate 3 / planning：预期 suggested，实际为 \(refreshed.outcome)")
        }
        XCTAssertEqual(suggestedPlan.commitmentID, DomainFixtures.makeCommitment().id)
        XCTAssertEqual(suggestedPlan.wakeAt, DomainFixtures.wakeAt)
        XCTAssertEqual(suggestedPlan.latestActionAt, DomainFixtures.latestActionAt)
        XCTAssertEqual(suggestedPlan.reasonSummary, "明天 09:00 办公室周会")

        let tomorrow = TomorrowScreenModel(defaultProtectionEnabled: true).render(refreshed)
        guard case .suggested(let card) = tomorrow else {
            return XCTFail("Gate 3 / tomorrow：建议计划必须映射为单一主卡片，实际为 \(tomorrow)")
        }
        XCTAssertEqual(card.plan.id, suggestedPlan.id)
        XCTAssertTrue(card.protectionEnabled)
        XCTAssertNil(card.weatherAdvice, "无天气能力时必须自然隐藏建议，不得阻塞闭环")

        // 2. 用户明确确认后，只有 Fake 回执为 scheduled 才进入成功态。
        let fakeAlarm = FakeAlarmPlanCommanding(clock: clock)
        let recordingAlarm = RecordingAlarmPlanCommanding(base: fakeAlarm)
        let confirmation = ConfirmationFlowModel(
            commanding: recordingAlarm,
            templates: templates,
            clock: clock
        )
        let draft = ConfirmationDraft(
            source: card.plan,
            ringMode: .importantDay,
            protectionEnabled: card.protectionEnabled,
            wakeCheckPolicy: .singleCheck
        )
        let confirmationPhase = await confirmation.confirm(draft)
        guard case .scheduled(let receipt) = confirmationPhase else {
            return XCTFail("Gate 3 / confirmation：预期真实 scheduled 回执，实际为 \(confirmationPhase)")
        }
        XCTAssertTrue(receipt.isConsistent)
        XCTAssertEqual(receipt.alarmPlanID, card.plan.id)
        XCTAssertEqual(receipt.wakeCheck, .behindFeatureFlagDisabled)
        XCTAssertTrue(receipt.protectionLocalActive)
        XCTAssertEqual(receipt.protectionRemoteCompanion, .notImplementedInMVP)
        let scheduledCount = await fakeAlarm.distinctScheduledPlanCount
        XCTAssertEqual(scheduledCount, 1, "一次确认只能产生一个主要闹钟")

        let receivedPlans = await recordingAlarm.receivedPlans
        let confirmedAlarm = try XCTUnwrap(receivedPlans.first)
        try await planCoordinator.recordConfirmed(plan: card.plan, alarm: confirmedAlarm)
        let confirmedRefresh = await planCoordinator.refresh(trigger: .didBecomeActive)
        guard case .unchanged(let confirmedPlan) = confirmedRefresh.outcome else {
            return XCTFail("Gate 3 / restore：确认回写后同一承诺应为 unchanged，实际为 \(confirmedRefresh.outcome)")
        }
        let confirmedTomorrow = TomorrowScreenModel(defaultProtectionEnabled: true).render(confirmedRefresh)
        guard case .confirmedUnchanged(let confirmedCard) = confirmedTomorrow else {
            return XCTFail("Gate 3 / tomorrow：确认回写后必须显示已确认卡片，实际为 \(confirmedTomorrow)")
        }
        XCTAssertEqual(confirmedCard.plan, confirmedPlan)

        let cached = try await planCache.load()
        XCTAssertEqual(cached?.confirmedAlarm, confirmedAlarm)
        XCTAssertEqual(cached?.confirmedPlan, confirmedPlan)

        // 3. Fake 系统触发后，B 的 WakeSessionCoordinator 建立并持久化清醒会话。
        clock.set(confirmedPlan.wakeAt)
        let wakeStore = WakeSessionCore.InMemoryWakeSessionStore()
        let wakeCoordinator = WakeSessionCoordinator(
            store: wakeStore,
            backupScheduler: UnsupportedWakeCheckAlarmScheduler(),
            eventHandler: NoOpWakeEventHandler(),
            clock: clock,
            configuration: .disabled
        )
        let wakeSessionID = WakeSessionID(rawValue: "gate3-wake-session")!
        let active = try await wakeCoordinator.startSession(
            id: wakeSessionID,
            alarmPlanID: receipt.alarmPlanID,
            mainAlarmID: receipt.mainAlarmID
        )
        XCTAssertEqual(active.state, .active)
        XCTAssertEqual(active.triggeredAt, confirmedPlan.wakeAt)

        clock.advance(by: Minutes(1)!)
        let stopped = try await wakeCoordinator.stop(wakeSessionID: wakeSessionID)
        XCTAssertEqual(stopped.state, .stoppedPendingCheck)
        XCTAssertNil(stopped.wakeCheckAlarmID, "第二闹钟 feature flag 关闭时不得伪造备用闹钟")

        // 4. B 的 WakeFeature 通过领域协调器完成唯一一次清醒确认。
        let wakeViewState = WakeScreenViewState(
            wakeSessionID: wakeSessionID,
            sessionState: stopped.state,
            displayedTime: confirmedPlan.wakeAt,
            reasonSummary: confirmedPlan.reasonSummary,
            latestActionAt: confirmedPlan.latestActionAt,
            weatherActionText: nil,
            scene: WeatherScenePlanner.makePlan(
                descriptor: .neutralDawn,
                environment: WeatherSceneEnvironment(reduceMotion: true)
            ),
            localProtectionIsActive: receipt.protectionLocalActive,
            remoteCompanionStatus: receipt.protectionRemoteCompanion
        )
        let wakeFeature = WakeFeatureModel(
            initialState: wakeViewState,
            coordinator: wakeCoordinator,
            analytics: NoOpAnalyticsRecorder()
        )
        clock.advance(by: Minutes(1)!)
        let awakeViewState = await wakeFeature.confirmAwake()
        XCTAssertEqual(awakeViewState.sessionState, .awakeConfirmed)
        XCTAssertNil(awakeViewState.failure)
        XCTAssertFalse(awakeViewState.remoteProtectionIsActive)

        let awake = try await wakeStore.load(wakeSessionID: wakeSessionID)
        XCTAssertEqual(awake?.state, .awakeConfirmed)
        XCTAssertEqual(awake?.awakeConfirmedAt, clock.now())

        let completed = try await wakeCoordinator.complete(wakeSessionID: wakeSessionID)
        XCTAssertEqual(completed.state, .completed)
        let activeAfterCompletion = try await wakeCoordinator.restoreActiveSession()
        XCTAssertNil(activeAfterCompletion)

        // 5. 冻结 AlarmLifecycle 与 WakeSessionMachine 均可按本次真实检查点完整回放。
        var alarmState = AlarmLifecycleState.suggested
        var alarmReplay = [alarmState]
        for event in [
            AlarmLifecycleEvent.userConfirmed,
            .systemScheduleSucceeded,
            .systemTriggered,
            .userDismissed,
            .wakeCheckStarted,
            .awakeConfirmed,
            .sessionCompleted,
        ] {
            alarmState = try XCTUnwrap(
                AlarmLifecycleMachine.transition(from: alarmState, on: event),
                "Gate 3 / AlarmLifecycle：无法从 \(alarmState) 回放事件 \(event)"
            )
            alarmReplay.append(alarmState)
        }
        XCTAssertEqual(alarmReplay, [
            .suggested,
            .confirmed,
            .scheduled,
            .ringing,
            .dismissed,
            .wakeCheckPending,
            .awake,
            .completed,
        ])

        var wakeState = WakeSessionState.active
        var wakeReplay = [wakeState]
        for event in [
            WakeSessionEvent.alarmStopped,
            .awakeConfirmed,
            .completed,
        ] {
            wakeState = try XCTUnwrap(
                WakeSessionMachine.transition(from: wakeState, on: event),
                "Gate 3 / WakeSession：无法从 \(wakeState) 回放事件 \(event)"
            )
            wakeReplay.append(wakeState)
        }
        XCTAssertEqual(wakeReplay, [
            .active,
            .stoppedPendingCheck,
            .awakeConfirmed,
            .completed,
        ])
    }
}
