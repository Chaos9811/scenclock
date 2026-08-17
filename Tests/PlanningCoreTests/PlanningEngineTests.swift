// Tests/PlanningCoreTests/PlanningEngineTests.swift | Owner: 开发者 A（A2）
// 引擎：黄金路径可解释输出、默认模板、线上推断、ambiguity/wakeTimeInPast 透传、幂等重算。

import XCTest
import Foundation
import CoreDomain
import PlanningCore
import TestSupport

final class PlanningEngineTests: XCTestCase {

    /// 计划计算时刻：前一晚 21:00（参考日）。
    private let computedAt = DomainFixtures.date(year: 2026, month: 8, day: 17, hour: 21, minute: 0)

    private func makeEngine() -> PlanningEngine {
        PlanningEngine(clock: FixedClock(computedAt))
    }

    func test_goldenPath_planMatchesFrozenFixturesAndIsExplainable() throws {
        let outcome = try makeEngine().plan(
            PlanComputationRequest(candidates: [DomainFixtures.makeCommitment()])
        )
        guard case .planned(let plan, let explanation) = outcome else {
            return XCTFail("应为 planned，实际 \(outcome)")
        }
        XCTAssertEqual(plan.commitmentID, DomainFixtures.makeCommitment().id)
        XCTAssertEqual(plan.eventStartsAt, DomainFixtures.eventStartsAt)
        XCTAssertEqual(plan.hardDeadlineAt, DomainFixtures.hardDeadlineAt)
        XCTAssertEqual(plan.latestActionAt, DomainFixtures.latestActionAt)
        XCTAssertEqual(plan.wakeAt, DomainFixtures.wakeAt)
        XCTAssertEqual(plan.timeZoneIdentifier, DomainFixtures.timeZoneIdentifier)
        XCTAssertEqual(plan.reasonSummary, "明天 09:00 办公室周会")
        XCTAssertEqual(plan.computedAt, computedAt)
        // 可解释：依据完整。
        XCTAssertEqual(plan.breakdown.preparation, Minutes(50))
        XCTAssertEqual(plan.breakdown.travel, Minutes(40))
        XCTAssertEqual(plan.breakdown.arrivalBuffer, Minutes(10))
        XCTAssertEqual(plan.breakdown.wakeBuffer, Minutes(10))
        XCTAssertTrue(explanation.matchedReasons.contains(.acceptedStatus))
        XCTAssertTrue(explanation.matchedReasons.contains(.hasLocationOrMeetingLink))
    }

    func test_defaultTemplates_areUsedWhenNoneProvided() throws {
        // 无模板：到场候选使用内置办公室模板，数值与黄金路径一致。
        let outcome = try makeEngine().plan(
            PlanComputationRequest(candidates: [DomainFixtures.makeCommitment()], template: nil)
        )
        guard case .planned(let plan, _) = outcome else { return XCTFail("应为 planned") }
        XCTAssertEqual(plan.wakeAt, DomainFixtures.wakeAt)
        XCTAssertEqual(plan.breakdown.format, .inPerson)
    }

    func test_onlineCandidate_usesOnlineTemplateByInference() throws {
        let online = Commitment(
            id: EventID(rawValue: "evt-standup")!,
            sourceKind: .systemCalendar,
            title: "跨区站会",
            startsAt: DomainFixtures.eventStartsAt,
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier,
            hasMeetingLink: true,
            acceptance: .accepted
        )
        let outcome = try makeEngine().plan(PlanComputationRequest(candidates: [online]))
        guard case .planned(let plan, _) = outcome else { return XCTFail("应为 planned") }
        XCTAssertEqual(plan.breakdown.format, .online)
        XCTAssertEqual(plan.hardDeadlineAt, DomainFixtures.eventStartsAt)
        XCTAssertEqual(plan.wakeAt, DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 8, minute: 10))
    }

    func test_travelOverride_changesDerivedTimes() throws {
        let outcome = try makeEngine().plan(PlanComputationRequest(
            candidates: [DomainFixtures.makeCommitment()],
            travelOverride: Minutes(70)
        ))
        guard case .planned(let plan, _) = outcome else { return XCTFail("应为 planned") }
        XCTAssertEqual(plan.wakeAt, DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 6, minute: 40))
    }

    func test_closeCandidates_engineReturnsNeedsConfirmation() throws {
        let a = Commitment(
            id: EventID(rawValue: "evt-a")!, sourceKind: .systemCalendar,
            title: "例会 A", startsAt: DomainFixtures.eventStartsAt,
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier, acceptance: .accepted
        )
        let b = Commitment(
            id: EventID(rawValue: "evt-b")!, sourceKind: .systemCalendar,
            title: "例会 B",
            startsAt: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 15, minute: 0),
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier, acceptance: .accepted
        )
        let outcome = try makeEngine().plan(PlanComputationRequest(candidates: [a, b]))
        guard case .needsConfirmation(let need, let ids, let at) = outcome else {
            return XCTFail("应为 needsConfirmation，实际 \(outcome)")
        }
        XCTAssertEqual(need, .closeCandidates)
        XCTAssertEqual(ids.count, 2)
        XCTAssertEqual(at, computedAt)
    }

    func test_wakeTimeInPast_returnsNeedsConfirmation() throws {
        // 计算时刻已是事件当天 08:00：推导出的 07:10 起床已过。
        let engine = PlanningEngine(clock: FixedClock(
            DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 8, minute: 0)
        ))
        let outcome = try engine.plan(
            PlanComputationRequest(candidates: [DomainFixtures.makeCommitment()])
        )
        guard case .needsConfirmation(let need, _, _) = outcome else {
            return XCTFail("应为 needsConfirmation，实际 \(outcome)")
        }
        XCTAssertEqual(need, .wakeTimeInPast)
    }

    func test_recomputation_isIdempotent() throws {
        let engine = makeEngine()
        let request = PlanComputationRequest(candidates: [DomainFixtures.makeCommitment()])
        guard case .planned(let first, _) = try engine.plan(request),
              case .planned(let second, _) = try engine.plan(request) else {
            return XCTFail("应为 planned")
        }
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.id, second.id)
        XCTAssertEqual(
            first.id,
            PlanningEngine.planID(
                commitmentID: DomainFixtures.makeCommitment().id,
                eventStartsAt: DomainFixtures.eventStartsAt
            )
        )
    }

    func test_earlyShift_wakeAtFallsEarlyMorningSameDay() throws {
        let earlyShift = Commitment(
            id: EventID(rawValue: "evt-early-shift")!, sourceKind: .systemCalendar,
            title: "早班",
            startsAt: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 5, minute: 0),
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier,
            acceptance: .accepted
        )
        let outcome = try makeEngine().plan(PlanComputationRequest(candidates: [earlyShift]))
        guard case .planned(let plan, _) = outcome else { return XCTFail("应为 planned") }
        // 05:00 - 10 - 40 - 50 - 10（共 110 分钟）= 当日凌晨 03:10
        XCTAssertEqual(plan.wakeAt, DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 3, minute: 10))
        XCTAssertEqual(plan.reasonSummary, "明天 05:00 早班")
    }
}
