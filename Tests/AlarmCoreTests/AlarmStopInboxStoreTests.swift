@testable import AlarmCore
import CoreDomain
import Foundation
import TestSupport
import XCTest

private actor FailingAlarmStopInboxStore: AlarmStopInboxStoring {
    func enqueue(_ event: AlarmStopEvent) async throws -> AlarmStopInboxRecord {
        throw AppError.alarmPersistenceFailed
    }
    func loadRecords() async throws -> [AlarmStopInboxRecord] {
        throw AppError.alarmPersistenceFailed
    }
    func claim(
        eventID: AlarmStopEventID,
        at: Date,
        processingLease: TimeInterval
    ) async throws -> AlarmStopInboxRecord? {
        throw AppError.alarmPersistenceFailed
    }
    func markPendingForRetry(
        eventID: AlarmStopEventID,
        at: Date,
        errorCode: AlarmStopInboxErrorCode
    ) async throws {
        throw AppError.alarmPersistenceFailed
    }
    func markProcessed(eventID: AlarmStopEventID, at: Date) async throws {
        throw AppError.alarmPersistenceFailed
    }
    func markNeedsAttention(
        eventID: AlarmStopEventID,
        at: Date,
        errorCode: AlarmStopInboxErrorCode
    ) async throws {
        throw AppError.alarmPersistenceFailed
    }
    func deleteAllRecords() async throws -> Int {
        throw AppError.alarmPersistenceFailed
    }
}

final class AlarmStopInboxStoreTests: XCTestCase {
    private let eventID = AlarmStopEventID(
        uuid: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!
    )
    private let mainAlarmID = MainAlarmID(rawValue: "main-stop-inbox")!
    private let occurredAt = DomainFixtures.date(
        year: 2026,
        month: 8,
        day: 24,
        hour: 7,
        minute: 0
    )

