import AnalyticsCore
import CoreDomain
import Foundation
import XCTest

private actor StubDeletionParticipant: AppDataDeletionParticipant {
    nonisolated let participantID: String
    private let status: ParticipantDeletionStatus
    private(set) var callCount = 0

    init(id: String, status: ParticipantDeletionStatus) {
        participantID = id
        self.status = status
    }

    func deleteAllOwnedData() async -> ParticipantDeletionResult {
        callCount += 1
        return ParticipantDeletionResult(
            participantID: participantID,
            status: status,
            deletedRecordCount: status == .succeeded ? 1 : 0
        )
    }
}

final class AnalyticsCoreTests: XCTestCase {
    func testFrozenSchemaHasUniqueStableRawValues() {
        XCTAssertEqual(Set(AnalyticsEvent.allCases.map(\.rawValue)).count, AnalyticsEvent.allCases.count)
        XCTAssertEqual(Set(ReliabilityIncident.allCases.map(\.rawValue)).count, ReliabilityIncident.allCases.count)
        XCTAssertEqual(ProductMetricCatalog.definitions.count, ProductMetric.allCases.count)
        XCTAssertTrue(ProductMetricCatalog.definitions.allSatisfy(\.usesOnlyBucketedContext))
    }

    func testConsentGatesRecordingAndSinkFailureNeverEscapes() async {
        let consent = InMemoryAnalyticsConsentStore()
        let sink = InMemoryAnalyticsSink()
        let recorder = ConsentGatedAnalyticsRecorder(consent: consent, sink: sink)

        await recorder.record(.alarmTriggered, context: .empty)
        let beforeConsent = await sink.records
        XCTAssertTrue(beforeConsent.isEmpty)

        await consent.setConsent(.granted)
        await recorder.record(.alarmTriggered, context: .empty)
        let afterConsent = await sink.records
        XCTAssertEqual(afterConsent.count, 1)

        await sink.setShouldFail(true)
        await recorder.record(.awakeConfirmed, context: .empty)
        let afterFailure = await sink.records
        XCTAssertEqual(afterFailure.count, 1, "failure must be a NoOp")
    }

    func testConsentPreferenceParticipatesInUnifiedDeletion() async {
        let consent = InMemoryAnalyticsConsentStore(initial: .granted)
        let result = await consent.deleteAllOwnedData()
        let reset = await consent.currentConsent()
        XCTAssertEqual(result.status, .succeeded)
        XCTAssertEqual(result.deletedRecordCount, 1)
        XCTAssertEqual(reset, .notRequested)
    }

