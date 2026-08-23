#if os(iOS)
@testable import AlarmCore
import CoreDomain
import Foundation
import TestSupport
import XCTest

private actor RecordingAlarmKitClient: AlarmKitClient {
    enum InjectedFailure: Error, Sendable {
        case requestAuthorization
        case schedule
        case cancel
        case query
    }

    enum CancelBehavior: Sendable {
        case succeeds
        case failsAndRemains
        case failsAfterRemoval
    }

    private var currentAuthorization: AlarmKitClientAuthorizationState = .notDetermined
    private var requestedAuthorization: AlarmKitClientAuthorizationState = .authorized
    private var requestAuthorizationFails = false
    private var scheduleFails = false
    private var queryFails = false
    private var scheduleResultOverride: UUID?
    private var cancelBehavior: CancelBehavior = .succeeds
    private var systemIDs: Set<UUID> = []
    private var scheduleRequests: [AlarmKitClientScheduleRequest] = []
    private var cancelledIDs: [UUID] = []

    func authorizationState() async -> AlarmKitClientAuthorizationState {
        currentAuthorization
    }

    func requestAuthorization() async throws -> AlarmKitClientAuthorizationState {
        if requestAuthorizationFails {
            throw InjectedFailure.requestAuthorization
        }
        currentAuthorization = requestedAuthorization
        return requestedAuthorization
    }

    func schedule(_ request: AlarmKitClientScheduleRequest) async throws -> UUID {
        scheduleRequests.append(request)
        if scheduleFails {
            throw InjectedFailure.schedule
        }
        let result = scheduleResultOverride ?? request.requestedID
        systemIDs.insert(result)
        return result
    }

    func cancel(id: UUID) async throws {
        cancelledIDs.append(id)
        switch cancelBehavior {
        case .succeeds:
            systemIDs.remove(id)
        case .failsAndRemains:
            throw InjectedFailure.cancel
        case .failsAfterRemoval:
            systemIDs.remove(id)
            throw InjectedFailure.cancel
        }
    }

    func scheduledIDs() async throws -> Set<UUID> {
        if queryFails {
            throw InjectedFailure.query
        }
        return systemIDs
    }

    func configureAuthorization(
        current: AlarmKitClientAuthorizationState,
        requested: AlarmKitClientAuthorizationState = .authorized,
        fails: Bool = false
    ) {
        currentAuthorization = current
        requestedAuthorization = requested
        requestAuthorizationFails = fails
    }

    func configureSchedule(fails: Bool = false, resultOverride: UUID? = nil) {
        scheduleFails = fails
        scheduleResultOverride = resultOverride
    }

    func configureQuery(fails: Bool) {
        queryFails = fails
    }

    func configureCancel(_ behavior: CancelBehavior) {
        cancelBehavior = behavior
    }

    func seedSystemIDs(_ ids: Set<UUID>) {
        systemIDs = ids
    }

    func recordedRequests() -> [AlarmKitClientScheduleRequest] {
        scheduleRequests
    }

    func recordedCancelledIDs() -> [UUID] {
        cancelledIDs
    }
}

/// iOS target contract: the production AlarmKit Adapter is exercised through the same
/// AlarmSystemScheduling semantics while a framework-neutral fake owns only the system edge.
final class AlarmKitSystemSchedulerContractTests: XCTestCase {
    func testAuthorizationStatusMapsWithoutRequestingPermission() async {
        let cases: [(AlarmKitClientAuthorizationState, AlarmSystemAuthorizationState)] = [
            (.notDetermined, .notDetermined),
            (.denied, .denied),
            (.authorized, .authorized),
            (.unknown, .unsupported),
        ]

        for (clientState, expected) in cases {
            let client = RecordingAlarmKitClient()
            await client.configureAuthorization(current: clientState)
            let subject = AlarmKitSystemScheduler(client: client)
            let actual = await subject.authorizationState()
            XCTAssertEqual(actual, expected)
        }
    }

    func testRequestAuthorizationCoversSuccessDenialAndSystemError() async throws {
        let authorizedClient = RecordingAlarmKitClient()
        await authorizedClient.configureAuthorization(
            current: .notDetermined,
            requested: .authorized
        )
        let authorizedSubject = AlarmKitSystemScheduler(client: authorizedClient)
        let authorizedResult = try await authorizedSubject.requestAuthorization()
        XCTAssertEqual(authorizedResult, .authorized)

        let deniedClient = RecordingAlarmKitClient()
        await deniedClient.configureAuthorization(
            current: .notDetermined,
            requested: .denied
        )
        let deniedSubject = AlarmKitSystemScheduler(client: deniedClient)
        let deniedResult = try await deniedSubject.requestAuthorization()
        XCTAssertEqual(deniedResult, .denied)

        let failingClient = RecordingAlarmKitClient()
        await failingClient.configureAuthorization(
            current: .notDetermined,
            fails: true
        )
        let failingSubject = AlarmKitSystemScheduler(client: failingClient)
        await assertAppError(.alarmPermissionDenied) {
            _ = try await failingSubject.requestAuthorization()
        }
    }

    func testScheduleReturnsTheExactRequestedSystemID() async throws {
        let (subject, client) = await makeAuthorizedSubject()
        let receipt = try await subject.scheduleMainAlarm(for: DomainFixtures.makeAlarmPlan())
        let requests = await client.recordedRequests()
        let request = try XCTUnwrap(requests.first)

        XCTAssertEqual(receipt.mainAlarmID.rawValue, request.requestedID.uuidString)
        XCTAssertFalse(receipt.didFallBackToSystemDefaultSound)
    }