    private func temporaryFile(_ name: String = UUID().uuidString) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AlarmStopInboxStoreTests-\(name)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("alarm-stop-inbox-v1.json")
    }

    private func event(
        eventID: AlarmStopEventID? = nil,
        mainAlarmID: MainAlarmID? = nil,
        occurredAt: Date? = nil
    ) -> AlarmStopEvent {
        AlarmStopEvent(
            eventID: eventID ?? self.eventID,
            mainAlarmID: mainAlarmID ?? self.mainAlarmID,
            occurredAt: occurredAt ?? self.occurredAt
        )
    }

    func testV0MissingFileStartsEmptyAndV1SurvivesRestart() async throws {
        let fileURL = try temporaryFile()
        let first = JSONFileAlarmStopInboxStore(fileURL: fileURL)
        let empty = try await first.loadRecords()
        XCTAssertEqual(empty, [])

        let stored = try await first.enqueue(event())
        XCTAssertEqual(stored.commandID, AlarmStopEvent.commandID(for: eventID))
        XCTAssertEqual(stored.state, .pending)

        let restarted = JSONFileAlarmStopInboxStore(fileURL: fileURL)
        let restored = try await restarted.loadRecords()
        XCTAssertEqual(restored, [stored])
    }

    func testDuplicateDeliveryIsIdempotentAndPayloadConflictNeedsAttention() async throws {
        let store = InMemoryAlarmStopInboxStore()
        let original = try await store.enqueue(event())
        let duplicate = try await store.enqueue(event())
        XCTAssertEqual(duplicate, original)

        let conflicting = try await store.enqueue(event(
            mainAlarmID: MainAlarmID(rawValue: "different-main")!
        ))
        XCTAssertEqual(conflicting.eventID, original.eventID)
        XCTAssertEqual(conflicting.commandID, original.commandID)
        XCTAssertEqual(conflicting.mainAlarmID, original.mainAlarmID)
        XCTAssertEqual(conflicting.state, .needsAttention)
        XCTAssertEqual(conflicting.stableErrorCode, .eventPayloadConflict)
    }

    func testProcessingLeaseRecoversAfterRestartWithStableCommandID() async throws {
        let fileURL = try temporaryFile()
        let first = JSONFileAlarmStopInboxStore(fileURL: fileURL)
        let queued = try await first.enqueue(event())
        let firstClaimValue = try await first.claim(
            eventID: eventID,
            at: occurredAt,
            processingLease: 300
        )
        let firstClaim = try XCTUnwrap(firstClaimValue)
        XCTAssertEqual(firstClaim.attemptCount, 1)
        XCTAssertEqual(firstClaim.commandID, queued.commandID)

        let restarted = JSONFileAlarmStopInboxStore(fileURL: fileURL)
        let early = try await restarted.claim(
            eventID: eventID,
            at: occurredAt.addingTimeInterval(299),
            processingLease: 300
        )
        XCTAssertNil(early)

        let recoveredValue = try await restarted.claim(
            eventID: eventID,
            at: occurredAt.addingTimeInterval(300),
            processingLease: 300
        )
        let recovered = try XCTUnwrap(recoveredValue)
        XCTAssertEqual(recovered.state, .processing)
        XCTAssertEqual(recovered.attemptCount, 2)
        XCTAssertEqual(recovered.commandID, queued.commandID)
    }

    func testUnknownSchemaFailsClosedWithoutRewritingFile() async throws {
        let fileURL = try temporaryFile()
        let unsupported = Data(#"{"schemaVersion":2,"records":{}}"#.utf8)
        try unsupported.write(to: fileURL)
        let store = JSONFileAlarmStopInboxStore(fileURL: fileURL)

        do {
            _ = try await store.loadRecords()
            XCTFail("Unknown schema must fail closed")
        } catch {
            XCTAssertEqual(error as? AppError, .alarmPersistenceFailed)
        }
        XCTAssertEqual(try Data(contentsOf: fileURL), unsupported)
    }

    func testJSONContainsOnlyMinimalStableFieldsAndNoSensitiveContent() async throws {
        let fileURL = try temporaryFile()
        let store = JSONFileAlarmStopInboxStore(fileURL: fileURL)
        _ = try await store.enqueue(event())

        let data = try Data(contentsOf: fileURL)
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        let root = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        XCTAssertEqual(Set(root.keys), ["schemaVersion", "records"])
        let records = try XCTUnwrap(root["records"] as? [String: Any])
        let persisted = try XCTUnwrap(records[eventID.rawValue] as? [String: Any])
        XCTAssertEqual(Set(persisted.keys), [
            "eventID", "commandID", "mainAlarmID", "occurredAt", "state", "attemptCount",
        ])
        for forbiddenValue in [
            "Secret calendar title", "Home address", "latitude", "longitude",
            "NSLocalizedDescription", "system error", "UDID",
        ] {
            XCTAssertFalse(json.localizedCaseInsensitiveContains(forbiddenValue))
        }
    }

    func testUnknownRecordStateFailsClosedToNeedsAttention() async throws {
        let fileURL = try temporaryFile()
        let store = JSONFileAlarmStopInboxStore(fileURL: fileURL)
        _ = try await store.enqueue(event())

        let data = try Data(contentsOf: fileURL)
        var root = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        var records = try XCTUnwrap(root["records"] as? [String: Any])
        var persisted = try XCTUnwrap(records[eventID.rawValue] as? [String: Any])
        persisted["state"] = "futureState"
        records[eventID.rawValue] = persisted
        root["records"] = records
        try JSONSerialization.data(withJSONObject: root).write(to: fileURL)

        let restarted = JSONFileAlarmStopInboxStore(fileURL: fileURL)
        let restoredRecords = try await restarted.loadRecords()
        let restored = try XCTUnwrap(restoredRecords.first)
        XCTAssertEqual(restored.state, .needsAttention)
        XCTAssertEqual(restored.stableErrorCode, .recordIdentityMismatch)
    }

    func testMaximumAttemptCountFailsClosedWithoutIntegerOverflow() async throws {
        let fileURL = try temporaryFile()
        let store = JSONFileAlarmStopInboxStore(fileURL: fileURL)
        _ = try await store.enqueue(event())

        let data = try Data(contentsOf: fileURL)
        var root = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        var records = try XCTUnwrap(root["records"] as? [String: Any])
        var persisted = try XCTUnwrap(records[eventID.rawValue] as? [String: Any])
        persisted["attemptCount"] = NSNumber(value: Int.max)
        persisted["state"] = AlarmStopInboxState.pending.rawValue
        records[eventID.rawValue] = persisted
        root["records"] = records
        try JSONSerialization.data(withJSONObject: root).write(to: fileURL)

        let restarted = JSONFileAlarmStopInboxStore(fileURL: fileURL)
        let restoredRecords = try await restarted.loadRecords()
        let restored = try XCTUnwrap(restoredRecords.first)
        XCTAssertEqual(restored.attemptCount, Int.max)
        XCTAssertEqual(restored.state, .needsAttention)
        XCTAssertEqual(restored.stableErrorCode, .recordIdentityMismatch)

        let claimed = try await restarted.claim(
            eventID: eventID,
            at: occurredAt.addingTimeInterval(300),
            processingLease: 0
        )
        XCTAssertNil(claimed)
    }

    func testDeletionParticipantReportsSuccessFailureAndRestartState() async throws {
        let fileURL = try temporaryFile()
        let store = JSONFileAlarmStopInboxStore(fileURL: fileURL)
        _ = try await store.enqueue(event())
        let secondID = AlarmStopEventID(
            uuid: UUID(uuidString: "10000000-0000-0000-0000-000000000002")!
        )
        _ = try await store.enqueue(event(eventID: secondID))

        let succeeded = await AlarmStopInboxDeletionParticipant(store: store).deleteAllOwnedData()
        XCTAssertEqual(succeeded.participantID, AlarmStopInboxDeletionParticipant.id)
        XCTAssertEqual(succeeded.status, .succeeded)
        XCTAssertEqual(succeeded.deletedRecordCount, 2)
        let restarted = JSONFileAlarmStopInboxStore(fileURL: fileURL)
        let remaining = try await restarted.loadRecords()
        XCTAssertEqual(remaining, [])

        let failed = await AlarmStopInboxDeletionParticipant(
            store: FailingAlarmStopInboxStore()
        ).deleteAllOwnedData()
        XCTAssertEqual(failed.status, .failed)
        XCTAssertEqual(failed.deletedRecordCount, 0)
    }

    func testReceiptResolverRequiresExactlyOneMatchingReceipt() async throws {
        let store = InMemoryAlarmRuntimeStore()
        let resolver = AlarmRuntimeReceiptResolver(store: store)
        let missing = try await resolver.resolveReceipt(mainAlarmID: mainAlarmID)
        XCTAssertEqual(missing, .missing)

        let firstPlan = DomainFixtures.makeAlarmPlan(id: AlarmPlanID(rawValue: "stop-plan-1")!)
        let firstReceipt = AlarmScheduleReceipt(
            alarmPlanID: firstPlan.id,
            mainAlarmID: mainAlarmID,
            commandID: CommandID(rawValue: "stop-command-1")!,
            scheduledAt: occurredAt,
            state: .scheduled,
            didFallBackToSystemDefaultSound: false,
            wakeCheck: .notApplicable,
            protectionLocalActive: false,
            protectionRemoteCompanion: .notImplementedInMVP
        )
        try await store.store(firstPlan, receipt: firstReceipt)
        let unique = try await resolver.resolveReceipt(mainAlarmID: mainAlarmID)
        XCTAssertEqual(unique, .unique(firstReceipt))

        let secondPlan = DomainFixtures.makeAlarmPlan(id: AlarmPlanID(rawValue: "stop-plan-2")!)
        let secondReceipt = AlarmScheduleReceipt(
            alarmPlanID: secondPlan.id,
            mainAlarmID: mainAlarmID,
            commandID: CommandID(rawValue: "stop-command-2")!,
            scheduledAt: occurredAt,
            state: .scheduled,
            didFallBackToSystemDefaultSound: false,
            wakeCheck: .notApplicable,
            protectionLocalActive: false,
            protectionRemoteCompanion: .notImplementedInMVP
        )
        try await store.store(secondPlan, receipt: secondReceipt)
        let ambiguous = try await resolver.resolveReceipt(mainAlarmID: mainAlarmID)
        XCTAssertEqual(ambiguous, .ambiguous)
    }
}
