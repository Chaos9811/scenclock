// Tests/PlanningCoreTests/PlanningTimeCalculatorTests.swift | Owner: 开发者 A（A2）
// 时间公式：到场/线上黄金数值、模板形态校验、非法时长、travelOverride、
// 跨午夜、DST（America/New_York 秋季回拨）、航班出发地时区语义。

import XCTest
import Foundation
import CoreDomain
import PlanningCore
import TestSupport

final class PlanningTimeCalculatorTests: XCTestCase {

    // MARK: 公式

    func test_inPerson_goldenPathMatchesFrozenFixtures() throws {
        let breakdown = try PlanningTimeCalculator.breakdown(
            format: .inPerson, template: DomainFixtures.makeOfficeTemplate()
        )
        let times = PlanningTimeCalculator.deriveTimes(
            eventStartsAt: DomainFixtures.eventStartsAt, breakdown: breakdown
        )
        XCTAssertEqual(times.hardDeadlineAt, DomainFixtures.hardDeadlineAt) // 08:50
        XCTAssertEqual(times.latestActionAt, DomainFixtures.latestActionAt) // 08:10
        XCTAssertEqual(times.wakeAt, DomainFixtures.wakeAt)                 // 07:10
        XCTAssertLessThanOrEqual(times.wakeAt, times.latestActionAt)
        XCTAssertLessThanOrEqual(times.latestActionAt, times.hardDeadlineAt)
    }

    func test_online_formulaMatchesPRDExample() throws {
        let breakdown = try PlanningTimeCalculator.breakdown(
            format: .online, template: DomainFixtures.makeOnlineTemplate()
        )
        let times = PlanningTimeCalculator.deriveTimes(
            eventStartsAt: DomainFixtures.eventStartsAt, breakdown: breakdown
        )
        XCTAssertEqual(times.hardDeadlineAt, DomainFixtures.eventStartsAt)  // 线上=开始即硬截止
        // 09:00 - 登录 10 = 08:50
        XCTAssertEqual(times.latestActionAt, DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 8, minute: 50))
        // 08:50 - 准备 30 - 缓冲 10 = 08:10
        XCTAssertEqual(times.wakeAt, DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 8, minute: 10))
    }

    func test_travelOverride_takesPrecedenceOverTemplate() throws {
        let breakdown = try PlanningTimeCalculator.breakdown(
            format: .inPerson,
            template: DomainFixtures.makeOfficeTemplate(),
            travelOverride: Minutes(70)
        )
        XCTAssertEqual(breakdown.travel, Minutes(70))
        let times = PlanningTimeCalculator.deriveTimes(
            eventStartsAt: DomainFixtures.eventStartsAt, breakdown: breakdown
        )
        // 08:50 - 70 = 07:40；07:40 - 50 - 10 = 06:40
        XCTAssertEqual(times.latestActionAt, DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 7, minute: 40))
        XCTAssertEqual(times.wakeAt, DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 6, minute: 40))
    }

    // MARK: 非法输入

    func test_templateFormatMismatch_throwsConflict() {
        XCTAssertThrowsError(try PlanningTimeCalculator.breakdown(
            format: .online, template: DomainFixtures.makeOfficeTemplate()
        )) { XCTAssertEqual($0 as? AppError, .conflict(reason: "templateFormatMismatch")) }
    }

    func test_illegalMinutes_areRejectedByDomainType() {
        // 非法时长（负值 / 超过 24h）在 Minutes 可失败构造层即被拒绝，无法进入计算。
        XCTAssertNil(Minutes(-5))
        XCTAssertNil(Minutes(24 * 60 + 1))
        XCTAssertNotNil(Minutes(0))
        XCTAssertNotNil(Minutes(24 * 60))
    }

    // MARK: 跨午夜 / DST / 时区

    func test_crossMidnightEvent_wakeAtFallsOnPreviousEvening() throws {
        let startsAt = DomainFixtures.date(year: 2026, month: 8, day: 19, hour: 0, minute: 30)
        let breakdown = try PlanningTimeCalculator.breakdown(
            format: .inPerson, template: DomainFixtures.makeOfficeTemplate()
        )
        let times = PlanningTimeCalculator.deriveTimes(eventStartsAt: startsAt, breakdown: breakdown)
        // 00:30 - 10 - 40 - 50 - 10（共 110 分钟）= 前一日 22:40
        XCTAssertEqual(times.wakeAt, DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 22, minute: 40))
    }

    func test_dstFallBack_arithmeticStaysCorrectInAbsoluteTime() throws {
        // America/New_York 2026-11-01 02:00 夏令时结束（回拨）。事件在 11-02 09:00 EST。
        let tz = "America/New_York"
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: tz)!
        var components = DateComponents()
        components.year = 2026; components.month = 11; components.day = 2
        components.hour = 9; components.minute = 0
        let startsAt = calendar.date(from: components)!

        let breakdown = try PlanningTimeCalculator.breakdown(
            format: .inPerson, template: DomainFixtures.makeOfficeTemplate()
        )
        let times = PlanningTimeCalculator.deriveTimes(eventStartsAt: startsAt, breakdown: breakdown)
        // 总提前 110 分钟 → 07:10 EST（回拨已发生，墙钟仍正确）。
        var expected = DateComponents()
        expected.year = 2026; expected.month = 11; expected.day = 2
        expected.hour = 7; expected.minute = 10
        XCTAssertEqual(times.wakeAt, calendar.date(from: expected))
        XCTAssertEqual(times.latestActionAt.timeIntervalSince(times.wakeAt), 60 * 60)
    }

    func test_flightDepartureSemantics_usesDepartureTimeZone() throws {
        // 航班 10:00 Asia/Shanghai 起飞；计算时刻使用出发地时区解释（reasonSummary 同理）。
        let startsAt = DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 10, minute: 0)
        let commitment = Commitment(
            id: EventID(rawValue: "fixture-flight")!,
            sourceKind: .systemCalendar,
            title: "航班 MU5101",
            startsAt: startsAt,
            timeZoneIdentifier: "Asia/Shanghai"
        )
        XCTAssertEqual(CommitmentSelection.inferredFormat(for: commitment), .inPerson)
        let summary = PlanningEngine.reasonSummary(
            for: commitment,
            computedAt: DomainFixtures.date(year: 2026, month: 8, day: 17, hour: 21, minute: 0)
        )
        XCTAssertEqual(summary, "明天 10:00 航班 MU5101")
    }
}
