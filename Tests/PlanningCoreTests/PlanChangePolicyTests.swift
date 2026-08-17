// Tests/PlanningCoreTests/PlanChangePolicyTests.swift | Owner: 开发者 A（A2）
// 变更策略（ADR-0003）：unchanged / 受控提前 command / 超界提前交用户 /
// 延后永不静默 / 取消只提示不删闹钟 / commandID 确定性。

import XCTest
import Foundation
import CoreDomain
import PlanningCore
import TestSupport

final class PlanChangePolicyTests: XCTestCase {

    private let computedAt = DomainFixtures.date(year: 2026, month: 8, day: 17, hour: 21, minute: 0)

    private func makePolicy() -> PlanChangePolicy {
        PlanChangePolicy(clock: FixedClock(computedAt))
    }

    /// 把参考承诺的开始时刻平移，构造“日程变化”后的候选。
    private func movedCommitment(startsAt: Date) -> Commitment {
        Commitment(
            id: EventID(rawValue: "fixture-event-office-weekly")!,
            sourceKind: .systemCalendar,
            calendarSourceID: CalendarSourceID(rawValue: "fixture-source-icloud")!,
            title: "办公室周会",
            startsAt: startsAt,
            endsAt: startsAt.addingTimeInterval(3600),
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier,
            location: "办公室",
            acceptance: .accepted
        )
    }

    func test_unchanged_whenNothingMoved() throws {
        let outcome = try makePolicy().evaluateChange(
            current: DomainFixtures.makeAlarmPlan(),
            candidates: [DomainFixtures.makeCommitment()],
            advancePolicy: .disabled
        )
        XCTAssertEqual(outcome, .unchanged)
    }

