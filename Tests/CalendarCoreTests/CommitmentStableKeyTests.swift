// Tests/CalendarCoreTests/CommitmentStableKeyTests.swift | Owner: 开发者 A（A1）
// 稳定键：确定性、键空间隔离（A1 Prompt "稳定 ID"）。

import XCTest
import Foundation
import CoreDomain
import CalendarCore
import TestSupport

final class CommitmentStableKeyTests: XCTestCase {

    private let occurrenceStart = DomainFixtures.eventStartsAt

    func test_systemEventID_isDeterministicAcrossCalls() {
        let first = CommitmentStableKey.systemEventID(
            providerID: "eventkit", calendarID: "cal-1",
            eventID: "evt-1", occurrenceStart: occurrenceStart
        )
        let second = CommitmentStableKey.systemEventID(
            providerID: "eventkit", calendarID: "cal-1",
            eventID: "evt-1", occurrenceStart: occurrenceStart
        )
        XCTAssertEqual(first, second)
        XCTAssertTrue(first.rawValue.hasPrefix("cal:"))
        XCTAssertEqual(first.rawValue.count, "cal:".count + 16)
    }

    func test_systemEventID_differsWhenAnyComponentDiffers() {
        let base = CommitmentStableKey.systemEventID(
            providerID: "eventkit", calendarID: "cal-1",
            eventID: "evt-1", occurrenceStart: occurrenceStart
        )
        let otherProvider = CommitmentStableKey.systemEventID(
            providerID: "other", calendarID: "cal-1",
            eventID: "evt-1", occurrenceStart: occurrenceStart
        )
        let otherCalendar = CommitmentStableKey.systemEventID(
            providerID: "eventkit", calendarID: "cal-2",
            eventID: "evt-1", occurrenceStart: occurrenceStart
        )
        let otherEvent = CommitmentStableKey.systemEventID(
            providerID: "eventkit", calendarID: "cal-1",
            eventID: "evt-2", occurrenceStart: occurrenceStart
        )
        let otherOccurrence = CommitmentStableKey.systemEventID(
            providerID: "eventkit", calendarID: "cal-1",
            eventID: "evt-1", occurrenceStart: occurrenceStart.addingTimeInterval(7 * 24 * 3600)
        )
        XCTAssertNotEqual(base, otherProvider)
        XCTAssertNotEqual(base, otherCalendar)
        XCTAssertNotEqual(base, otherEvent)
        XCTAssertNotEqual(base, otherOccurrence)
    }

    func test_manualEventID_usesManualPrefixAndRejectsEmptyKey() {
        let id = CommitmentStableKey.manualEventID(localKey: "fixture-uuid")
        XCTAssertEqual(id?.rawValue, "manual:fixture-uuid")
        XCTAssertNil(CommitmentStableKey.manualEventID(localKey: ""))
    }

    func test_systemAndManualKeySpaces_doNotCollide() {
        let system = CommitmentStableKey.systemEventID(
            providerID: "eventkit", calendarID: "cal-1",
            eventID: "evt-1", occurrenceStart: occurrenceStart
        )
        let manual = CommitmentStableKey.manualEventID(localKey: "any-key")
        XCTAssertNotNil(manual)
        XCTAssertNotEqual(system, manual)
        XCTAssertTrue(manual!.rawValue.hasPrefix("manual:"))
    }
}
