// Tests/LifecycleCoreTests/ChangePolicyAndConfirmationTests.swift
// A6 测试：确认回写 + A2 变更策略接入。
// 纪律：协调器只产出差异结果与命令对象；绝不直接更新/取消/静默延后闹钟。

import CalendarCore
import CoreDomain
import Foundation
import LifecycleCore
import TestSupport
import XCTest

final class ChangePolicyAndConfirmationTests: XCTestCase {

    private func confirmFixturePlan(in env: LifecycleTestEnvironment.Environment) async throws {
        try await env.coordinator.recordConfirmed(
            plan: DomainFixtures.makeMorningPlan(),
            alarm: DomainFixtures.makeAlarmPlan()
        )
    }

    func test_confirmedPlanUnchanged_whenCandidatesDoNotMove() async throws {
        let env = await LifecycleTestEnvironment.make()
        try await confirmFixturePlan(in: env)
        let state = await env.coordinator.refresh(trigger: .calendarChanged(.storeDidChange))
        XCTAssertEqual(state.outcome, .unchanged(DomainFixtures.makeMorningPlan()))
    }

    func test_eventMovedEarlier_withinDisabledPolicy_needsConfirmation() async throws {
        let env = await LifecycleTestEnvironment.make()  // AutoAdvancePolicy 默认关闭（OD-06）
        try await confirmFixturePlan(in: env)
        await env.calendarProvider.setCandidates([
            LifecycleTestEnvironment.movedCommitment(startsAt: DomainFixtures.eventStartsAt.addingTimeInterval(-30 * 60)),
        ])
        let state = await env.coordinator.refresh(trigger: .calendarChanged(.storeDidChange))
        guard case .changeNeedsConfirmation(let need, let newPlan) = state.outcome else {
            return XCTFail("策略关闭时提前必须交用户确认，实际：\(state.outcome)")
        }
        XCTAssertEqual(need, .wakeAtEarlierBeyondPolicy)
        XCTAssertEqual(newPlan?.wakeAt, DomainFixtures.wakeAt.addingTimeInterval(-30 * 60))
    }

    func test_eventMovedEarlier_withinEnabledPolicy_producesAdvanceCommand() async throws {
        let env = await LifecycleTestEnvironment.make(
            advancePolicy: AutoAdvancePolicy(isEnabled: true, maximumAdvance: Minutes(30)!)
        )
        try await confirmFixturePlan(in: env)
        await env.calendarProvider.setCandidates([
            LifecycleTestEnvironment.movedCommitment(startsAt: DomainFixtures.eventStartsAt.addingTimeInterval(-30 * 60)),
        ])
        let state = await env.coordinator.refresh(trigger: .calendarChanged(.storeDidChange))
        guard case .advanceProposed(let command, let newPlan) = state.outcome else {
            return XCTFail("受控提前必须产出命令，实际：\(state.outcome)")
        }
        XCTAssertEqual(command.alarmPlanID, DomainFixtures.makeAlarmPlan().id)
        XCTAssertEqual(command.previousWakeAt, DomainFixtures.wakeAt)
        XCTAssertEqual(command.proposedWakeAt, DomainFixtures.wakeAt.addingTimeInterval(-30 * 60))
        XCTAssertEqual(command.reasonCode, .eventStartMovedEarlier)
        XCTAssertEqual(newPlan.wakeAt, command.proposedWakeAt)
    }

    func test_setAdvancePolicy_takesEffectOnLaterRefreshes() async throws {
        let env = await LifecycleTestEnvironment.make()
        try await confirmFixturePlan(in: env)
        await env.calendarProvider.setCandidates([
            LifecycleTestEnvironment.movedCommitment(startsAt: DomainFixtures.eventStartsAt.addingTimeInterval(-20 * 60)),
        ])
        let before = await env.coordinator.refresh(trigger: .calendarChanged(.storeDidChange))
        guard case .changeNeedsConfirmation = before.outcome else {
            return XCTFail("默认策略关闭必须需确认，实际：\(before.outcome)")
        }
        await env.coordinator.setAdvancePolicy(AutoAdvancePolicy(isEnabled: true, maximumAdvance: Minutes(30)!))
        let after = await env.coordinator.refresh(trigger: .settingsChanged)
        guard case .advanceProposed = after.outcome else {
            return XCTFail("启用策略后 20 分钟提前应产出命令，实际：\(after.outcome)")
        }
    }

    func test_eventMovedLater_neverSilent_needsConfirmation() async throws {
        let env = await LifecycleTestEnvironment.make(
            advancePolicy: AutoAdvancePolicy(isEnabled: true, maximumAdvance: Minutes(30)!)
        )
        try await confirmFixturePlan(in: env)
        await env.calendarProvider.setCandidates([
            LifecycleTestEnvironment.movedCommitment(startsAt: DomainFixtures.eventStartsAt.addingTimeInterval(30 * 60)),
        ])
        let state = await env.coordinator.refresh(trigger: .calendarChanged(.storeDidChange))
        guard case .changeNeedsConfirmation(let need, _) = state.outcome else {
            return XCTFail("延后永不静默，实际：\(state.outcome)")
        }
        XCTAssertEqual(need, .wakeAtLater)
    }

    func test_originalCommitmentVanished_cancelledNeedsAttention_alarmRecordPreserved() async throws {
        let env = await LifecycleTestEnvironment.make()
        try await confirmFixturePlan(in: env)
        await env.calendarProvider.setCandidates([])
        let state = await env.coordinator.refresh(trigger: .calendarChanged(.storeDidChange))
        XCTAssertEqual(state.outcome, .cancelledNeedsAttention(EventID(rawValue: "fixture-event-office-weekly")!))

        let record = try await env.planCache.load()
        XCTAssertNotNil(record?.confirmedAlarm, "取消语义只提示用户，绝不删除已确认闹钟记录")
    }

    func test_commitmentChanged_whenDifferentCandidateWins() async throws {
        let env = await LifecycleTestEnvironment.make()
        try await confirmFixturePlan(in: env)
        // 原承诺仍在场（不触发取消语义），但更强的手动重要日胜出 → 换承诺需确认。
        let manual = try ManualImportantDayInput(
            localKey: "manual-replacement",
            title: "航班",
            startsAt: DomainFixtures.eventStartsAt.addingTimeInterval(-3600),
            timeZoneIdentifier: "Asia/Shanghai"
        )
        try await env.manualDays.save(manual)
        let state = await env.coordinator.refresh(trigger: .calendarChanged(.storeDidChange))
        guard case .changeNeedsConfirmation(let need, let newPlan) = state.outcome else {
            return XCTFail("换承诺必须交用户确认，实际：\(state.outcome)")
        }
        XCTAssertEqual(need, .commitmentChanged)
        XCTAssertEqual(newPlan?.commitmentID.rawValue, "manual:manual-replacement")
    }

    func test_recordConfirmed_warmsWeatherCacheAtConfirmationTime() async throws {
        let env = await LifecycleTestEnvironment.make(weatherMode: .success(LifecycleTestEnvironment.rainySnapshot()))
        try await env.weatherLocations.save(LifecycleTestEnvironment.beijingPreference)
        try await confirmFixturePlan(in: env)
        let cached = await env.weatherCache.snapshot(
            for: LifecycleTestEnvironment.beijingPreference,
            now: LifecycleTestEnvironment.now
        )
        XCTAssertEqual(cached, LifecycleTestEnvironment.rainySnapshot(), "确认时必须缓存天气（确认时缓存策略）")
    }
}