    func testScheduleMismatchedIDCancelsReturnedAlarmAndFails() async {
        let client = RecordingAlarmKitClient()
        let mismatched = UUID()
        await client.configureAuthorization(current: .authorized)
        await client.configureSchedule(resultOverride: mismatched)
        let subject = AlarmKitSystemScheduler(client: client)

        await assertAppError(.alarmSystemMismatch) {
            _ = try await subject.scheduleMainAlarm(for: DomainFixtures.makeAlarmPlan())
        }
        let cancelledIDs = await client.recordedCancelledIDs()
        XCTAssertEqual(cancelledIDs, [mismatched])
    }

    func testScheduleSystemFailureDoesNotReturnSuccess() async {
        let client = RecordingAlarmKitClient()
        await client.configureAuthorization(current: .authorized)
        await client.configureSchedule(fails: true)
        let subject = AlarmKitSystemScheduler(client: client)

        await assertAppError(.alarmSchedulingFailed) {
            _ = try await subject.scheduleMainAlarm(for: DomainFixtures.makeAlarmPlan())
        }
    }

    func testCancelSuccessAndMissingAlarmAreIdempotent() async throws {
        let client = RecordingAlarmKitClient()
        let systemID = UUID()
        await client.seedSystemIDs([systemID])
        let subject = AlarmKitSystemScheduler(client: client)
        let mainID = MainAlarmID(rawValue: systemID.uuidString)!

        try await subject.cancelMainAlarm(id: mainID)
        try await subject.cancelMainAlarm(id: mainID)

        let cancelledIDs = await client.recordedCancelledIDs()
        XCTAssertEqual(cancelledIDs, [systemID])
    }

    func testCancelFailureMapsMismatchButConcurrentDisappearanceIsSuccess() async throws {
        let remainingClient = RecordingAlarmKitClient()
        let remainingID = UUID()
        await remainingClient.seedSystemIDs([remainingID])
        await remainingClient.configureCancel(.failsAndRemains)
        let remainingSubject = AlarmKitSystemScheduler(client: remainingClient)
        await assertAppError(.alarmSystemMismatch) {
            try await remainingSubject.cancelMainAlarm(
                id: MainAlarmID(rawValue: remainingID.uuidString)!
            )
        }

        let disappearedClient = RecordingAlarmKitClient()
        let disappearedID = UUID()
        await disappearedClient.seedSystemIDs([disappearedID])
        await disappearedClient.configureCancel(.failsAfterRemoval)
        let disappearedSubject = AlarmKitSystemScheduler(client: disappearedClient)
        try await disappearedSubject.cancelMainAlarm(
            id: MainAlarmID(rawValue: disappearedID.uuidString)!
        )
    }

    func testScheduledIDQueryCoversSuccessAndSystemError() async throws {
        let successfulClient = RecordingAlarmKitClient()
        let ids = Set([UUID(), UUID()])
        await successfulClient.seedSystemIDs(ids)
        let successfulSubject = AlarmKitSystemScheduler(client: successfulClient)
        let scheduledIDs = try await successfulSubject.scheduledMainAlarmIDs()
        XCTAssertEqual(
            scheduledIDs.map(\.rawValue).sorted(),
            ids.map(\.uuidString).sorted()
        )

        let failingClient = RecordingAlarmKitClient()
        await failingClient.configureQuery(fails: true)
        let failingSubject = AlarmKitSystemScheduler(client: failingClient)
        await assertAppError(.alarmSystemMismatch) {
            _ = try await failingSubject.scheduledMainAlarmIDs()
        }
    }

    func testDailyUsesOnlyApprovedNineMinuteSnooze() async throws {
        let (subject, client) = await makeAuthorizedSubject()
        _ = try await subject.scheduleMainAlarm(
            for: DomainFixtures.makeAlarmPlan(ringMode: .daily)
        )
        let requests = await client.recordedRequests()
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.secondaryAction, .snooze(duration: 9 * 60))
    }

    func testImportantDayUsesOnlyOpenApp() async throws {
        let (subject, client) = await makeAuthorizedSubject()
        _ = try await subject.scheduleMainAlarm(
            for: DomainFixtures.makeAlarmPlan(ringMode: .importantDay)
        )
        let requests = await client.recordedRequests()
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.secondaryAction, .openApp)
    }

    func testUnverifiedCustomSoundFallsBackWithoutFailingSchedule() async throws {
        let (subject, client) = await makeAuthorizedSubject()
        let receipt = try await subject.scheduleMainAlarm(
            for: DomainFixtures.makeAlarmPlan(soundPreset: .departure)
        )
        let requests = await client.recordedRequests()
        let request = try XCTUnwrap(requests.first)

        XCTAssertEqual(request.sound, .systemDefault)
        XCTAssertTrue(receipt.didFallBackToSystemDefaultSound)
    }

    private func makeAuthorizedSubject() async -> (
        AlarmKitSystemScheduler,
        RecordingAlarmKitClient
    ) {
        let client = RecordingAlarmKitClient()
        await client.configureAuthorization(current: .authorized)
        return (AlarmKitSystemScheduler(client: client), client)
    }

    private func assertAppError(
        _ expected: AppError,
        operation: () async throws -> Void
    ) async {
        do {
            try await operation()
            XCTFail("Expected \(expected)")
        } catch {
            XCTAssertEqual(error as? AppError, expected)
        }
    }
}
#endif