    func testFailedConsentRevocationIsImmediatelyFailClosedAndRetriesPersistence() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnalyticsConsentRetry-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o700],
                ofItemAtPath: directory.path
            )
            try? FileManager.default.removeItem(at: directory)
        }
        let fileURL = directory.appendingPathComponent("analytics-consent.json")
        let store = JSONFileAnalyticsConsentStore(fileURL: fileURL)
        await store.setConsent(.granted)
        let initiallyGranted = await store.currentConsent()
        XCTAssertEqual(initiallyGranted, .granted)

        try FileManager.default.setAttributes(
            [.posixPermissions: 0o500],
            ofItemAtPath: directory.path
        )
        await store.setConsent(.denied)

        let effectiveAfterFailedRevocation = await store.currentConsent()
        XCTAssertEqual(
            effectiveAfterFailedRevocation,
            .denied,
            "failed revocation persistence must immediately stop analytics in this process"
        )
        let currentProcessSink = InMemoryAnalyticsSink()
        let currentProcessRecorder = ConsentGatedAnalyticsRecorder(
            consent: store,
            sink: currentProcessSink
        )
        await currentProcessRecorder.record(.alarmTriggered, context: .empty)
        let currentProcessRecords = await currentProcessSink.records
        XCTAssertTrue(currentProcessRecords.isEmpty)

        let canonicalWhileWriteIsBlocked = try JSONDecoder().decode(
            AnalyticsConsent.self,
            from: Data(contentsOf: fileURL)
        )
        XCTAssertEqual(
            canonicalWhileWriteIsBlocked,
            .granted,
            "the fixture must prove the canonical denial write really failed"
        )

        let restartedStore = JSONFileAnalyticsConsentStore(fileURL: fileURL)
        let restartedSink = InMemoryAnalyticsSink()
        let restartedRecorder = ConsentGatedAnalyticsRecorder(
            consent: restartedStore,
            sink: restartedSink
        )
        await restartedRecorder.record(.alarmTriggered, context: .empty)
        let restartedRecords = await restartedSink.records
        XCTAssertTrue(
            restartedRecords.isEmpty,
            "a recreated store must not reactivate the stale persisted grant"
        )
        let restartedConsent = await restartedStore.currentConsent()
        XCTAssertEqual(restartedConsent, .denied)

        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: directory.path
        )
        let effectiveAfterRetry = await store.currentConsent()
        XCTAssertEqual(effectiveAfterRetry, .denied)
        let persistedAfterRetry = await JSONFileAnalyticsConsentStore(fileURL: fileURL)
            .currentConsent()
        XCTAssertEqual(persistedAfterRetry, .denied)
    }

    func testPersistedGrantWithoutSafetyMarkerIsFailClosed() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnalyticsConsentLegacy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("analytics-consent.json")
        try JSONEncoder().encode(AnalyticsConsent.granted).write(to: fileURL, options: .atomic)

        let store = JSONFileAnalyticsConsentStore(fileURL: fileURL)
        let sink = InMemoryAnalyticsSink()
        let recorder = ConsentGatedAnalyticsRecorder(consent: store, sink: sink)
        await recorder.record(.alarmTriggered, context: .empty)

        let records = await sink.records
        XCTAssertTrue(records.isEmpty)
        let effectiveConsent = await store.currentConsent()
        XCTAssertEqual(effectiveConsent, .notRequested)
    }

    func testJSONConsentDeletionRemovesGrantAndSafetyMarker() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnalyticsConsentDeletion-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("analytics-consent.json")
        let store = JSONFileAnalyticsConsentStore(fileURL: fileURL)
        await store.setConsent(.granted)
        let granted = await store.currentConsent()
        XCTAssertEqual(granted, .granted)

        let result = await store.deleteAllOwnedData()
        let restartedConsent = await JSONFileAnalyticsConsentStore(fileURL: fileURL).currentConsent()
        let remainingFiles = try FileManager.default.contentsOfDirectory(atPath: directory.path)

        XCTAssertEqual(result.status, .succeeded)
        XCTAssertEqual(result.deletedRecordCount, 1)
        XCTAssertEqual(restartedConsent, .notRequested)
        XCTAssertTrue(remainingFiles.isEmpty)
    }

    func testScheduledAlarmDeletionRequiresExplicitConfirmation() async throws {
        let participant = StubDeletionParticipant(id: "a-plan-settings", status: .succeeded)
        let coordinator = AppDataDeletionCoordinator(
            alarmActions: ScheduledAlarmDeletionActions(
                hasScheduledFutureAlarms: { true },
                cancelReconcileAndDeleteLocalReferences: {
                    ParticipantDeletionResult(
                        participantID: "dev-b-alarm-runtime",
                        status: .succeeded,
                        deletedRecordCount: 1
                    )
                }
            ),
            participants: [participant]
        )

        do {
            _ = try await coordinator.deleteAllData()
            XCTFail("must require user confirmation")
        } catch let error as AppError {
            XCTAssertEqual(error, .conflict(reason: "scheduledAlarmDeletionRequiresConfirmation"))
        }
        await coordinator.authorizeDeletionAfterUserConfirmation()
        let report = try await coordinator.deleteAllData()
        XCTAssertTrue(report.isFullSuccess)
        XCTAssertEqual(report.results.count, 2)
    }

    func testAlarmCancellationFailureStopsParticipantDeletion() async throws {
        let participant = StubDeletionParticipant(id: "a-plan-settings", status: .succeeded)
        let coordinator = AppDataDeletionCoordinator(
            alarmActions: ScheduledAlarmDeletionActions(
                hasScheduledFutureAlarms: { false },
                cancelReconcileAndDeleteLocalReferences: {
                    ParticipantDeletionResult(
                        participantID: "dev-b-alarm-runtime",
                        status: .failed,
                        deletedRecordCount: 0
                    )
                }
            ),
            participants: [participant]
        )

        let report = try await coordinator.deleteAllData()
        let participantCalls = await participant.callCount
        XCTAssertTrue(report.needsAttention)
        XCTAssertEqual(participantCalls, 0)
    }

    func testParticipantPartialFailureIsNeverReportedAsFullSuccess() async throws {
        let failed = StubDeletionParticipant(id: "a-plan-settings", status: .failed)
        let coordinator = AppDataDeletionCoordinator(
            alarmActions: ScheduledAlarmDeletionActions(
                hasScheduledFutureAlarms: { false },
                cancelReconcileAndDeleteLocalReferences: {
                    ParticipantDeletionResult(
                        participantID: "dev-b-alarm-runtime",
                        status: .succeeded,
                        deletedRecordCount: 0
                    )
                }
            ),
            participants: [failed]
        )
        let report = try await coordinator.deleteAllData()
        XCTAssertFalse(report.isFullSuccess)
        XCTAssertEqual(report.failedParticipantIDs, ["a-plan-settings"])
    }
}