    func test_advanceWithinPolicy_producesChangeCommandWithOldNewAndReason() throws {
        // 事件提前到 08:30 → wakeAt 06:40（提前 30 分钟，恰在允许上限）。
        let policy = AutoAdvancePolicy(isEnabled: true, maximumAdvance: Minutes(30)!)
        let outcome = try makePolicy().evaluateChange(
            current: DomainFixtures.makeAlarmPlan(),
            candidates: [movedCommitment(
                startsAt: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 8, minute: 30)
            )],
            advancePolicy: policy
        )
        guard case .advanceCommand(let command, let newPlan) = outcome else {
            return XCTFail("应为 advanceCommand，实际 \(outcome)")
        }
        XCTAssertEqual(command.alarmPlanID, DomainFixtures.makeAlarmPlan().id)
        XCTAssertEqual(command.previousWakeAt, DomainFixtures.wakeAt)
        XCTAssertEqual(command.proposedWakeAt, DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 6, minute: 40))
        XCTAssertEqual(command.reasonCode, .eventStartMovedEarlier)
        XCTAssertEqual(newPlan.wakeAt, command.proposedWakeAt)
    }

    func test_advanceBeyondPolicy_needsConfirmation() throws {
        // 事件提前到 08:00 → wakeAt 06:10（提前 60 分钟 > 上限 30）。
        let policy = AutoAdvancePolicy(isEnabled: true, maximumAdvance: Minutes(30)!)
        let outcome = try makePolicy().evaluateChange(
            current: DomainFixtures.makeAlarmPlan(),
            candidates: [movedCommitment(
                startsAt: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 8, minute: 0)
            )],
            advancePolicy: policy
        )
        guard case .needsConfirmation(let need, let newPlan) = outcome else {
            return XCTFail("应为 needsConfirmation，实际 \(outcome)")
        }
        XCTAssertEqual(need, .wakeAtEarlierBeyondPolicy)
        XCTAssertNotNil(newPlan)
    }

    func test_advanceWithDisabledPolicy_defaultsToNeedsConfirmation() throws {
        // 提前默认需要确认（AutoAdvancePolicy 默认关闭，OD-06）。
        let outcome = try makePolicy().evaluateChange(
            current: DomainFixtures.makeAlarmPlan(),
            candidates: [movedCommitment(
                startsAt: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 8, minute: 30)
            )],
            advancePolicy: .disabled
        )
        guard case .needsConfirmation(let need, _) = outcome else {
            return XCTFail("应为 needsConfirmation，实际 \(outcome)")
        }
        XCTAssertEqual(need, .wakeAtEarlierBeyondPolicy)
    }

    func test_postponement_neverSilentlyDelaysConfirmedAlarm() throws {
        // 事件延后到 09:30 → wakeAt 07:40：永不静默，交用户确认。
        let outcome = try makePolicy().evaluateChange(
            current: DomainFixtures.makeAlarmPlan(),
            candidates: [movedCommitment(
                startsAt: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 9, minute: 30)
            )],
            advancePolicy: AutoAdvancePolicy(isEnabled: true, maximumAdvance: Minutes(30)!)
        )
        guard case .needsConfirmation(let need, _) = outcome else {
            return XCTFail("应为 needsConfirmation，实际 \(outcome)")
        }
        XCTAssertEqual(need, .wakeAtLater)
    }

    func test_cancellation_onlyProducesNeedsAttention_neverDeletesAlarm() throws {
        // 候选为空（事件被取消）。
        let outcomeEmpty = try makePolicy().evaluateChange(
            current: DomainFixtures.makeAlarmPlan(),
            candidates: [],
            advancePolicy: .disabled
        )
        XCTAssertEqual(
            outcomeEmpty,
            .cancelledNeedsAttention(DomainFixtures.makeAlarmPlan().commitmentID)
        )
        // 事件仍在但失去资格（isCancelled = true）。
        var cancelled = DomainFixtures.makeCommitment()
        cancelled = Commitment(
            id: cancelled.id,
            sourceKind: cancelled.sourceKind,
            calendarSourceID: cancelled.calendarSourceID,
            title: cancelled.title,
            startsAt: cancelled.startsAt,
            endsAt: cancelled.endsAt,
            timeZoneIdentifier: cancelled.timeZoneIdentifier,
            location: cancelled.location,
            hasMeetingLink: cancelled.hasMeetingLink,
            acceptance: cancelled.acceptance,
            isAllDay: cancelled.isAllDay,
            isCancelled: true,
            userMarkedImportant: cancelled.userMarkedImportant
        )
        let outcomeCancelled = try makePolicy().evaluateChange(
            current: DomainFixtures.makeAlarmPlan(),
            candidates: [cancelled],
            advancePolicy: .disabled
        )
        XCTAssertEqual(
            outcomeCancelled,
            .cancelledNeedsAttention(DomainFixtures.makeAlarmPlan().commitmentID)
        )
    }

    func test_commitmentChanged_whenAnotherCandidateWins() throws {
        // 原承诺仍合格，但新增手动重要日得分更高 → 驱动承诺变更，交用户确认。
        let manual = Commitment(
            id: EventID(rawValue: "manual:vip")!,
            sourceKind: .manualImportantDay,
            title: "客户现场",
            startsAt: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 10, minute: 0),
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier,
            acceptance: .accepted,
            userMarkedImportant: true
        )
        let outcome = try makePolicy().evaluateChange(
            current: DomainFixtures.makeAlarmPlan(),
            candidates: [DomainFixtures.makeCommitment(), manual],
            advancePolicy: .disabled
        )
        guard case .needsConfirmation(let need, let newPlan) = outcome else {
            return XCTFail("应为 needsConfirmation，实际 \(outcome)")
        }
        XCTAssertEqual(need, .commitmentChanged)
        XCTAssertEqual(newPlan?.commitmentID, manual.id)
    }

    func test_advanceCommandID_isDeterministic() {
        let proposed = DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 6, minute: 40)
        let planID = AlarmPlanID(rawValue: "fixture-plan-2026-08-18")!
        let first = PlanChangePolicy.advanceCommandID(
            planID: planID, proposedWakeAt: proposed, reasonCode: .eventStartMovedEarlier
        )
        let second = PlanChangePolicy.advanceCommandID(
            planID: planID, proposedWakeAt: proposed, reasonCode: .eventStartMovedEarlier
        )
        XCTAssertEqual(first, second)
        XCTAssertTrue(first.rawValue.hasPrefix("adv:"))
        let otherReason = PlanChangePolicy.advanceCommandID(
            planID: planID, proposedWakeAt: proposed, reasonCode: .travelTimeIncreased
        )
        XCTAssertNotEqual(first, otherReason)
    }
}
