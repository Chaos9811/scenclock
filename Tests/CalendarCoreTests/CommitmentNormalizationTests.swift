// Tests/CalendarCoreTests/CommitmentNormalizationTests.swift | Owner: 开发者 A（A1）
// 标准化引擎与手动重要日：取消 / 未接受 / Free / 生日 / 节假日 / 全天 /
// 重复事件 occurrence / 跨午夜 / 去重排序 / 无权限等价路径（A1 Prompt Tests 清单）。
// 全部使用 DomainFixtures 合成时间与合成数据，不访问真实日历。

import XCTest
import Foundation
import CoreDomain
import CalendarCore
import TestSupport

final class CommitmentNormalizationTests: XCTestCase {

    // MARK: 工厂

    private func makeEvent(
        eventID: String = "evt-1",
        calendarID: String = "cal-1",
        occurrenceStart: Date = DomainFixtures.eventStartsAt,
        endsAt: Date? = nil,
        acceptance: CommitmentAcceptance = .accepted,
        isFree: Bool = false,
        isAllDay: Bool = false,
        isCancelled: Bool = false,
        kind: CalendarEventKind = .regular
    ) -> NormalizedCalendarEvent {
        NormalizedCalendarEvent(
            providerID: "eventkit",
            calendarID: calendarID,
            eventID: eventID,
            occurrenceStart: occurrenceStart,
            title: "合成事件",
            endsAt: endsAt,
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier,
            location: nil,
            hasMeetingLink: false,
            acceptance: acceptance,
            isFree: isFree,
            isAllDay: isAllDay,
            isCancelled: isCancelled,
            kind: kind
        )
    }

    // MARK: 常规与低置信度输入

    func test_normalize_acceptedRegularEvent_isQualified() {
        let commitment = CommitmentNormalization.normalize(makeEvent())
        XCTAssertEqual(commitment.sourceKind, .systemCalendar)
        XCTAssertEqual(commitment.acceptance, .accepted)
        XCTAssertTrue(commitment.isQualifiedForPlanning)
        XCTAssertTrue(commitment.id.rawValue.hasPrefix("cal:"))
        XCTAssertEqual(commitment.calendarSourceID?.rawValue, "cal-1")
    }

    func test_normalize_declinedTentativeUnknown_areNotQualified() {
        for acceptance in [CommitmentAcceptance.declined, .tentative, .unknown] {
            let commitment = CommitmentNormalization.normalize(makeEvent(acceptance: acceptance))
            XCTAssertEqual(commitment.acceptance, acceptance)
            XCTAssertFalse(commitment.isQualifiedForPlanning, "\(acceptance) 不应合格")
        }
    }

    func test_normalize_freeEvent_isMappedToDeclined() {
        let commitment = CommitmentNormalization.normalize(makeEvent(acceptance: .accepted, isFree: true))
        XCTAssertEqual(commitment.acceptance, .declined)
        XCTAssertFalse(commitment.isQualifiedForPlanning)
    }

    func test_normalize_birthdayAndHoliday_areDeclinedLowConfidence() {
        for kind in [CalendarEventKind.birthday, .holiday] {
            let commitment = CommitmentNormalization.normalize(makeEvent(acceptance: .accepted, kind: kind))
            XCTAssertEqual(commitment.acceptance, .declined, "\(kind) 不应驱动起床")
            XCTAssertFalse(commitment.isQualifiedForPlanning)
        }
    }

    func test_normalize_cancelledEvent_keepsFlagAndIsNotQualified() {
        let commitment = CommitmentNormalization.normalize(makeEvent(isCancelled: true))
        XCTAssertTrue(commitment.isCancelled)
        XCTAssertFalse(commitment.isQualifiedForPlanning)
    }

    func test_normalize_allDayEvent_isNotQualified() {
        let commitment = CommitmentNormalization.normalize(makeEvent(isAllDay: true))
        XCTAssertTrue(commitment.isAllDay)
        XCTAssertFalse(commitment.isQualifiedForPlanning)
    }

    // MARK: 重复事件与跨午夜

    func test_normalize_recurringOccurrences_produceDistinctStableIDs() {
        let first = makeEvent(occurrenceStart: DomainFixtures.eventStartsAt)
        let second = makeEvent(
            occurrenceStart: DomainFixtures.eventStartsAt.addingTimeInterval(7 * 24 * 3600)
        )
        let commitments = CommitmentNormalization.normalizeAll([first, second])
        XCTAssertEqual(commitments.count, 2)
        XCTAssertNotEqual(commitments[0].id, commitments[1].id)
    }

