// Tests/PlanningCoreTests/CommitmentSelectionTests.swift | Owner: 开发者 A（A2）
// 唯一承诺选择：面试>健身（最早事件不自动成为驱动承诺）、手动重要日优先、
// 候选接近返回 ambiguity、无合格候选、确定性（输入顺序无关）。

import XCTest
import Foundation
import CoreDomain
import PlanningCore
import TestSupport

final class CommitmentSelectionTests: XCTestCase {

    private func makeCandidate(
        id: String,
        title: String,
        startsAt: Date,
        location: String? = nil,
        hasMeetingLink: Bool = false,
        acceptance: CommitmentAcceptance = .accepted,
        isAllDay: Bool = false,
        isCancelled: Bool = false,
        userMarkedImportant: Bool = false,
        sourceKind: CommitmentSourceKind = .systemCalendar
    ) -> Commitment {
        Commitment(
            id: EventID(rawValue: id)!,
            sourceKind: sourceKind,
            title: title,
            startsAt: startsAt,
            timeZoneIdentifier: DomainFixtures.timeZoneIdentifier,
            location: location,
            hasMeetingLink: hasMeetingLink,
            acceptance: acceptance,
            isAllDay: isAllDay,
            isCancelled: isCancelled,
            userMarkedImportant: userMarkedImportant
        )
    }

    func test_interviewBeatsEarlierWorkout_earliestIsNotAutomaticDriver() throws {
        let workout = makeCandidate(
            id: "evt-workout", title: "健身",
            startsAt: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 7, minute: 0),
            location: "健身房"
        )
        let interview = makeCandidate(
            id: "evt-interview", title: "面试",
            startsAt: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 14, minute: 0)
        )
        let result = try CommitmentSelection.select(from: [workout, interview])
        XCTAssertEqual(result.selected.id.rawValue, "evt-interview")
        XCTAssertTrue(result.explanations[0].matchedReasons.contains(.importantDayKeyword))
    }

    func test_manualImportantDayOutranksKeywordEvent() throws {
        let interview = makeCandidate(
            id: "evt-interview", title: "面试",
            startsAt: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 14, minute: 0)
        )
        let manual = makeCandidate(
            id: "manual:vip-day", title: "客户现场",
            startsAt: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 10, minute: 0),
            userMarkedImportant: true,
            sourceKind: .manualImportantDay
        )
        let result = try CommitmentSelection.select(from: [interview, manual])
        XCTAssertEqual(result.selected.id.rawValue, "manual:vip-day")
        XCTAssertTrue(result.explanations[0].matchedReasons.contains(.userMarkedImportant))
    }

    func test_closeCandidates_produceAmbiguityNotSilentGuess() {
        // 两个同质 accepted 事件：得分相同（差 0 <= 10），必须返回 ambiguity。
        let a = makeCandidate(
            id: "evt-a", title: "例会 A",
            startsAt: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 9, minute: 0)
        )
        let b = makeCandidate(
            id: "evt-b", title: "例会 B",
            startsAt: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 15, minute: 0)
        )
        XCTAssertThrowsError(try CommitmentSelection.select(from: [a, b])) { error in
            guard let ambiguity = error as? AmbiguityError else {
                return XCTFail("应抛出 AmbiguityError")
            }
            XCTAssertEqual(ambiguity.reason, .closeCandidates)
            XCTAssertEqual(ambiguity.candidates.count, 2)
        }
    }

    func test_noQualifiedCandidates_emptyAndLowConfidenceOnly() {
        XCTAssertThrowsError(try CommitmentSelection.select(from: [])) {
            XCTAssertEqual(($0 as? AmbiguityError)?.reason, .noQualifiedCandidates)
        }
        let cancelled = makeCandidate(
            id: "evt-x", title: "已取消",
            startsAt: DomainFixtures.eventStartsAt, isCancelled: true
        )
        let allDay = makeCandidate(
            id: "evt-y", title: "全天",
            startsAt: DomainFixtures.eventStartsAt, isAllDay: true
        )
        XCTAssertThrowsError(try CommitmentSelection.select(from: [cancelled, allDay])) {
            XCTAssertEqual(($0 as? AmbiguityError)?.reason, .noQualifiedCandidates)
        }
    }

    func test_selection_isDeterministicAcrossInputOrder() throws {
        let workout = makeCandidate(
            id: "evt-workout", title: "健身",
            startsAt: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 7, minute: 0)
        )
        let interview = makeCandidate(
            id: "evt-interview", title: "面试",
            startsAt: DomainFixtures.date(year: 2026, month: 8, day: 18, hour: 14, minute: 0)
        )
        let forward = try CommitmentSelection.select(from: [workout, interview])
        let reversed = try CommitmentSelection.select(from: [interview, workout])
        XCTAssertEqual(forward.selected.id, reversed.selected.id)
        XCTAssertEqual(forward.explanations, reversed.explanations)
    }

    func test_inferredFormat_meetingLinkMeansOnline() {
        let online = makeCandidate(
            id: "evt-online", title: "站会",
            startsAt: DomainFixtures.eventStartsAt, hasMeetingLink: true
        )
        let inPerson = makeCandidate(
            id: "evt-office", title: "周会",
            startsAt: DomainFixtures.eventStartsAt, location: "办公室"
        )
        XCTAssertEqual(CommitmentSelection.inferredFormat(for: online), .online)
        XCTAssertEqual(CommitmentSelection.inferredFormat(for: inPerson), .inPerson)
    }
}
