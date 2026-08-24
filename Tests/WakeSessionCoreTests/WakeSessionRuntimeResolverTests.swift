import CoreDomain
import Foundation
import TestSupport
import WakeSessionCore
import XCTest

final class WakeSessionRuntimeResolverTests: XCTestCase {
    private let mainAlarmID = MainAlarmID(rawValue: "resolver-main")!
    private let planID = AlarmPlanID(rawValue: "resolver-plan")!
    private let triggeredAt = DomainFixtures.date(
        year: 2026,
        month: 8,
        day: 24,
        hour: 7,
        minute: 0
    )

    private func session(_ rawID: String) -> WakeSession {
        WakeSession(
            id: WakeSessionID(rawValue: rawID)!,
            alarmPlanID: planID,
            mainAlarmID: mainAlarmID,
            triggeredAt: triggeredAt
        )
    }

    func testResolverReturnsMissingUniqueAndAmbiguousWithoutGuessing() async throws {
        let store = WakeSessionCore.InMemoryWakeSessionStore()
        let resolver = WakeSessionRuntimeResolver(store: store)
        let missing = try await resolver.resolveWakeSession(mainAlarmID: mainAlarmID)
        XCTAssertEqual(missing, .missing)

        let first = session("resolver-session-1")
        try await store.store(first)
        let unique = try await resolver.resolveWakeSession(mainAlarmID: mainAlarmID)
        XCTAssertEqual(unique, .unique(first))

        try await store.store(session("resolver-session-2"))
        let ambiguous = try await resolver.resolveWakeSession(mainAlarmID: mainAlarmID)
        XCTAssertEqual(ambiguous, .ambiguous)
    }

    func testJSONQuerySurvivesRestartWithoutChangingWakeSnapshotShape() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WakeSessionRuntimeResolverTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("wake-session-runtime.json")
        let first = JSONFileWakeSessionStore(fileURL: fileURL)
        let expected = session("resolver-json-session")
        try await first.store(expected)

        let restarted = JSONFileWakeSessionStore(fileURL: fileURL)
        let resolution = try await WakeSessionRuntimeResolver(store: restarted)
            .resolveWakeSession(mainAlarmID: mainAlarmID)
        XCTAssertEqual(resolution, .unique(expected))

        let json = try XCTUnwrap(String(data: Data(contentsOf: fileURL), encoding: .utf8))
        XCTAssertTrue(json.contains("\"sessions\""))
        XCTAssertFalse(json.contains("stopInbox"))
        XCTAssertFalse(json.contains("schemaVersion"))
    }
}