    func test_normalize_crossMidnightEvent_preservesExactInstants() {
        let startsAt = DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 23, minute: 30)
        let endsAt = DomainFixtures.date(year: 2026, month: 8, day: 19, hour: 1, minute: 0)
        let commitment = CommitmentNormalization.normalize(makeEvent(occurrenceStart: startsAt, endsAt: endsAt))
        XCTAssertEqual(commitment.startsAt, startsAt)
        XCTAssertEqual(commitment.endsAt, endsAt)
        XCTAssertTrue(commitment.isQualifiedForPlanning)
    }

    // MARK: 批量：去重与排序

    func test_normalizeAll_deduplicatesAndSortsByStart() {
        let late = makeEvent(eventID: "evt-late", occurrenceStart:
            DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 15, minute: 0))
        let early = makeEvent(eventID: "evt-early", occurrenceStart:
            DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 8, minute: 0))
        let duplicateOfLate = late
        let commitments = CommitmentNormalization.normalizeAll([late, early, duplicateOfLate])
        XCTAssertEqual(commitments.count, 2)
        XCTAssertEqual(commitments[0].startsAt, early.occurrenceStart)
        XCTAssertEqual(commitments[1].startsAt, late.occurrenceStart)
        XCTAssertNotEqual(commitments[0].id, commitments[1].id)
    }

    // MARK: 手动重要日（无日历权限的等价路径）

    func test_manualImportantDay_producesEquivalentQualifiedCandidate() throws {
        let input = try ManualImportantDayInput(
            localKey: "fixture-uuid-1",
            title: "面试",
            startsAt: DomainFixtures.eventStartsAt,
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier
        )
        let commitment = Commitment(manual: input)
        XCTAssertEqual(commitment.sourceKind, .manualImportantDay)
        XCTAssertNil(commitment.calendarSourceID)
        XCTAssertEqual(commitment.acceptance, .accepted)
        XCTAssertTrue(commitment.userMarkedImportant)
        XCTAssertTrue(commitment.isQualifiedForPlanning)
        XCTAssertEqual(commitment.id.rawValue, "manual:fixture-uuid-1")
    }

    func test_manualImportantDay_rejectsInvalidInput() {
        XCTAssertThrowsError(try ManualImportantDayInput(
            localKey: "", title: "面试",
            startsAt: DomainFixtures.eventStartsAt,
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier
        )) { XCTAssertEqual($0 as? AppError, .invalidInput(fieldName: "localKey")) }

        XCTAssertThrowsError(try ManualImportantDayInput(
            localKey: "k", title: "",
            startsAt: DomainFixtures.eventStartsAt,
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier
        )) { XCTAssertEqual($0 as? AppError, .invalidInput(fieldName: "title")) }

        XCTAssertThrowsError(try ManualImportantDayInput(
            localKey: "k", title: "面试",
            startsAt: DomainFixtures.eventStartsAt,
            timeZoneIdentifier: "Not/AZone"
        )) { XCTAssertEqual($0 as? AppError, .invalidInput(fieldName: "timeZoneIdentifier")) }

        XCTAssertThrowsError(try ManualImportantDayInput(
            localKey: "k", title: "面试",
            startsAt: DomainFixtures.eventStartsAt,
            endsAt: DomainFixtures.eventStartsAt,
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier
        )) { XCTAssertEqual($0 as? AppError, .invalidInput(fieldName: "endsAt")) }
    }

    func test_merge_systemAndManual_sortedAndManualWinsOnCollision() throws {
        let systemLate = CommitmentNormalization.normalize(makeEvent(
            eventID: "evt-late",
            occurrenceStart: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 15, minute: 0)
        ))
        let manual = Commitment(manual: try ManualImportantDayInput(
            localKey: "m-1",
            title: "航班",
            startsAt: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 6, minute: 0),
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier
        ))
        // 理论不可能但必须可预测：同键冲突时手动候选优先。
        let systemColliding = Commitment(
            id: manual.id,
            sourceKind: .systemCalendar,
            title: "冲突者",
            startsAt: manual.startsAt,
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier
        )
        let merged = CommitmentNormalization.merge(system: [systemLate, systemColliding], manual: [manual])
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged[0].sourceKind, .manualImportantDay)
        XCTAssertLessThan(merged[0].startsAt, merged[1].startsAt)
    }
}
