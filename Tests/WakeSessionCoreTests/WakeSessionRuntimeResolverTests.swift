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

    private func encodedSnapshot(containing session: WakeSession) throws -> Data {
        try JSONEncoder().encode(["sessions": [session.id.rawValue: session]])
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

    func testJSONQueryRetriesSameStoreAfterDecodeFailureAndFileRepair() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WakeSessionDecodeRetry-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("wake-session-runtime.json")
        try Data("not-json".utf8).write(to: fileURL)
        let store = JSONFileWakeSessionStore(fileURL: fileURL)
        let resolver = WakeSessionRuntimeResolver(store: store)

        do {
            _ = try await resolver.resolveWakeSession(mainAlarmID: mainAlarmID)
            XCTFail("A decoding failure must not be downgraded to a missing session")
        } catch {
            XCTAssertFalse(error is AppError)
        }

        let expected = session("resolver-repaired-decode-session")
        try encodedSnapshot(containing: expected).write(to: fileURL, options: .atomic)
        let repaired = try await resolver.resolveWakeSession(mainAlarmID: mainAlarmID)
        XCTAssertEqual(repaired, .unique(expected))
    }

    func testJSONQueryRetriesSameStoreAfterReadFailureAndFileRepair() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WakeSessionReadRetry-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("wake-session-runtime.json")
        try FileManager.default.createDirectory(at: fileURL, withIntermediateDirectories: true)
        let store = JSONFileWakeSessionStore(fileURL: fileURL)
        let resolver = WakeSessionRuntimeResolver(store: store)

        do {
            _ = try await resolver.resolveWakeSession(mainAlarmID: mainAlarmID)
            XCTFail("A read failure must not be downgraded to a missing session")
        } catch {
            XCTAssertFalse(error is AppError)
        }

        try FileManager.default.removeItem(at: fileURL)
        let expected = session("resolver-repaired-read-session")
        try encodedSnapshot(containing: expected).write(to: fileURL, options: .atomic)
        let repaired = try await resolver.resolveWakeSession(mainAlarmID: mainAlarmID)
        XCTAssertEqual(repaired, .unique(expected))
    }
}
