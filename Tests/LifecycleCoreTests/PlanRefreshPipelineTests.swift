// Tests/LifecycleCoreTests/PlanRefreshPipelineTests.swift
// A6 测试：固定管线（黄金路径/歧义/无权限手动闭环/读取失败 stale/选择过滤/窗口）。

import CalendarCore
import CoreDomain
import Foundation
import LifecycleCore
import TestSupport
import XCTest

final class PlanRefreshPipelineTests: XCTestCase {

    func test_goldenPath_suggestedPlanMatchesFixtures_andPersistsToCache() async throws {
        let env = await LifecycleTestEnvironment.make()
        let state = await env.coordinator.refresh(trigger: .appLaunch)

        guard case .suggested(let plan, _) = state.outcome else {
            return XCTFail("黄金路径应产出建议计划，实际：\(state.outcome)")
        }
        XCTAssertEqual(plan.wakeAt, DomainFixtures.wakeAt)
        XCTAssertEqual(plan.latestActionAt, DomainFixtures.latestActionAt)
        XCTAssertEqual(plan.hardDeadlineAt, DomainFixtures.hardDeadlineAt)
        XCTAssertFalse(state.isStale)
        XCTAssertEqual(state.lastUpdatedAt, LifecycleTestEnvironment.now)

        let record = try await env.planCache.load()
        XCTAssertEqual(record?.lastSuggestedPlan, plan, "建议计划必须落缓存（重启恢复）")
        XCTAssertNil(record?.confirmedAlarm, "未确认计划不得携带已确认闹钟")
        let published = await env.coordinator.currentState
        XCTAssertEqual(published, state)
    }

    func test_closeCandidates_produceNeedsConfirmation_notSilentGuess() async throws {
        let env = await LifecycleTestEnvironment.make()
        let base = DomainFixtures.eventStartsAt
        await env.calendarProvider.setCandidates([
            LifecycleTestEnvironment.movedCommitment(startsAt: base),
            LifecycleTestEnvironment.movedCommitment(startsAt: base.addingTimeInterval(5 * 60)),
        ])
        let state = await env.coordinator.refresh(trigger: .appLaunch)
        guard case .needsConfirmation(let need, let candidateIDs) = state.outcome else {
            return XCTFail("接近候选必须交用户确认，实际：\(state.outcome)")
        }
        XCTAssertEqual(need, .closeCandidates)
        XCTAssertEqual(candidateIDs.count, 2)
    }

    func test_deniedCalendarWithManualDay_completesSameLoop() async throws {
        let env = await LifecycleTestEnvironment.make()
        await env.calendarProvider.setAuthorization(.denied)
        let manual = try ManualImportantDayInput(
            localKey: "manual-key-1",
            title: "面试",
            startsAt: DomainFixtures.eventStartsAt,
            timeZoneIdentifier: "Asia/Shanghai"
        )
        try await env.manualDays.save(manual)

        let state = await env.coordinator.refresh(trigger: .appLaunch)
        guard case .suggested(let plan, _) = state.outcome else {
            return XCTFail("无日历权限时手动重要日必须等价闭环，实际：\(state.outcome)")
        }
        XCTAssertEqual(plan.commitmentID.rawValue, "manual:manual-key-1")
    }

    func test_deniedCalendarWithoutManualDay_isUnavailable() async {
        let env = await LifecycleTestEnvironment.make()
        await env.calendarProvider.setAuthorization(.denied)
        let state = await env.coordinator.refresh(trigger: .appLaunch)
        XCTAssertEqual(state.outcome, .unavailable(.calendarAccessDenied(.denied)))
        XCTAssertFalse(state.isStale, "无缓存时不标记 stale")
        XCTAssertNil(state.lastDisplayablePlan)
    }

    func test_readFailure_keepsLastDisplayableState_andMarksStale_noCancelCommand() async throws {
        let env = await LifecycleTestEnvironment.make()
        let first = await env.coordinator.refresh(trigger: .appLaunch)
        guard case .suggested(let plan, _) = first.outcome else {
            return XCTFail("前置建议失败")
        }

        await env.calendarProvider.setReadError(.calendarReadFailed)
        let state = await env.coordinator.refresh(trigger: .didBecomeActive)
        XCTAssertEqual(state.outcome, .unavailable(.calendarReadFailed))
        XCTAssertTrue(state.isStale, "读取失败必须标记 stale，不得伪装已更新")
        XCTAssertEqual(state.lastDisplayablePlan, plan, "必须保留最近可显示状态")

        let record = try await env.planCache.load()
        XCTAssertEqual(record?.lastSuggestedPlan, plan, "读取失败不得清除缓存")
    }

    func test_readFailureWithoutCache_isUnavailableNotStale() async {
        let env = await LifecycleTestEnvironment.make()
        await env.calendarProvider.setReadError(.calendarReadFailed)
        let state = await env.coordinator.refresh(trigger: .appLaunch)
        XCTAssertEqual(state.outcome, .unavailable(.calendarReadFailed))
        XCTAssertFalse(state.isStale)
    }

    func test_selectionFilter_disablesSourceCandidates_manualDaysUnaffected() async throws {
        let env = await LifecycleTestEnvironment.make()
        try await env.selections.save([
            CalendarSelection(sourceID: LifecycleTestEnvironment.fixtureSourceID, isEnabled: false, priority: 1),
        ])
        let manual = try ManualImportantDayInput(
            localKey: "manual-key-2",
            title: "体检",
            startsAt: DomainFixtures.eventStartsAt.addingTimeInterval(2 * 3600),
            timeZoneIdentifier: "Asia/Shanghai"
        )
        try await env.manualDays.save(manual)

        let state = await env.coordinator.refresh(trigger: .settingsChanged)
        guard case .suggested(let plan, _) = state.outcome else {
            return XCTFail("禁用来源后手动重要日仍应可规划，实际：\(state.outcome)")
        }
        XCTAssertEqual(plan.commitmentID.rawValue, "manual:manual-key-2", "过滤不得影响手动重要日")
    }

    func test_selectionFilter_allDisabled_noManual_givesNoQualifiedCandidates() async throws {
        let env = await LifecycleTestEnvironment.make()
        try await env.selections.save([
            CalendarSelection(sourceID: LifecycleTestEnvironment.fixtureSourceID, isEnabled: false, priority: 1),
        ])
        let state = await env.coordinator.refresh(trigger: .settingsChanged)
        guard case .needsConfirmation(let need, _) = state.outcome else {
            return XCTFail("无合格候选应进入确认，实际：\(state.outcome)")
        }
        XCTAssertEqual(need, .noQualifiedCandidates)
    }

    func test_manualDayOutsideWindow_isIgnored() async throws {
        let env = await LifecycleTestEnvironment.make()
        await env.calendarProvider.setCandidates([])
        let farAway = try ManualImportantDayInput(
            localKey: "manual-key-3",
            title: "远期航班",
            startsAt: LifecycleTestEnvironment.now.addingTimeInterval(72 * 3600),
            timeZoneIdentifier: "Asia/Shanghai"
        )
        try await env.manualDays.save(farAway)
        let state = await env.coordinator.refresh(trigger: .appLaunch)
        guard case .needsConfirmation(let need, _) = state.outcome else {
            return XCTFail("窗口外手动日不得参与规划，实际：\(state.outcome)")
        }
        XCTAssertEqual(need, .noQualifiedCandidates)
    }

    func test_savedTemplateIsUsedByPipeline() async throws {
        let env = await LifecycleTestEnvironment.make()
        // 线上模板会改变时间推导：09:00 线上 → wakeAt = 09:00 - 30 - 10 - 10 = 08:10。
        try await env.templates.save(DomainFixtures.makeOnlineTemplate())
        // 候选带会议链接 → 推断线上形态。
        let onlineCandidate = Commitment(
            id: EventID(rawValue: "fixture-event-online")!,
            sourceKind: .systemCalendar,
            calendarSourceID: LifecycleTestEnvironment.fixtureSourceID,
            title: "远程评审",
            startsAt: DomainFixtures.eventStartsAt,
            endsAt: DomainFixtures.eventStartsAt.addingTimeInterval(3600),
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier,
            location: nil,
            hasMeetingLink: true,
            acceptance: .accepted,
            isAllDay: false,
            isCancelled: false,
            userMarkedImportant: false
        )
        await env.calendarProvider.setCandidates([onlineCandidate])

        let state = await env.coordinator.refresh(trigger: .userInitiated)
        guard case .suggested(let plan, _) = state.outcome else {
            return XCTFail("应产出建议，实际：\(state.outcome)")
        }
        XCTAssertEqual(plan.breakdown.format, .online)
        XCTAssertEqual(plan.wakeAt, DomainFixtures.eventStartsAt.addingTimeInterval(-50 * 60))
    }
}
